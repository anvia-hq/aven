import AvenKit
import Foundation
import Observation

@MainActor @Observable
final class BotModel {
    let botId: String
    var messages: [BotChatMessage] = []
    var pending: [BotChatMessage] = []
    var typing = false
    var activity: String?
    var error: String?

    private let client: APIClient
    private weak var appModel: AppModel?
    private var lastReadAt: Date = .distantPast

    init(botId: String, client: APIClient, appModel: AppModel? = nil) {
        self.botId = botId
        self.client = client
        self.appModel = appModel
    }

    var allMessages: [BotChatMessage] {
        messages + pending
    }

    func observe() async {
        messages = []
        pending = []
        typing = false
        activity = nil
        error = nil

        while !Task.isCancelled {
            do {
                for try await event in client.botEvents(botId: botId) {
                    if Task.isCancelled { break }
                    apply(event)
                }
            } catch {
                if Task.isCancelled { break }
                self.typing = false
                self.activity = nil
                self.error = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func send(_ text: String, quote: BotChatQuote? = nil) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        error = nil

        let pendingId = "pending-\(UUID().uuidString)"
        let optimistic = BotChatMessage(
            id: pendingId,
            role: "user",
            text: trimmed,
            quote: quote)
        pending.append(optimistic)

        do {
            try await client.sendBotMessage(botId: botId, text: trimmed, quoteId: quote?.id)
            return true
        } catch {
            pending.removeAll { $0.id == pendingId }
            self.error = error.localizedDescription
            return false
        }
    }

    private func apply(_ event: BotEvent) {
        switch event {
        case .snapshot(let snapshotMessages, let isTyping, let currentActivity):
            messages = snapshotMessages
            typing = isTyping
            activity = currentActivity
            error = nil
            updateLastMessage(from: snapshotMessages)
            noteRead()
        case .message(let message):
            messages.append(message)
            if message.role == "user" {
                if let idx = pending.firstIndex(where: { $0.text == message.text }) {
                    pending.remove(at: idx)
                }
            }
            if message.role == "bot" && message.peer == nil {
                appModel?.botLastMessages[botId] = message.text
                noteRead()
            }
        case .reaction(let messageId, let emoji):
            if let idx = messages.firstIndex(where: { $0.id == messageId }) {
                var current = messages[idx].reactions ?? []
                if !current.contains(emoji) {
                    current.append(emoji)
                    messages[idx].reactions = current
                }
            }
        case .typing(let isTyping):
            typing = isTyping
            if isTyping {
                error = nil
            } else {
                activity = nil
            }
        case .activity(let label):
            activity = label
        case .error(let message):
            error = message
            typing = false
            activity = nil
        case .unknown:
            break
        }
    }

    private func updateLastMessage(from list: [BotChatMessage]) {
        if let last = list.last(where: { $0.role == "bot" && $0.peer == nil })?.text {
            appModel?.botLastMessages[botId] = last
        }
    }

    private func noteRead() {
        let now = Date()
        guard now.timeIntervalSince(lastReadAt) >= 1.0 else { return }
        lastReadAt = now
        Task {
            try? await client.markBotRead(id: botId)
        }
    }
}
