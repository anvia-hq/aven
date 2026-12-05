import Foundation

actor MockBotChat: BotChatService {
    enum Fixture: String, Sendable {
        case greeting, loading, empty, typing, reconnecting, error, sendFailure, question
    }

    private let bot: ChatBot
    private let fixture: Fixture
    private let latency: Duration
    private var attentionReason: BotAttentionReason?
    private var rejectsNextRead: Bool
    private var messages: [BotChatMessage]
    private var subscribers: [UUID: AsyncThrowingStream<BotChatEvent, Error>.Continuation] = [:]
    private var hasReportedError = false
    private var hasRejectedSend = false
    private var hasStartedInitialUpdate = false
    private var isAccepting = false
    private var isTyping = false
    private var isReconnecting = false

    init(
        fixture: Fixture = .greeting,
        profileName: String? = nil,
        latency: Duration = .milliseconds(600),
        attention: BotAttentionReason? = nil,
        rejectsNextRead: Bool = false
    ) {
        let initialFixture = fixture == .greeting && attention == .question ? .question : fixture
        self.fixture = initialFixture
        self.latency = latency
        attentionReason = attention
        self.rejectsNextRead = rejectsNextRead
        let name = profileName.map { $0 == "Aven Studio" ? "Studio Guide" : "\($0) Guide" } ?? "Aven Guide"
        bot = ChatBot(
            id: "main-bot", name: name,
            avatar: profileName != nil ? ##"{"family":"flower","color":"#c06bff"}"## : ##"{"family":"circle","color":"#ff9500"}"##,
            isMain: true
        )
        let greeting = BotChatMessage(
            id: "b-0", role: .bot,
            text: profileName.map { "Welcome to \($0). I can help you keep track of your team’s threads." }
                ?? "Hi, I’m Aven Guide. I can help you find threads and catch up on what needs you."
        )
        switch initialFixture {
        case .empty: messages = []
        case .question:
            messages = [
                BotChatMessage(
                    id: "b-0", role: .bot, text: "I can help you catch up.",
                    questions: [
                        .init(
                            id: "digest", text: "Which threads should I summarize?",
                            choices: [
                                .init(label: "Waiting threads", value: "Summarize the waiting threads."),
                                .init(label: "Recently completed", value: "Summarize recently completed threads."),
                            ])
                    ])
            ]
        default: messages = [greeting]
        }
    }

    func mainBot() async throws -> ChatBot {
        try await Task.sleep(for: fixture == .loading ? .seconds(30) : latency)
        let bots = [ChatBot(id: "side-bot", name: "Draft Helper", avatar: "", isMain: false), bot]
        guard let main = bots.first(where: \.isMain) else { throw AvenError.unsupported }
        return main
    }

    func attention() async throws -> BotAttentionReason? {
        try await Task.sleep(for: latency)
        return attentionReason
    }

    func markRead(botID: String) async throws {
        guard botID == bot.id else { throw AvenError.unsupported }
        try await Task.sleep(for: latency)
        if rejectsNextRead {
            rejectsNextRead = false
            throw AvenError.hostUnreachable
        }
        if attentionReason == .message { attentionReason = nil }
    }

    func events(for botID: String) -> AsyncThrowingStream<BotChatEvent, Error> {
        let (stream, continuation) = AsyncThrowingStream<BotChatEvent, Error>.makeStream()
        guard botID == bot.id else {
            continuation.finish(throwing: AvenError.unsupported)
            return stream
        }
        if fixture == .error && !hasReportedError {
            hasReportedError = true
            continuation.finish(throwing: AvenError.hostUnreachable)
            return stream
        }

        startInitialUpdate()
        let id = UUID()
        subscribers[id] = continuation
        continuation.yield(.snapshot(messages, typing: isTyping))
        if isReconnecting { continuation.yield(.reconnecting) }
        continuation.onTermination = { [weak self] _ in Task { await self?.removeSubscriber(id) } }
        return stream
    }

    func sendMessage(_ text: String, to botID: String) async throws {
        guard botID == bot.id, !text.isEmpty, text.utf16.count <= BotChatLimits.messageLength else {
            throw AvenError.unsupported
        }
        guard !isAccepting, !isTyping, !isReconnecting else {
            throw AvenError(code: "bot_busy", message: "Wait for the conversation to update, then try again.", recoverable: true)
        }
        isAccepting = true
        defer { isAccepting = false }

        try await Task.sleep(for: .milliseconds(1750))
        if fixture == .sendFailure && !hasRejectedSend {
            hasRejectedSend = true
            throw AvenError(code: "bot_send_rejected", message: "Couldn’t send your reply. Try again.", recoverable: true)
        }

        append(.user, text: text)
        isTyping = true
        broadcast(.typing(true))
        Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(850))) != nil else { return }
            await self?.finishReply()
        }
    }

    private func startInitialUpdate() {
        guard !hasStartedInitialUpdate else { return }
        hasStartedInitialUpdate = true
        guard fixture == .typing || fixture == .reconnecting else { return }
        isTyping = fixture == .typing
        isReconnecting = fixture == .reconnecting
        Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            await self?.finishInitialUpdate()
        }
    }

    private func finishInitialUpdate() {
        if fixture == .typing {
            append(.bot, text: "You can find waiting threads in Activity.")
            isTyping = false
            broadcast(.typing(false))
        } else {
            messages.append(.init(id: "b-1", role: .bot, text: "You’re back online. This conversation is up to date."))
            isReconnecting = false
            broadcast(.snapshot(messages, typing: false))
        }
    }

    private func finishReply() {
        append(.bot, text: "I got your reply. You can find the latest thread updates in Activity.")
        isTyping = false
        broadcast(.snapshot(messages, typing: false))
    }

    private func append(_ role: BotChatMessage.Role, text: String) {
        let prefix = role == .user ? "m" : "b"
        let message = BotChatMessage(id: "\(prefix)-\(messages.count)", role: role, text: text)
        messages.append(message)
        broadcast(.message(message))
    }

    private func broadcast(_ event: BotChatEvent) {
        for continuation in subscribers.values { continuation.yield(event) }
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers.removeValue(forKey: id)
    }
}
