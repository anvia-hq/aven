import AvenKit
import Foundation
import Observation

@MainActor @Observable
final class ThreadModel {
    let threadId: String
    private(set) var detail: ThreadDetail?
    private(set) var transcript = Transcript()
    private(set) var smoothedLastParts: [Part] = []
    private(set) var isDraining = false
    private(set) var hidden = 0
    private(set) var loaded = false
    private(set) var loadingEarlier = false
    private(set) var sending = false
    var errorMessage: String?

    private let client: APIClient
    private var attachment: Task<Void, Never>?
    private var pacerTask: Task<Void, Never>?
    private var lastMessageId: String?
    private var revealedCounts: [Int: Int] = [:]

    init(threadId: String, client: APIClient) {
        self.threadId = threadId
        self.client = client
    }

    func attach() {
        guard attachment == nil else { return }
        attachment = Task { [weak self] in
            guard let self else { return }
            if let fetched = try? await self.client.thread(id: self.threadId) {
                self.detail = fetched
                self.hidden = fetched.hidden
                if !self.loaded {
                    self.transcript = Transcript(messages: fetched.messages, running: fetched.running)
                    self.snapSmoothedToTarget()
                    self.loaded = true
                }
            }

            while !Task.isCancelled {
                do {
                    for try await event in self.client.events(threadId: self.threadId) {
                        self.apply(event)
                    }
                } catch {
                    if Task.isCancelled { return }
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func detach() {
        attachment?.cancel()
        attachment = nil
        pacerTask?.cancel()
        pacerTask = nil
    }

    func displayMessages() -> [Message] {
        guard !transcript.messages.isEmpty,
              let last = transcript.messages.last,
              last.role == .assistant,
              last.id == lastMessageId,
              !smoothedLastParts.isEmpty || isDraining
        else {
            return transcript.messages
        }
        var copy = transcript.messages
        copy[copy.count - 1].parts = smoothedLastParts
        return copy
    }

    private func apply(_ event: RunEvent) {
        transcript.apply(event)
        switch event {
        case .snapshot:
            loaded = true
            snapSmoothedToTarget()
        case .runStart:
            snapSmoothedToTarget()
        case .text, .reasoning, .toolStart, .toolEnd, .done:
            schedulePacer()
        case .error(let message):
            errorMessage = message
            schedulePacer()
        case .runResume, .unknown:
            break
        }
    }

    private func snapSmoothedToTarget() {
        pacerTask?.cancel()
        pacerTask = nil
        isDraining = false
        revealedCounts.removeAll()
        guard let last = transcript.messages.last, last.role == .assistant else {
            lastMessageId = nil
            smoothedLastParts = []
            return
        }
        lastMessageId = last.id
        for (index, part) in last.parts.enumerated() {
            switch part {
            case .text(let s), .reasoning(let s):
                revealedCounts[index] = s.count
            case .tool:
                break
            }
        }
        smoothedLastParts = last.parts
    }

    private func schedulePacer() {
        guard let last = transcript.messages.last, last.role == .assistant else { return }
        if last.id != lastMessageId {
            lastMessageId = last.id
            revealedCounts.removeAll()
        }
        if pacerTask != nil { return }
        isDraining = true
        pacerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                let done = self.stepPacer()
                if done {
                    self.isDraining = false
                    self.pacerTask = nil
                    return
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func stepPacer() -> Bool {
        guard let last = transcript.messages.last, last.role == .assistant else {
            smoothedLastParts = []
            return true
        }
        if last.id != lastMessageId {
            lastMessageId = last.id
            revealedCounts.removeAll()
        }

        var output: [Part] = []
        var anyBehind = false

        for (index, part) in last.parts.enumerated() {
            switch part {
            case .text(let target):
                let current = revealedCounts[index] ?? 0
                if current < target.count {
                    let backlog = target.count - current
                    let step = max(2, Int(ceil(Double(backlog) / 7.0)))
                    let next = min(target.count, current + step)
                    revealedCounts[index] = next
                    if next < target.count { anyBehind = true }
                    let endIdx = target.index(target.startIndex, offsetBy: next)
                    output.append(.text(String(target[..<endIdx])))
                } else {
                    revealedCounts[index] = target.count
                    output.append(.text(target))
                }
            case .reasoning(let target):
                let current = revealedCounts[index] ?? 0
                if current < target.count {
                    let backlog = target.count - current
                    let step = max(3, Int(ceil(Double(backlog) / 6.0)))
                    let next = min(target.count, current + step)
                    revealedCounts[index] = next
                    if next < target.count { anyBehind = true }
                    let endIdx = target.index(target.startIndex, offsetBy: next)
                    output.append(.reasoning(String(target[..<endIdx])))
                } else {
                    revealedCounts[index] = target.count
                    output.append(.reasoning(target))
                }
            case .tool(let tool):
                output.append(.tool(tool))
            }
        }

        smoothedLastParts = output
        return !anyBehind && !transcript.running
    }

    func loadEarlier() async {
        guard hidden > 0, !loadingEarlier else { return }
        loadingEarlier = true
        defer { loadingEarlier = false }
        do {
            let page = try await client.earlierMessages(threadId: threadId, before: hidden)
            transcript.prepend(page.messages)
            hidden = page.hidden
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func send(
        _ prompt: String,
        providerId: String? = nil,
        modelId: String? = nil,
        reasoningEffort: String? = nil,
        attachments: [AttachmentUpload]? = nil
    ) async {
        guard !sending else { return }
        sending = true
        errorMessage = nil
        defer { sending = false }
        do {
            try await client.send(
                prompt: prompt,
                threadId: threadId,
                providerId: providerId,
                modelId: modelId,
                reasoningEffort: reasoningEffort,
                attachments: attachments
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func answer(
        _ answers: [QuestionAnswer],
        providerId: String? = nil,
        modelId: String? = nil,
        reasoningEffort: String? = nil
    ) async {
        guard !sending else { return }
        sending = true
        errorMessage = nil
        defer { sending = false }
        do {
            try await client.answer(
                threadId: threadId,
                answers: answers,
                providerId: providerId,
                modelId: modelId,
                reasoningEffort: reasoningEffort
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancel() async {
        try? await client.cancel(threadId: threadId)
    }
}
