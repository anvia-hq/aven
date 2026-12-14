import Foundation
import Testing

@testable import AvenIOS

/// `RemoteAvenService` against a stubbed control plane (no network). Each test gets its own
/// server host, so the stubs of parallel tests never meet.
@Suite("RemoteAvenService")
struct RemoteAvenServiceTests {
    private let server = StubServer()

    @Test func noTokenMeansSignedOut() async throws {
        let service = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        #expect(try await service.currentHost() == nil)
    }

    @Test func readsAndSwitchesTheActiveOrganization() async throws {
        let service = signedIn()
        server.respond(
            "GET /auth/get-session",
            json: [
                "user": ["id": "u-1"], "session": ["activeOrganizationId": "org-personal"],
            ])
        server.respond(
            "GET /auth/organization/list",
            json: [
                ["id": "org-personal", "name": "Personal"], ["id": "org-studio", "name": "Studio"],
            ])
        let snapshot = try await service.workspaces()
        #expect(snapshot.active?.name == "Personal")
        #expect(snapshot.organizations.count == 2)
        let previousScope = try #require(await service.currentClient()).1

        server.respond("POST /auth/organization/set-active", status: 403, text: "Not a member")
        await #expect(throws: AvenError.self) {
            try await service.setActiveOrganization("org-studio")
        }
        #expect(await service.isCurrent(previousScope))

        server.respond("POST /auth/organization/set-active", json: ["id": "org-studio"])
        try await service.setActiveOrganization("org-studio")
        #expect(await !service.isCurrent(previousScope))
        let request = try #require(server.requests.last)
        let body = try #require(request.bodyData)
        #expect(request.url?.path() == "/api/auth/organization/set-active")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(try JSONDecoder().decode([String: String].self, from: body) == ["organizationId": "org-studio"])
    }

    @Test func signInKeepsTheTokenAndSendsItAfterwards() async throws {
        server.respond("POST /auth/sign-in/email", headers: ["set-auth-token": "tok-1"], json: ["user": ["id": "u-1"]])
        server.respond("GET /runtimes", json: [["id": "r-1", "name": "MacBook", "online": true]])
        let store = InMemoryCredentialStore()
        let service = RemoteAvenService(store: store, session: StubServer.session)

        try await service.signIn(server: server.address, email: "me@example.com", password: "secret")

        #expect(store.load()?.token == "tok-1")
        let host = try await service.currentHost()
        #expect(host?.connectionState == .online)
        #expect(host?.onlineRunnerCount == 1)
        #expect(host?.runnerCount == 1)
        let runtimes = server.requests.last { $0.url?.path().hasSuffix("/runtimes") == true }
        #expect(runtimes?.value(forHTTPHeaderField: "authorization") == "Bearer tok-1")
    }

    @Test func wrongPasswordIsAReadableError() async throws {
        server.respond("POST /auth/sign-in/email", status: 401, text: "Invalid email or password")
        let service = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        await #expect(throws: AvenError.self) {
            try await service.signIn(server: server.address, email: "me@example.com", password: "nope")
        }
    }

    @Test func sessionsMapThreadsAndFetchWaitingTranscripts() async throws {
        let service = signedIn()
        server.respond("GET /projects", json: [["id": "p-1", "name": "api", "runtimeId": "r-1"]])
        server.respond(
            "GET /threads",
            json: [
                thread(id: "t-wait", awaitingAnswer: true),
                thread(id: "t-done"),
                thread(id: "t-old", state: "archived"),
            ])
        server.respond(
            "GET /threads/t-wait",
            json: thread(
                id: "t-wait", awaitingAnswer: true,
                messages: [
                    ["id": "m-0", "role": "user", "parts": [["type": "text", "text": "Add a limiter"]]],
                    [
                        "id": "m-1", "role": "assistant",
                        "parts": [
                            [
                                "type": "tool",
                                "tool": [
                                    "id": "q1", "name": "ask_user", "target": "", "status": "running",
                                    "questions": [["id": "store", "text": "Which store?"]],
                                ],
                            ]
                        ],
                    ],
                ]))

        let snapshot = try await service.sessions()

        #expect(snapshot.sessions.map(\.id) == ["t-wait", "t-done"])
        #expect(snapshot.sessions[0].status == .needsInput)
        #expect(snapshot.sessions[0].pendingQuestion == "Which store?")
        #expect(snapshot.sessions[0].projectName == "api")
        #expect(snapshot.sessions[1].status == .idle)
    }

    @Test func answersAreSentWithTheSecretScope() async throws {
        let service = signedIn()
        server.respond("POST /threads/t-1/answer", status: 202, json: [String: String]())

        try await service.resolveInput(sessionId: "t-1", .answers([InputAnswer(questionId: "TOKEN", value: "abc")], secretScope: .personal))

        let body = try #require(server.requests.last?.bodyData)
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["answers"] as? [[String: String]] == [["questionId": "TOKEN", "value": "abc"]])
        #expect(sent["secretScope"] as? String == "personal")
    }

    @Test func mentionsUseTheFullUnreadSetAndCanBeMarkedRead() async throws {
        let service = signedIn()
        server.respond(
            "GET /threads/mentions",
            json: [
                [
                    "threadId": "t-1", "title": "Fix refresh", "authorName": "Maya",
                    "excerpt": "Please review the change", "createdAt": "2026-11-30T10:00:00.000Z", "read": false,
                ]
            ])
        server.respond("GET /threads/mentioned", json: ["t-1", "t-older"])
        server.respond("POST /threads/t-1/mentions/seen", json: ["ok": true])
        server.respond("POST /threads/mentions/read", json: ["ok": true])

        let inbox = try await service.mentionsInbox()
        let mention = try #require(inbox.mentions.first)
        #expect(mention.threadId == "t-1")
        #expect(mention.authorName == "Maya")
        #expect(mention.createdAt != nil)
        #expect(!mention.isRead)
        #expect(inbox.unreadThreadIDs == ["t-1", "t-older"])

        try await service.markMentionsRead(threadId: "t-1")
        try await service.markMentionsRead(threadId: nil)
        #expect(
            server.requests.suffix(2).compactMap { $0.url?.path() } == ["/api/threads/t-1/mentions/seen", "/api/threads/mentions/read"])
    }

    @Test func skippingSecretsSendsSkipSecrets() async throws {
        let service = signedIn()
        server.respond("POST /threads/t-1/answer", status: 202, json: [String: String]())
        try await service.resolveInput(sessionId: "t-1", .skipSecrets(questionIds: ["TOKEN"]))
        let body = try #require(server.requests.last?.bodyData)
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["skipSecrets"] as? Bool == true)
    }

    @Test func declineCallsTheDeclineEndpoint() async throws {
        let service = signedIn()
        server.respond("POST /threads/t-1/decline", status: 202, json: [String: String]())
        try await service.resolveInput(sessionId: "t-1", .decline)
        #expect(server.requests.last?.url?.path() == "/api/threads/t-1/decline")
    }

    @Test func answerWithNothingWaitingIsRefused() async throws {
        let service = signedIn()
        server.respond("POST /threads/t-1/answer", status: 409, text: "The agent is not waiting for an answer")
        await #expect(throws: AvenError.notWaitingForInput) {
            try await service.resolveInput(sessionId: "t-1", .answers([InputAnswer(questionId: "q", value: "yes")], secretScope: .project))
        }
    }

    @Test func otherConflictsShowTheServersReason() async throws {
        let service = signedIn()
        server.respond("POST /threads/t-1/answer", status: 409, text: "Only the thread's creator can answer a request for a secret")
        do {
            try await service.resolveInput(
                sessionId: "t-1", .answers([InputAnswer(questionId: "TOKEN", value: "x")], secretScope: .project))
            Issue.record("should fail")
        } catch let error as AvenError {
            #expect(error.message == "Only the thread's creator can answer a request for a secret")
        }
    }

    @Test func signOutEndsTheSessionOnTheServer() async throws {
        let store = InMemoryCredentialStore(AvenCredentials(server: server.url, token: "tok"))
        let service = RemoteAvenService(store: store, session: StubServer.session)
        server.respond("POST /auth/sign-out", json: ["success": true])

        await service.signOut()

        #expect(store.load() == nil)
        #expect(try await service.currentHost() == nil)
        let request = server.requests.last { $0.url?.path().hasSuffix("/auth/sign-out") == true }
        #expect(request?.value(forHTTPHeaderField: "authorization") == "Bearer tok")
    }

    @MainActor
    @Test func revokedTokenWhilePollingShowsTheSessionEnded() async throws {
        let service = signedIn()
        server.respond("GET /platform/config", json: ["registrationEnabled": false, "githubLogin": false, "emailLogin": true])
        server.respond("GET /runtimes", json: [[String: String]]())
        server.respond("GET /projects", json: [["id": "p-1", "name": "api"]])
        server.respond("GET /threads", json: [thread(id: "t-1")])
        let model = ThreadListViewModel(service: service)
        await model.load()
        #expect(model.state == .loaded)

        server.respond("GET /threads", status: 401, text: "Unauthorized")
        server.respond("GET /projects", status: 401, text: "Unauthorized")
        await model.observeEvents()

        // The threads stay on screen, read-only, under a "sign in again" banner (PRD F-02).
        #expect(model.isSessionExpired)
        #expect(model.state == .loaded)
        #expect(model.sessions.map(\.id) == ["t-1"])
        #expect(model.host?.connectionState == .authExpired)
        #expect(!model.canCreateSession)
    }

    @MainActor
    @Test func pollingRetainsTheListOfflineAndRestoresActionsOnSuccess() async throws {
        let service = signedIn()
        server.respond("GET /runtimes", json: [[String: String]]())
        server.respond("GET /projects", json: [["id": "p-1", "name": "api"]])
        server.respond("GET /threads", json: [thread(id: "t-1")])
        let model = ThreadListViewModel(service: service)
        await model.load()
        let lastUpdate = try #require(model.lastThreadsUpdate)

        server.fail("GET /threads", with: URLError(.notConnectedToInternet))
        var events = service.events().makeAsyncIterator()
        model.apply(try #require(await events.next()))
        #expect(model.readOnlyReason == .offline)
        #expect(model.sessions.map(\.id) == ["t-1"])
        #expect(model.lastThreadsUpdate == lastUpdate)
        #expect(!model.canCreateSession)

        server.respond("GET /threads", json: [thread(id: "t-1")])
        for _ in 0..<3 {
            model.apply(try #require(await events.next()))
            if model.canCreateSession { break }
        }
        #expect(model.readOnlyReason == nil)
        #expect(model.canCreateSession)
        #expect(model.lastThreadsUpdate != lastUpdate)
    }

    @Test func threadCarriesTheSecretRequest() async throws {
        let service = signedIn()
        server.respond("GET /projects", json: [["id": "p-1", "name": "api"]])
        server.respond(
            "GET /threads/t-1/processes",
            json: [
                "processes": [
                    ["id": "p1", "command": "bun run dev", "status": "running", "startedAt": "2026-11-30T10:00:00.000Z"]
                ]
            ])
        server.respond(
            "GET /threads/t-1",
            json: thread(
                id: "t-1", awaitingAnswer: true,
                messages: [
                    ["id": "m-0", "role": "user", "parts": [["type": "text", "text": "Deploy it"]]],
                    [
                        "id": "m-1", "role": "assistant",
                        "parts": [
                            [
                                "type": "tool",
                                "tool": [
                                    "id": "s1", "name": "request_secret", "target": "", "status": "running",
                                    "questions": [["id": "DEPLOY_TOKEN", "text": "Token for the deploy API"]],
                                ],
                            ]
                        ],
                    ],
                ]))

        let thread = try await service.thread(for: "t-1")

        #expect(thread.pendingInput?.kind == .secret)
        #expect(thread.pendingInput?.questions.map(\.id) == ["DEPLOY_TOKEN"])
        #expect(thread.backgroundTasks.map(\.command) == ["bun run dev"])
        #expect(thread.environment.branch == "aven/t-1")
    }

    @Test func emailSignInOffIsExplained() async throws {
        server.respond("GET /platform/config", json: ["registrationEnabled": false, "githubLogin": true, "emailLogin": false])
        let service = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        do {
            try await service.signIn(server: server.address, email: "me@example.com", password: "x")
            Issue.record("sign-in should fail")
        } catch let error as AvenError {
            #expect(error.code == "email_sign_in_off")
            #expect(error.message.contains("GitHub"))
        }
        #expect(!server.requests.contains { $0.url?.path().hasSuffix("/auth/sign-in/email") == true })
    }

    @Test func signInOptionsReadThePlatformConfig() async throws {
        server.respond(
            "GET /platform/config", json: ["registrationEnabled": true, "githubLogin": true, "emailLogin": false, "version": "0.42.0"])
        let service = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        let options = try await service.signInOptions(for: server.address)
        #expect(
            options
                == ServerSignInOptions(
                    server: server.url, emailLogin: false, githubLogin: true, registrationEnabled: true, version: "0.42.0"))
        #expect(options.webURL.absoluteString == "https://\(server.host)/")
    }

    @Test func serverWithoutPlatformConfigAllowsEmailSignIn() async throws {
        let service = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        let options = try await service.signInOptions(for: server.address)
        #expect(options == .legacy(server: server.url))
    }

    @Test func unreadablePlatformConfigMeansIncompatible() async {
        server.respond("GET /platform/config", json: [1, 2])
        let service = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        await #expect(throws: AvenError.incompatibleServer) { try await service.signInOptions(for: server.address) }
    }

    @Test func hostReportsRunnersVersionAndLoad() async throws {
        let service = signedIn()
        server.respond(
            "GET /platform/config", json: ["registrationEnabled": false, "githubLogin": false, "emailLogin": true, "version": "0.42.0"])
        server.respond(
            "GET /runtimes",
            json: [
                [
                    "id": "r-1", "name": "Mac", "online": true, "isCloud": false,
                    "stats": [
                        "cores": 8, "cpuPercent": 40, "memoryUsedBytes": 4, "memoryTotalBytes": 16,
                        "diskUsedBytes": 50, "diskTotalBytes": 100, "sandboxes": 0,
                        "reportedAt": ISO8601DateFormatter().string(from: .now),
                    ],
                ],
                ["id": "r-2", "name": "Cloud", "online": false, "isCloud": true],
            ])

        let host = try #require(try await service.currentHost())
        #expect(host.version == "0.42.0")
        #expect(host.onlineRunnerCount == 1)
        #expect(host.runnerCount == 2)
        #expect(host.metrics == HostMetrics(cpu: 0.4, memory: 0.25, disk: 0.5))

        let runners = try await service.runners()
        #expect(runners.map(\.isCloud) == [false, true])
        #expect(runners[1].metrics == nil)
    }

    @Test func expiredSessionSaysSoUntilSignIn() async throws {
        let store = InMemoryCredentialStore(AvenCredentials(server: server.url, token: "old"))
        let service = RemoteAvenService(store: store, session: StubServer.session)
        server.respond("GET /threads", status: 401, text: "Unauthorized")
        server.respond("GET /projects", status: 401, text: "Unauthorized")

        await #expect(throws: AvenError.sessionExpired) { try await service.sessions() }
        #expect(store.load() == nil)
        // Every later check says the session ended, until the person signs out (or in) here.
        await #expect(throws: AvenError.sessionExpired) { try await service.currentHost() }
        await service.signOut()
        #expect(try await service.currentHost() == nil)
    }

    @Test func unreachableServerIsRecoverable() async throws {
        let service = signedIn()
        server.fail("GET /threads", with: URLError(.cannotConnectToHost))
        server.respond("GET /projects", json: [[String: String]]())
        await #expect(throws: AvenError.serverUnreachable) { try await service.sessions() }
    }

    @Test func threadStreamReplacesItemsAndReportsStatus() async throws {
        let service = signedIn()
        server.respond("GET /projects", json: [["id": "p-1", "name": "api"]])
        server.respond("GET /threads", json: [thread(id: "t-1", running: true)])
        server.respond("GET /threads/t-1", json: thread(id: "t-1", running: true, messages: []))
        _ = try await service.sessions()
        server.respondStream(
            "GET /threads/t-1/events",
            events: [
                #"{"type":"snapshot","messages":[],"running":false}"#,
                #"{"type":"run_start","prompt":"Add a limiter"}"#,
                #"{"type":"text","delta":"On it."}"#,
                #"{"type":"done"}"#,
            ])

        var items: [ThreadItem] = []
        var statuses: [SessionStatus] = []
        for await event in service.threadEvents(for: "t-1") {
            switch event.kind {
            case .threadSynced(let sync): items = sync.items
            case .sessionSynced(let summary): statuses.append(summary.status)
            default: break
            }
            if statuses.last == .idle, items.count == 2 { break }
        }

        #expect(items.map(\.kind) == [.userMessage("Add a limiter"), .agentMessage("On it.")])
        #expect(statuses.contains(.running))
        #expect(statuses.last == .idle)
    }

    // MARK: - Helpers

    @Test func pinsAndChangesGoToTheThreadRoutes() async throws {
        let service = signedIn()
        server.respond("PUT /threads/t-1/pin", json: ["pinnedAt": "2026-12-01T10:00:00.000Z"])
        server.respond("DELETE /threads/t-1/pin", json: ["pinnedAt": NSNull()])
        server.respond("PATCH /threads/t-1", json: thread(id: "t-1"))

        #expect(try await service.setPinned(true, sessionId: "t-1") == RemoteMapping.date("2026-12-01T10:00:00.000Z"))
        #expect(try await service.setPinned(false, sessionId: "t-1") == nil)
        try await service.update(.state(.archived), sessionId: "t-1")
        try await service.update(.rename("New name"), sessionId: "t-1")

        let patches = server.requests.filter { $0.httpMethod == "PATCH" }.compactMap(\.bodyData)
        let bodies = try patches.map { try JSONSerialization.jsonObject(with: $0) as? [String: String] }
        #expect(bodies == [["state": "archived"], ["title": "New name"]])
    }

    /// The "own" routes answer 404 to anyone but the thread's creator.
    @Test func changingSomeoneElsesThreadIsRefused() async throws {
        let service = signedIn()
        server.respond("PUT /threads/t-2/pin", status: 404, text: "Thread not found")
        await #expect(throws: AvenError.notThreadCreator) {
            _ = try await service.setPinned(true, sessionId: "t-2")
        }
    }

    @Test func diffAsksForTheScopeAndParsesThePatch() async throws {
        let service = signedIn()
        server.respond(
            "GET /threads/t-1/diff",
            json: [
                "available": true, "truncated": false, "branch": "aven/t-1",
                "patch": "diff --git a/a.ts b/a.ts\n--- a/a.ts\n+++ b/a.ts\n@@ -1 +1 @@\n-old\n+new\n",
            ])
        server.respond("GET /threads/t-2/diff", json: ["available": false])

        let diff = try #require(try await service.diff(sessionId: "t-1", scope: .unshipped))
        #expect(diff.files.map(\.path) == ["a.ts"])
        #expect(diff.additions == 1 && diff.deletions == 1)
        let request = server.requests.last { $0.url?.path().hasSuffix("/t-1/diff") == true }
        #expect(request?.url?.query() == "scope=unshipped")

        #expect(try await service.diff(sessionId: "t-2", scope: .turn) == nil)
    }

    @Test func accountComesFromTheSession() async throws {
        let service = signedIn()
        server.respond(
            "GET /auth/get-session",
            json: ["session": ["activeOrganizationId": "o-1"], "user": ["id": "u-me", "email": "me@example.com", "name": "Me"]])
        #expect(try await service.account() == Account(name: "Me", email: "me@example.com"))
    }

    /// A stale load report stays on the runner (Settings dims it) but never reaches the header.
    @Test func staleRunnerLoadIsKeptButNotShownAsCurrent() async throws {
        let service = signedIn()
        let old = ISO8601DateFormatter().string(from: Date.now.addingTimeInterval(-600))
        server.respond(
            "GET /runtimes",
            json: [
                [
                    "id": "r-1", "name": "build-box", "online": true,
                    "stats": [
                        "cpuPercent": 50, "memoryUsedBytes": 1, "memoryTotalBytes": 2, "diskUsedBytes": 1, "diskTotalBytes": 4,
                        "reportedAt": old,
                    ],
                ]
            ])
        let runner = try #require(try await service.runners().first)
        #expect(runner.metrics?.cpu == 0.5)
        #expect(runner.hasStaleMetrics(now: .now))
        #expect(try await service.currentHost()?.metrics == nil)
    }

    /// Only the thread's creator answers a secret, so the list marks threads someone else started.
    @Test func sessionsKnowWhichThreadsSomeoneElseCreated() async throws {
        let service = signedIn()
        server.respond("GET /auth/get-session", json: ["session": ["activeOrganizationId": "o-1"], "user": ["id": "u-me"]])
        server.respond("GET /projects", json: [["id": "p-1", "name": "api"]])
        var mine = thread(id: "t-mine")
        mine["createdBy"] = "u-me"
        var theirs = thread(id: "t-theirs")
        theirs["createdBy"] = "u-sam"
        theirs["createdByName"] = "Sam Rivera"
        server.respond("GET /threads", json: [mine, theirs])

        let snapshot = try await service.sessions()
        let sessions = snapshot.sessions

        #expect(snapshot.scope == ThreadListScope(server: server.url.absoluteString, viewerID: "u-me", organizationID: "o-1"))
        #expect(sessions.first { $0.id == "t-mine" }?.isCreatedByViewer == true)
        let other = sessions.first { $0.id == "t-theirs" }
        #expect(other?.isCreatedByViewer == false)
        #expect(other?.creatorName == "Sam Rivera")
    }

    private func signedIn() -> RemoteAvenService {
        RemoteAvenService(
            store: InMemoryCredentialStore(AvenCredentials(server: server.url, token: "tok")),
            session: StubServer.session,
            pollInterval: .milliseconds(50),
            reconnectDelay: .seconds(30)
        )
    }

    private func thread(
        id: String, running: Bool = false, awaitingAnswer: Bool = false, state: String = "open",
        messages: [[String: Any]]? = nil
    ) -> [String: Any] {
        var json: [String: Any] = [
            "id": id, "projectId": "p-1", "title": "Thread \(id)", "running": running,
            "awaitingAnswer": awaitingAnswer, "state": state, "lastRunBy": "u-1",
            "updatedAt": "2026-11-30T10:00:00.000Z", "pullRequests": [],
        ]
        if let messages {
            json["messages"] = messages
            json["hidden"] = 0
        }
        return json
    }
}
