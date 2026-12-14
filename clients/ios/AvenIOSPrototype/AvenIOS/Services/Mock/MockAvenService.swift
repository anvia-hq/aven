import Foundation

/// Deterministic scenarios for running the app and tests without a server.
/// Select one with the launch argument `-mockScenario <name>`.
enum MockScenario: String, Sendable, CaseIterable {
    case happy
    case empty
    case offline
    /// Starts from a saved list. The next list request simulates getting back online.
    case offlineLaunch
    /// Starts offline with no saved list. The next list request reaches the server.
    case offlineLaunchNoCache
    /// First sessions request fails with a recoverable error; the retry succeeds.
    case error
    /// Not signed in; signing in on the mock sign-in screen turns it into `happy`.
    case signedOut
    /// Signed out on a server that allows email registration.
    case registrationEnabled
    /// Not signed in, and the server only allows GitHub sign-in (F-01a).
    case githubOnly
    /// Same data as `happy`, then a scripted stream of live events.
    case liveUpdates
    /// Loads like `happy`; every later request finds the session ended (`401`) until a mock
    /// sign-in. Pull to refresh to see it.
    case sessionExpired
    /// The server answers in a way the app doesn't understand.
    case incompatible
}

actor MockAvenService: AvenService {
    let scenario: MockScenario
    let latency: Duration
    let eventInterval: Duration
    let now: Date
    /// When true (the app), event streams stay open after the script so answers sent from the
    /// phone come back as events, like a real host. Tests use `false` so streams finish.
    let keepsStreamOpen: Bool
    let serverIdentity: MockServerIdentity?
    private let announcementScenario: MockAnnouncementScenario
    private var announcementRequests = 0
    var fileFixtures = MockThreadFiles()
    var failsNextFollowUp: Bool
    var modelFixtures: MockModelCatalog
    var shipFixture: MockShip.Fixture
    var acceptedShipModes: [String: ShipDestination.Mode] = [:]

    private var sessionsRequestCount = 0
    /// Set by `MockSignInService` after a successful mock sign-in.
    private var isSignedInHere = false
    /// Host-side session state. Emitted events are applied here too, so a later snapshot
    /// reflects them — like a real host with durable sessions.
    private var store: [SessionSummary]
    private var inactiveWorkspaceSessions: [String: [SessionSummary]] = [:]
    private var activeOrganizationID = MockFixtures.personalWorkspace.id
    private var mentionEntries: [ThreadMention]
    private var threads: [String: SessionThread] = [:]
    private var subscribers: [UUID: Subscription] = [:]

    private struct Subscription {
        let sessionId: String?
        let continuation: AsyncStream<AgentEvent>.Continuation

        func yield(_ event: AgentEvent) {
            if sessionId == nil || sessionId == event.sessionId { continuation.yield(event) }
        }
    }

    init(
        scenario: MockScenario,
        latency: Duration = .milliseconds(600),
        eventInterval: Duration = .seconds(2),
        now: Date = .now,
        keepsStreamOpen: Bool = false,
        announcementScenario: MockAnnouncementScenario = .none,
        failsNextFollowUp: Bool = false,
        modelFixtures: MockModelCatalog = .init(),
        shipFixture: MockShip.Fixture = .standard,
        serverIdentity: MockServerIdentity? = nil
    ) {
        self.scenario = scenario
        self.latency = latency
        self.eventInterval = eventInterval
        self.now = now
        self.keepsStreamOpen = keepsStreamOpen
        self.announcementScenario = announcementScenario
        self.failsNextFollowUp = failsNextFollowUp
        self.modelFixtures = modelFixtures
        self.shipFixture = shipFixture
        self.serverIdentity = serverIdentity
        self.store = serverIdentity?.sessions(now: now) ?? MockFixtures.sessions(now: now)
        self.mentionEntries = MockFixtures.mentions(now: now, sessions: store)
    }

    /// The scenario now: a signed-out scenario behaves like `happy` once signed in.
    var current: MockScenario {
        switch scenario {
        case .signedOut, .registrationEnabled, .githubOnly, .sessionExpired: isSignedInHere ? .happy : scenario
        case .offlineLaunch, .offlineLaunchNoCache: sessionsRequestCount > 1 ? .happy : scenario
        default: scenario
        }
    }

    private var isHostOnline: Bool {
        ![.offline, .offlineLaunch, .offlineLaunchNoCache, .signedOut, .registrationEnabled, .githubOnly, .incompatible].contains(current)
    }

    private var isStudioWorkspace: Bool { activeOrganizationID == MockFixtures.studioWorkspace.id }

    var availableProjects: [ProjectRef] { isStudioWorkspace ? [MockFixtures.studioProject] : MockFixtures.projects }

    /// In `sessionExpired`, everything after the first list load.
    private var hasSessionExpired: Bool { current == .sessionExpired && sessionsRequestCount > 0 }

    /// Called by `MockSignInService` when a mock sign-in succeeds.
    func markSignedIn() {
        isSignedInHere = true
    }

    func currentHost() async throws -> Host? {
        try await simulateLatency()
        if hasSessionExpired { throw AvenError.sessionExpired }
        switch current {
        case .signedOut, .registrationEnabled, .githubOnly:
            return nil
        case .incompatible:
            throw AvenError.incompatibleServer
        case .offline, .offlineLaunch, .offlineLaunchNoCache:
            return makeHost(state: .offline)
        case .happy, .empty, .error, .liveUpdates, .sessionExpired:
            if isStudioWorkspace {
                var host = makeHost(state: .online)
                host.metrics = nil
                host.onlineRunnerCount = 1
                host.runnerCount = 1
                return host
            }
            return makeHost(state: .online)
        }
    }

    func sessions() async throws -> SessionsSnapshot {
        try await simulateLatency()
        sessionsRequestCount += 1
        let scope = ThreadListScope(
            server: serverIdentity?.apiURL.absoluteString ?? "mock.\(scenario.rawValue)", viewerID: "demo",
            organizationID: activeOrganizationID)

        switch current {
        case .happy, .liveUpdates:
            return SessionsSnapshot(sessions: store, isFromCache: false, scope: scope)
        case .sessionExpired:
            if sessionsRequestCount > 1 { throw AvenError.sessionExpired }
            return SessionsSnapshot(sessions: store, isFromCache: false, scope: scope)
        case .incompatible:
            throw AvenError.incompatibleServer
        case .empty:
            return SessionsSnapshot(sessions: [], isFromCache: false, scope: scope)
        case .offline:
            let cached = MockFixtures.sessions(now: now).filter { $0.status != .notStarted }
            let idle = cached.dropFirst(5).filter { $0.id == MockFixtures.SessionID.landingCopy }
            return SessionsSnapshot(
                sessions: Array(cached.prefix(5)) + idle, isFromCache: true, updatedAt: now.addingTimeInterval(-5 * 60), scope: scope)
        case .offlineLaunch:
            let savedAt = now.addingTimeInterval(-90 * 60)
            let ids = [MockFixtures.SessionID.authRefresh, MockFixtures.SessionID.rateLimiter]
            let cached = MockFixtures.sessions(now: savedAt).filter { ids.contains($0.id) }
            return SessionsSnapshot(sessions: cached, isFromCache: true, updatedAt: savedAt, scope: scope)
        case .offlineLaunchNoCache:
            throw AvenError.hostUnreachable
        case .error:
            if sessionsRequestCount == 1 { throw AvenError.hostUnreachable }
            return SessionsSnapshot(sessions: MockFixtures.sessions(now: now), isFromCache: false, scope: scope)
        case .signedOut, .registrationEnabled, .githubOnly:
            throw AvenError.signedOut
        }
    }

    func thread(for sessionId: String) async throws -> SessionThread {
        try await simulateLatency()
        if [.signedOut, .registrationEnabled, .githubOnly].contains(current) { throw AvenError.signedOut }
        if current == .incompatible { throw AvenError.incompatibleServer }
        if hasSessionExpired, sessionsRequestCount > 1 { throw AvenError.sessionExpired }
        if current == .offlineLaunch, sessionId != MockFixtures.SessionID.authRefresh { throw AvenError.hostUnreachable }
        return try storedThread(for: sessionId)
    }

    func runners() async throws -> [Runner] {
        try await simulateLatency()
        switch current {
        case .signedOut, .registrationEnabled, .githubOnly: throw AvenError.signedOut
        case .offline, .offlineLaunch, .offlineLaunchNoCache: throw AvenError.hostUnreachable
        case .incompatible: throw AvenError.incompatibleServer
        case .happy, .empty, .error, .liveUpdates, .sessionExpired:
            return isStudioWorkspace ? [MockFixtures.studioRunner] : MockFixtures.runners(now: now)
        }
    }

    func setPinned(_ pinned: Bool, sessionId: String) async throws -> Date? {
        let session = try await changeableSession(sessionId)
        let pinnedAt = pinned ? (session.pinnedAt ?? .now) : nil
        commit(sessionId) { $0.pinnedAt = pinnedAt }
        return pinnedAt
    }

    func update(_ change: ThreadChange, sessionId: String) async throws {
        _ = try await changeableSession(sessionId)
        commit(sessionId) { session in
            switch change {
            case .rename(let title): session.title = title
            case .state(let state): session.state = state
            }
        }
    }

    /// A thread this person may change, as the server checks it: reachable, signed in, and
    /// created by them (the "own" routes answer `404` otherwise).
    private func changeableSession(_ sessionId: String) async throws -> SessionSummary {
        let session = try await reachableSession(sessionId)
        guard session.isCreatedByViewer else { throw AvenError.notThreadCreator }
        return session
    }

    /// A thread on a server that answers: reachable and signed in.
    func reachableSession(_ sessionId: String) async throws -> SessionSummary {
        try await simulateLatency()
        switch current {
        case .offline, .offlineLaunch, .offlineLaunchNoCache: throw AvenError.hostUnreachable
        case .signedOut, .registrationEnabled, .githubOnly: throw AvenError.signedOut
        case .incompatible: throw AvenError.incompatibleServer
        case .sessionExpired: if sessionsRequestCount > 1 { throw AvenError.sessionExpired }
        case .happy, .empty, .error, .liveUpdates: break
        }
        guard let session = store.first(where: { $0.id == sessionId }) else { throw AvenError.notWaitingForInput }
        return session
    }

    func queuedSteers(of sessionId: String) -> [QueuedSteer] {
        (try? storedThread(for: sessionId))?.queuedSteers ?? []
    }

    /// Adds a new thread and tells open screens.
    func add(_ session: SessionSummary) {
        store.append(session)
        // A new thread has no transcript yet; its first message starts it.
        var thread = MockThreads.thread(for: session, hostOnline: true, now: .now)
        thread.items = []
        thread.sandboxPhase = nil
        threads[session.id] = thread
        let event = AgentEvent(
            eventId: "created-\(session.id)", sequence: 1, sessionId: session.id, timestamp: .now, kind: .sessionCreated(session))
        record(event)
        broadcast(event)
    }

    /// Records an event for this session and sends it to open screens.
    func emit(_ sessionId: String, _ kind: AgentEvent.Kind) {
        let sequence = (store.first { $0.id == sessionId }?.lastSequence ?? 0) + 1
        let event = AgentEvent(
            eventId: "mock-\(sessionId)-\(sequence)-\(UUID().uuidString.prefix(6))", sequence: sequence, sessionId: sessionId,
            timestamp: .now, kind: kind)
        record(event)
        broadcast(event)
    }

    /// Stores the change and tells open screens, as the server's next list would.
    func commit(_ sessionId: String, modelLabel: String? = nil, _ change: (inout SessionSummary) -> Void) {
        guard var session = store.first(where: { $0.id == sessionId }) else { return }
        if let modelLabel { threads[sessionId]?.modelLabel = modelLabel }
        change(&session)
        emit(sessionId, .sessionSynced(session))
    }

    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {
        try await simulateLatency()
        switch current {
        case .offline, .offlineLaunch, .offlineLaunchNoCache: throw AvenError.hostUnreachable
        case .signedOut, .registrationEnabled, .githubOnly: throw AvenError.signedOut
        case .incompatible: throw AvenError.incompatibleServer
        case .sessionExpired: if sessionsRequestCount > 1 { throw AvenError.sessionExpired }
        case .happy, .empty, .error, .liveUpdates: break
        }

        guard let session = store.first(where: { $0.id == sessionId }), session.status == .needsInput
        else { throw AvenError.notWaitingForInput }
        // As the server: only the thread's creator answers a request for a secret.
        if session.pendingKind == .secret, !session.isCreatedByViewer {
            throw AvenError(
                code: "conflict", message: "Only the thread's creator can answer a request for a secret.", recoverable: false)
        }

        var sequence = session.lastSequence
        func next(_ kind: AgentEvent.Kind) -> AgentEvent {
            sequence += 1
            return AgentEvent(
                eventId: "resolve-\(sessionId)-\(sequence)", sequence: sequence, sessionId: sessionId, timestamp: .now, kind: kind)
        }
        func item(_ suffix: String, _ kind: ThreadItem.Kind) -> AgentEvent.Kind {
            .threadItemAppended(ThreadItem(id: "\(suffix)-\(sessionId)-\(sequence + 1)", kind: kind, timestamp: .now))
        }

        var confirmation: [AgentEvent]
        switch resolution {
        case .answers(let answers, let scope):
            let values = answers.map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !answers.isEmpty, values.allSatisfy({ !$0.isEmpty }) else { throw AvenError.notWaitingForInput }
            let owner = scope == .personal ? "you only" : "this project"
            let names = answers.map(\.questionId).joined(separator: ", ")
            let reply: ThreadItem.Kind =
                session.pendingKind == .secret ? .meta("Secret saved for \(owner): \(names)") : .userMessage(values.joined(separator: "\n"))
            confirmation = [
                next(item("answer", reply)),
                next(.inputResolved(summary: "Continuing")),
                next(item("ack", .agentMessage("Got it. Continuing with that."))),
                next(
                    .stepAppended(
                        AgentStep(
                            id: "answer-step-\(sessionId)-\(sequence + 1)",
                            kind: .generation,
                            label: "sonnet-5.5 · apply your answer",
                            detail: "streaming",
                            isLive: true
                        ))),
            ]
        case .skipSecrets:
            confirmation = [
                next(item("skip", .meta("Secret not provided"))),
                next(.inputResolved(summary: "Continuing without the secret")),
                next(item("ack", .agentMessage("Continuing without it. I'll leave the deploy step for you."))),
            ]
        case .decline:
            confirmation = [
                next(item("decline", .meta("You declined the question"))),
                next(.inputResolved(summary: nil)),
                next(.runCompleted(summary: "Declined")),
            ]
        }
        for event in confirmation {
            record(event)
            broadcast(event)
        }
    }

    nonisolated func events() -> AsyncStream<AgentEvent> {
        eventStream(sessionId: nil)
    }

    nonisolated func threadEvents(for sessionId: String) -> AsyncStream<AgentEvent> {
        eventStream(sessionId: sessionId)
    }

    nonisolated private func eventStream(sessionId: String?) -> AsyncStream<AgentEvent> {
        let script = scenario == .liveUpdates ? MockFixtures.liveScript(now: now) : []
        let interval = eventInterval
        let keepOpen = keepsStreamOpen

        return AsyncStream { continuation in
            let id = UUID()
            let subscriber = Subscription(sessionId: sessionId, continuation: continuation)
            let task = Task {
                if keepOpen { await self.subscribe(id, subscriber) }
                for event in script {
                    if interval > .zero {
                        try? await Task.sleep(for: interval)
                    }
                    if Task.isCancelled { break }
                    await self.record(event)
                    // Yield even already-applied events: replays after reconnect are normal,
                    // and the client must de-duplicate by sequence.
                    subscriber.yield(event)
                }
                if !keepOpen { continuation.finish() }
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await self.unsubscribe(id) }
            }
        }
    }

    // MARK: - Host-side state

    func storedThread(for sessionId: String) throws -> SessionThread {
        guard let session = store.first(where: { $0.id == sessionId }) else {
            throw AvenError(code: "session_not_found", message: "This thread no longer exists on the server.", recoverable: false)
        }
        if var thread = threads[sessionId] {
            thread.environment.isHostOnline = isHostOnline
            return thread
        }
        let thread = MockThreads.thread(for: session, hostOnline: isHostOnline, now: now)
        threads[sessionId] = thread
        return thread
    }

    private func record(_ event: AgentEvent) {
        store = SessionEventReducer.apply(event, to: store)
        if let thread = try? storedThread(for: event.sessionId) {
            threads[event.sessionId] = ThreadEventReducer.apply(event, to: thread)
        }
    }

    private func subscribe(_ id: UUID, _ subscriber: Subscription) {
        guard current != .offlineLaunch, current != .offlineLaunchNoCache else { return }
        subscribers[id] = subscriber
        // As on the server, attachment starts from current state. The first prompt and run
        // status may arrive between loading the detail and opening its stream.
        guard let sessionId = subscriber.sessionId,
            let session = store.first(where: { $0.id == sessionId }),
            let thread = try? storedThread(for: sessionId)
        else { return }
        let snapshot = ThreadSync(
            items: thread.items, context: thread.context, usage: thread.usage, limits: thread.limits,
            pendingInput: thread.pendingInput, queuedSteers: thread.queuedSteers, hiddenCount: thread.hiddenCount)
        subscriber.yield(
            AgentEvent(
                eventId: "summary-\(id)", sequence: session.lastSequence, sessionId: sessionId, timestamp: .now,
                kind: .sessionSynced(session)))
        subscriber.yield(
            AgentEvent(
                eventId: "thread-\(id)", sequence: session.lastSequence, sessionId: sessionId, timestamp: .now,
                kind: .threadSynced(snapshot)))
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    private func broadcast(_ event: AgentEvent) {
        for continuation in subscribers.values {
            if case .connectionChanged = event.kind, continuation.sessionId == nil { continue }
            continuation.yield(event)
        }
    }
}

extension MockAvenService {
    #if DEBUG
    func revokeMockThreadAccess(_ sessionID: String) {
        store.removeAll { $0.id == sessionID }
        threads.removeValue(forKey: sessionID)
    }
    #endif

    func activeAnnouncement() async throws -> ActivityAnnouncement? {
        try await simulateLatency()
        announcementRequests += 1
        switch announcementScenario {
        case .none: return nil
        case .long: return MockAnnouncements.long
        case .rotating: return announcementRequests <= 2 ? MockAnnouncements.long : MockAnnouncements.replacement
        case .unavailable: throw AvenError.serverUnreachable
        }
    }
}

extension MockAvenService {
    func workspaces() async throws -> WorkspaceSnapshot {
        guard let host = try await currentHost() else { throw AvenError.signedOut }
        guard host.connectionState == .online else { throw AvenError.hostUnreachable }
        var organizations = [MockFixtures.personalWorkspace]
        if current == .happy { organizations.append(MockFixtures.studioWorkspace) }
        return WorkspaceSnapshot(organizations: organizations, activeID: activeOrganizationID)
    }

    func setActiveOrganization(_ organizationID: String) async throws {
        let snapshot = try await workspaces()
        guard snapshot.organizations.contains(where: { $0.id == organizationID }) else { throw AvenError.unsupported }
        guard activeOrganizationID != organizationID else { return }
        inactiveWorkspaceSessions[activeOrganizationID] = store
        store = inactiveWorkspaceSessions.removeValue(forKey: organizationID) ?? MockFixtures.studioSessions(now: now)
        activeOrganizationID = organizationID
    }

    func mentionsInbox() async throws -> MentionsInbox {
        let entries = try await availableMentions()
        return MentionsInbox(mentions: Array(entries.prefix(30)), unreadThreadIDs: Set(entries.filter { !$0.isRead }.map(\.threadId)))
    }

    func markMentionsRead(threadId: String?) async throws {
        _ = try await availableMentions()
        let ids = Set(store.map(\.id))
        for index in mentionEntries.indices
        where ids.contains(mentionEntries[index].threadId)
            && (threadId == nil || mentionEntries[index].threadId == threadId)
        {
            mentionEntries[index].isRead = true
        }
    }

    func mentionedThread(id: String) async throws -> SessionSummary {
        try await reachableSession(id)
    }

    private func availableMentions() async throws -> [ThreadMention] {
        guard let host = try await currentHost() else { throw AvenError.signedOut }
        guard host.connectionState == .online else { throw AvenError.hostUnreachable }
        let ids = Set(store.map(\.id))
        return current == .empty ? [] : mentionEntries.filter { ids.contains($0.threadId) }
    }
}
