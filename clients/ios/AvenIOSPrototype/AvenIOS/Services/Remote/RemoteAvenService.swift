import Foundation

/// `AvenService` backed by a real Aven control plane, following the native client contract
/// (`docs/products/0004-native-client-contract.md` in the Aven repo).
///
/// - The session list comes from `GET /threads` and is re-fetched every `pollInterval` while
///   the home screen listens; the contract has no list-wide stream.
/// - A thread screen attaches to `GET /threads/:id/events` (SSE), folds events with `Transcript`
///   (Aven's reducer) and reconnects after drops; each reconnect starts with a snapshot.
/// - Every state change is the server's: the client only re-renders what it reports.
actor RemoteAvenService: AvenService, SignInService {
    private let store: any CredentialStore
    /// Shared with the sign-in check in `RemoteAvenService+SignIn.swift`.
    let session: URLSession
    let pollInterval: Duration
    private let reconnectDelay: Duration

    private var client: AvenAPIClient?
    /// One counter for every event this service emits, so per-session sequences only grow.
    private var sequence = 0
    private var projectNames: [String: String] = [:]
    private var knownThreads: [String: WireThread] = [:]
    private var lastSummaries: [String: SessionSummary] = [:]
    /// The signed-in user's id (`/auth/get-session`), to tell threads someone else created.
    private(set) var viewerId: String?
    private var threadListScope: ThreadListScope?
    /// Bumped on sign-in, sign-out and workspace changes to invalidate older requests.
    private var accountGeneration = 0
    /// Orders list fetches: a slower, older fetch never replaces a newer one's result.
    private var fetchGeneration = 0
    private var appliedFetchGeneration = 0
    /// Set by a `401`; `currentHost()` then reports `sessionExpired` instead of "signed out".
    private var hasExpiredSession = false

    init(
        store: any CredentialStore = KeychainCredentialStore(),
        session: URLSession = AvenAPIClient.cookielessSession(),
        pollInterval: Duration = .seconds(5),
        reconnectDelay: Duration = .seconds(2)
    ) {
        self.store = store
        self.session = session
        self.pollInterval = pollInterval
        self.reconnectDelay = reconnectDelay
        if let credentials = store.load() {
            client = AvenAPIClient(baseURL: credentials.server, token: credentials.token, session: session)
        }
    }

    // MARK: - Account

    var isSignedIn: Bool { client != nil }

    /// Signs in to the server a person typed and keeps the session in the Keychain.
    func signIn(server: String, email: String, password: String) async throws {
        do {
            let url = try AvenAPIClient.normalize(server: server)
            let anonymous = AvenAPIClient(baseURL: url, session: session)
            // An older server may lack /platform/config; then email sign-in is all it had.
            if let config = try? await anonymous.platformConfig(), !config.emailLogin {
                throw AvenError(
                    code: "email_sign_in_off",
                    message: config.githubLogin
                        ? "This server only allows GitHub sign-in, which the app can't do yet. Sign in on the web instead."
                        : "This server doesn't allow email sign-in.",
                    recoverable: false
                )
            }
            let token = try await anonymous.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            try storeSession(token, for: anonymous)
        } catch let error as AvenAPIError {
            switch error {
            case .http(401, _), .http(403, _):
                throw AvenError.wrongCredentials
            case .http(_, let message):
                throw AvenError(code: "sign_in_failed", message: message, recoverable: true)
            case .invalidServer, .missingToken:
                throw AvenError(code: "sign_in_failed", message: error.errorDescription ?? AvenError.unknown.message, recoverable: true)
            }
        } catch {
            throw mapped(error)
        }
    }

    /// Ends the session here and, best effort, on the server; open thread streams stop.
    func signOut() async {
        let signedIn = client
        forgetSession()
        hasExpiredSession = false
        try? await signedIn?.signOut()
    }

    /// Drops the session locally (after a `401` the server has already dropped it).
    private func forgetSession() {
        store.clear()
        client = nil
        accountGeneration += 1
        resetCaches()
    }

    private func resetCaches() {
        projectNames = [:]
        knownThreads = [:]
        lastSummaries = [:]
        viewerId = nil
        threadListScope = nil
    }

    // MARK: - AvenService

    func account() async throws -> Account? {
        guard let (client, generation) = currentClient() else { throw AvenError.signedOut }
        do {
            let currentUser = try await client.currentUser()
            try requireCurrent(generation)
            guard let user = currentUser else { return nil }
            viewerId = user.id
            return user.email.map { Account(name: user.name, email: $0) }
        } catch {
            try requireCurrent(generation)
            throw mapped(error)
        }
    }

    func currentHost() async throws -> Host? {
        guard let (client, generation) = currentClient() else {
            if hasExpiredSession { throw AvenError.sessionExpired }
            return nil
        }
        do {
            async let configRequest = try? client.platformConfig()
            let runners = try await fetchRunners()
            let version = await configRequest?.version
            try requireCurrent(generation)
            let busiest = runners.compactMap { $0.currentMetrics(now: .now) }.max { $0.cpu < $1.cpu }
            return Host(
                id: client.baseURL.absoluteString,
                name: client.baseURL.host() ?? "Aven",
                connectionState: .online,
                lastSeenAt: .now,
                metrics: busiest,
                version: version,
                onlineRunnerCount: runners.filter(\.isOnline).count,
                runnerCount: runners.count,
                webURL: client.baseURL
            )
        } catch {
            try requireCurrent(generation)
            throw mapped(error)
        }
    }

    func runners() async throws -> [Runner] {
        guard let (_, generation) = currentClient() else { throw AvenError.signedOut }
        do {
            let runners = try await fetchRunners()
            try requireCurrent(generation)
            return runners
        } catch {
            try requireCurrent(generation)
            throw mapped(error)
        }
    }

    private func fetchRunners() async throws -> [Runner] {
        guard let client else { throw AvenError.signedOut }
        let now = Date.now
        return try await client.runtimes().map { RemoteMapping.runner($0, now: now) }
    }

    func sessions() async throws -> SessionsSnapshot {
        let scope = accountGeneration
        let (summaries, isNewest) = try await orderedFetch()
        try requireCurrent(scope)
        if isNewest { lastSummaries = Dictionary(uniqueKeysWithValues: summaries.map { ($0.id, $0) }) }
        return SessionsSnapshot(sessions: summaries, isFromCache: false, scope: threadListScope)
    }

    /// Fetches the list and says whether no newer fetch finished first (actor reentrancy).
    private func orderedFetch() async throws -> (summaries: [SessionSummary], isNewest: Bool) {
        fetchGeneration += 1
        let generation = fetchGeneration
        let summaries = try await fetchSummaries()
        guard generation > appliedFetchGeneration else { return (summaries, false) }
        appliedFetchGeneration = generation
        return (summaries, true)
    }

    nonisolated func threadEvents(for sessionId: String) -> AsyncStream<AgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                var lastSummary: SessionSummary?
                var failures = 0
                // Items keep one timestamp per stream, so a token re-maps text, not every row.
                let streamStarted = Date.now
                guard let (client, account) = await self.currentClient() else {
                    continuation.finish()
                    return
                }
                streaming: while !Task.isCancelled {
                    var transcript = Transcript()
                    do {
                        for try await wireEvent in client.events(threadId: sessionId) {
                            guard await self.isCurrent(account) else { break streaming }
                            failures = 0
                            transcript.apply(wireEvent)
                            if let steer = RemoteMapping.steerEvent(wireEvent) {
                                continuation.yield(await self.makeEvent(sessionId: sessionId, kind: steer))
                            }
                            let update = await self.threadUpdate(
                                for: sessionId, transcript: transcript, lastSummary: lastSummary, at: streamStarted)
                            lastSummary = update.summary
                            for event in update.events { continuation.yield(event) }
                        }
                    } catch let error as AvenAPIError where error.status == 401 {
                        await self.sessionExpired(account)
                        break
                    } catch let error as AvenAPIError where Self.isFinal(error) {
                        break
                    } catch is DecodingError {
                        break
                    } catch {
                        // Dropped connection: reattach below; the next snapshot replaces everything.
                    }
                    guard await self.isCurrent(account) else { break }
                    continuation.yield(await self.makeEvent(sessionId: sessionId, kind: .connectionChanged(.reconnecting)))
                    failures += 1
                    try? await Task.sleep(for: Self.backoff(after: failures, base: reconnectDelay))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func thread(for sessionId: String) async throws -> SessionThread {
        guard let (client, generation) = currentClient() else { throw AvenError.signedOut }
        do {
            async let processesRequest = try? client.processes(threadId: sessionId)
            let detail = try await client.thread(id: sessionId)
            let transcript = Self.transcript(of: detail)
            let projects = projectNames[detail.thread.projectId] == nil ? try await names(of: client.projects()) : projectNames
            let processes = await processesRequest ?? []
            try requireCurrent(generation)
            knownThreads[sessionId] = detail.thread
            projectNames = projects
            return SessionThread(
                sessionId: sessionId,
                items: RemoteMapping.items(from: transcript, at: RemoteMapping.date(detail.thread.updatedAt) ?? .now),
                environment: ThreadEnvironment(
                    hostName: client.baseURL.host() ?? "Aven",
                    isHostOnline: true,
                    projectName: projectNames[detail.thread.projectId] ?? "Project",
                    repository: nil,
                    branch: detail.thread.pullRequests.first?.branch
                        ?? (detail.thread.lastRunBy == nil ? nil : RemoteMapping.threadBranch(sessionId))
                ),
                context: ContextUsage(usedTokens: 0, windowTokens: 0),
                usage: RemoteMapping.usage(.zero),
                limits: [],
                backgroundTasks: processes.map { RemoteMapping.backgroundTask($0, now: .now) },
                modelLabel: detail.thread.modelId,
                pendingInput: transcript.pendingQuestion.flatMap(RemoteMapping.pendingInput(from:)),
                hiddenCount: detail.hidden
            )
        } catch {
            try requireCurrent(generation)
            throw mapped(error)
        }
    }

    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {
        guard let client else { throw AvenError.signedOut }
        do {
            if let body = RemoteMapping.answerBody(for: resolution) {
                try await client.answer(threadId: sessionId, body: body)
            } else {
                try await client.decline(threadId: sessionId)
            }
        } catch let error as AvenAPIError where error.status == 409 {
            // 409 covers "nothing is waiting" and rules such as "only the creator answers a secret".
            let message = error.errorDescription ?? ""
            if message.localizedCaseInsensitiveContains("not waiting") { throw AvenError.notWaitingForInput }
            throw AvenError(code: "conflict", message: message.isEmpty ? AvenError.notWaitingForInput.message : message, recoverable: false)
        } catch let error as AvenAPIError where error.status == 422 {
            throw AvenError(
                code: "invalid_answer", message: error.errorDescription ?? "The server didn't take that answer.", recoverable: true)
        } catch let error as AvenAPIError where error.status == 404 {
            throw AvenError(
                code: "not_found", message: "This thread is gone, or you can't answer it.", recoverable: false)
        } catch {
            throw mapped(error)
        }
    }

    // MARK: - Polling

    /// Re-fetches the list and returns a `sessionSynced` event for every session that changed.
    func poll() async throws -> [AgentEvent] {
        let scope = accountGeneration
        let (summaries, isNewest) = try await orderedFetch()
        try requireCurrent(scope)
        guard isNewest else { return [] }
        var events: [AgentEvent] = []
        for summary in summaries where !Self.sameContent(lastSummaries[summary.id], summary) {
            events.append(makeEvent(sessionId: summary.id, kind: .sessionSynced(summary)))
        }
        lastSummaries = Dictionary(uniqueKeysWithValues: summaries.map { ($0.id, $0) })
        return events
    }

    private func fetchSummaries() async throws -> [SessionSummary] {
        guard let (client, generation) = currentClient() else { throw AvenError.signedOut }
        do {
            async let threadsRequest = client.threads()
            async let projectsRequest = client.projects()
            let auth = threadListScope == nil ? try? await client.authSession() : nil
            let threads = try await threadsRequest.filter { $0.state != "archived" }
            let projects = names(of: try await projectsRequest)

            // Live and waiting threads get their transcript too, for the question and current steps.
            let live = threads.filter { $0.running || $0.awaitingAnswer }.prefix(10).map(\.id)
            let transcripts = await withTaskGroup(of: (String, Transcript)?.self) { group in
                for id in live {
                    group.addTask {
                        guard let detail = try? await client.thread(id: id) else { return nil }
                        return (id, Self.transcript(of: detail))
                    }
                }
                var found: [String: Transcript] = [:]
                for await pair in group { if let pair { found[pair.0] = pair.1 } }
                return found
            }

            try requireCurrent(generation)
            if let viewerID = auth?.user?.id {
                viewerId = viewerID
                threadListScope = ThreadListScope(
                    server: client.baseURL.absoluteString, viewerID: viewerID, organizationID: auth?.session?.activeOrganizationId)
            }
            projectNames = projects
            for thread in threads { knownThreads[thread.id] = thread }
            return threads.map { thread in
                RemoteMapping.summary(
                    thread: thread, projectName: projectNames[thread.projectId], transcript: transcripts[thread.id], viewerId: viewerId)
            }
        } catch {
            try requireCurrent(generation)
            throw mapped(error)
        }
    }

    // MARK: - Thread stream

    private func threadUpdate(
        for sessionId: String, transcript: Transcript, lastSummary: SessionSummary?, at date: Date
    ) -> (events: [AgentEvent], summary: SessionSummary?) {
        let sync = ThreadSync(
            items: RemoteMapping.items(from: transcript, at: date),
            context: RemoteMapping.context(transcript),
            usage: RemoteMapping.usage(transcript.totals),
            limits: RemoteMapping.limits(transcript.limits, now: .now),
            pendingInput: transcript.pendingQuestion.flatMap(RemoteMapping.pendingInput(from:)),
            queuedSteers: transcript.steers.map { QueuedSteer(id: $0.id, text: $0.prompt) },
            hiddenCount: transcript.hidden
        )
        var events = [makeEvent(sessionId: sessionId, kind: .threadSynced(sync))]

        if let thread = knownThreads[sessionId] {
            let summary = RemoteMapping.summary(
                thread: thread,
                projectName: projectNames[thread.projectId],
                transcript: transcript,
                updatedAt: lastSummary?.updatedAt ?? RemoteMapping.date(thread.updatedAt),
                viewerId: viewerId
            )
            if !Self.sameContent(lastSummary, summary) {
                var stamped = summary
                stamped.updatedAt = lastSummary == nil ? summary.updatedAt : .now
                events.append(makeEvent(sessionId: sessionId, kind: .sessionSynced(stamped)))
                return (events, stamped)
            }
        }
        return (events, lastSummary)
    }

    // MARK: - Helpers

    /// The signed-in client and its account generation; extensions in other files use it.
    func currentClient() -> (AvenAPIClient, Int)? {
        client.map { ($0, accountGeneration) }
    }

    func isCurrent(_ account: Int) -> Bool {
        client != nil && account == accountGeneration
    }

    /// A `401` on a stream: forget the session unless the person already signed in again.
    private func sessionExpired(_ account: Int) {
        guard account == accountGeneration else { return }
        forgetSession()
        hasExpiredSession = true
    }

    private func makeEvent(sessionId: String, kind: AgentEvent.Kind) -> AgentEvent {
        sequence += 1
        return AgentEvent(eventId: "remote-\(sequence)", sequence: sequence, sessionId: sessionId, timestamp: .now, kind: kind)
    }

}

extension RemoteAvenService {
    func storeSession(_ token: String, for server: AvenAPIClient) throws {
        do {
            try store.save(AvenCredentials(server: server.baseURL, token: token))
        } catch let failure as KeychainCredentialStore.Failure {
            throw AvenError(code: "keychain", message: failure.errorDescription ?? AvenError.unknown.message, recoverable: true)
        }
        client = server.with(token: token)
        hasExpiredSession = false
        accountGeneration += 1
        resetCaches()
    }

    func invalidateWorkspace() {
        accountGeneration += 1
        resetCaches()
    }

    /// Wire and transport errors as the app's `AvenError`. A `401` ends the session.
    func mapped(_ error: Error) -> Error {
        switch error {
        case is CancellationError, is AvenError:
            return error
        case let error as AvenAPIError:
            if error.status == 401 {
                // The server dropped the session; say so until the person signs in or out.
                forgetSession()
                hasExpiredSession = true
                return AvenError.sessionExpired
            }
            return AvenError(
                code: error.status.map { "http_\($0)" } ?? "invalid_server",
                message: error.errorDescription ?? AvenError.unknown.message,
                recoverable: (error.status ?? 500) >= 500
            )
        case let error as URLError where error.code == .cancelled:
            return CancellationError()
        case is URLError:
            return AvenError.serverUnreachable
        case is DecodingError:
            return AvenError.incompatibleServer
        default:
            return AvenError.unknown
        }
    }
}

extension RemoteAvenService {
    /// Keeps a thread this client created, so its stream can name its project at once.
    func remember(_ thread: WireThread, projectName: String) {
        knownThreads[thread.id] = thread
        projectNames[thread.projectId] = projectName
    }

    fileprivate func names(of projects: [WireProject]) -> [String: String] {
        Dictionary(projects.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }
}

extension RemoteAvenService {
    /// A status that retrying will not fix: a client error, except timeouts and rate limits.
    fileprivate static func isFinal(_ error: AvenAPIError) -> Bool {
        guard let status = error.status else { return error == .invalidServer }
        return (400..<500).contains(status) && status != 408 && status != 429
    }

    /// 2 s, 4 s, 8 s… up to 30 s between reconnects.
    fileprivate static func backoff(after failures: Int, base: Duration) -> Duration {
        min(base * Int(pow(2, Double(max(0, failures - 1)))), .seconds(30))
    }

    /// Equal apart from bookkeeping (sequence, timestamps).
    fileprivate static func sameContent(_ lhs: SessionSummary?, _ rhs: SessionSummary) -> Bool {
        guard var lhs else { return false }
        var rhs = rhs
        lhs.lastSequence = 0
        rhs.lastSequence = 0
        lhs.updatedAt = .distantPast
        rhs.updatedAt = .distantPast
        lhs.runStartedAt = nil
        rhs.runStartedAt = nil
        return lhs == rhs
    }

    /// A thread's detail as a transcript; its stored error counts as a failed latest run.
    static func transcript(of detail: WireThreadDetail) -> Transcript {
        Transcript(messages: detail.messages, running: detail.thread.running, error: detail.thread.lastError, hidden: detail.hidden)
    }
}
