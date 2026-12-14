import Foundation
import Observation

@MainActor
@Observable
final class BotChatViewModel {
    private(set) var bot: ChatBot?
    private(set) var messages: [BotChatMessage] = []
    private(set) var isLoading = true
    private(set) var isTyping = false
    private(set) var isReconnecting = false
    private(set) var error: String?
    private(set) var attempt = 0
    private(set) var isSending = false
    private(set) var sendError: String?
    var draft = "" {
        didSet { if draft != oldValue { sendError = nil } }
    }

    private let service: any BotChatService
    private let onConversationVisible: (String) async -> Void

    init(service: any BotChatService, onConversationVisible: @escaping (String) async -> Void = { _ in }) {
        self.service = service
        self.onConversationVisible = onConversationVisible
    }

    var canCompose: Bool { bot != nil && !isLoading && !isReconnecting && error == nil }

    private var messageText: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var exceedsMessageLimit: Bool { messageText.utf16.count > BotChatLimits.messageLength }

    var canSend: Bool {
        canCompose && !isSending && !isTyping && !messageText.isEmpty && !exceedsMessageLimit
    }

    func send() async {
        guard canSend, let bot else { return }
        let submittedDraft = draft
        let text = messageText
        isSending = true
        sendError = nil
        defer { isSending = false }

        do {
            try await service.sendMessage(text, to: bot.id)
            if draft == submittedDraft { draft = "" }
        } catch is CancellationError {
            return
        } catch {
            sendError = (error as? AvenError)?.message ?? "Couldn’t send your reply. Try again."
        }
    }

    func observe() async {
        isLoading = messages.isEmpty
        isReconnecting = !isLoading
        error = nil
        do {
            let bot = try await service.mainBot()
            try Task.checkCancellation()
            self.bot = bot
            var hasShownSnapshot = false
            for try await event in await service.events(for: bot.id) {
                try Task.checkCancellation()
                apply(event)
                if case .snapshot = event, !hasShownSnapshot {
                    hasShownSnapshot = true
                    await onConversationVisible(bot.id)
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            self.error = (error as? AvenError)?.message ?? "Couldn’t load this conversation."
            isLoading = false
            isTyping = false
            isReconnecting = false
        }
    }

    func retry() {
        attempt += 1
    }

    private func apply(_ event: BotChatEvent) {
        switch event {
        case .snapshot(let messages, let typing):
            self.messages = messages
            isTyping = typing
            isLoading = false
            isReconnecting = false
        case .message(let message):
            if !messages.contains(where: { $0.id == message.id }) { messages.append(message) }
        case .typing(let typing):
            isTyping = typing
        case .reconnecting:
            isTyping = false
            isReconnecting = true
        }
    }
}
