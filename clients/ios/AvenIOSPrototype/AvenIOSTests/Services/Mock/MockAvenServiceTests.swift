import Testing

@testable import AvenIOS

@Suite("MockAvenService scenarios")
struct MockAvenServiceTests {
    @Test func happyHasOnlineHostAndEveryGroup() async throws {
        let mock = makeMock(.happy)
        let host = try #require(try await mock.currentHost())
        #expect(host.connectionState == .online)

        let snapshot = try await mock.sessions()
        #expect(!snapshot.isFromCache)
        let groups = Set(snapshot.sessions.map { ThreadGroup(status: $0.status) })
        #expect(groups == Set(ThreadGroup.statusGroups))
    }

    @Test func happyContainsPRDScenarioSession() async throws {
        let sessions = try await makeMock(.happy).sessions().sessions
        let auth = try #require(sessions.first { $0.title == "Fix auth refresh" })
        #expect(auth.status == .needsInput)
        #expect(auth.pendingInputCount == 1)
    }

    @Test func emptyReturnsNoSessions() async throws {
        #expect(try await makeMock(.empty).sessions().sessions.isEmpty)
    }

    @Test func offlineReturnsCachedDataAndOfflineHost() async throws {
        let mock = makeMock(.offline)
        #expect(try await mock.currentHost()?.connectionState == .offline)
        let snapshot = try await mock.sessions()
        #expect(snapshot.isFromCache)
        #expect(!snapshot.sessions.isEmpty)
    }

    @Test func signedOutHasNoHost() async throws {
        #expect(try await makeMock(.signedOut).currentHost() == nil)
    }

    @Test func errorFailsOnceThenRecovers() async throws {
        let mock = makeMock(.error)
        await #expect(throws: AvenError.hostUnreachable) {
            _ = try await mock.sessions()
        }
        let recovered = try await mock.sessions()
        #expect(!recovered.sessions.isEmpty)
    }

    @Test func liveUpdatesStreamsScriptAndPersistsIt() async throws {
        let mock = makeMock(.liveUpdates)
        var received: [AgentEvent] = []
        for await event in mock.events() {
            received.append(event)
        }
        #expect(received == MockFixtures.liveScript(now: referenceDate))

        // Host-side state reflects the run, like a durable host would.
        let sessions = try await mock.sessions().sessions
        let rate = try #require(sessions.first { $0.id == MockFixtures.SessionID.rateLimiter })
        #expect(rate.status == .idle)
    }

    @Test func nonLiveScenariosFinishStreamImmediately() async {
        var count = 0
        for await _ in makeMock(.happy).events() { count += 1 }
        #expect(count == 0)
    }

    @Test func everySessionHasAThread() async throws {
        let mock = makeMock(.happy)
        for session in try await mock.sessions().sessions {
            let thread = try await mock.thread(for: session.id)
            #expect(thread.sessionId == session.id)
            #expect(!thread.items.isEmpty)
        }
    }

    private func answer(_ value: String, id: String = "rotation") -> InputResolution {
        .answers([InputAnswer(questionId: id, value: value)], secretScope: .project)
    }

    @Test func answerResolvesTheQuestionOnTheHost() async throws {
        let mock = makeMock(.happy)
        try await mock.resolveInput(sessionId: MockFixtures.SessionID.authRefresh, answer("Near expiry"))
        let auth = try #require(try await mock.sessions().sessions.first { $0.id == MockFixtures.SessionID.authRefresh })
        #expect(auth.status == .running)
        let thread = try await mock.thread(for: MockFixtures.SessionID.authRefresh)
        #expect(thread.items.contains { $0.kind == .userMessage("Near expiry") })
    }

    @Test func answerIsRejectedWhenTheAgentIsNotWaiting() async {
        await #expect(throws: AvenError.notWaitingForInput) {
            try await makeMock(.happy).resolveInput(sessionId: MockFixtures.SessionID.rateLimiter, answer("hi"))
        }
        await #expect(throws: AvenError.notWaitingForInput) {
            try await makeMock(.happy).resolveInput(sessionId: MockFixtures.SessionID.authRefresh, answer("  "))
        }
    }

    @Test func declineStopsTheRun() async throws {
        let mock = makeMock(.happy)
        try await mock.resolveInput(sessionId: MockFixtures.SessionID.authRefresh, .decline)
        let auth = try #require(try await mock.sessions().sessions.first { $0.id == MockFixtures.SessionID.authRefresh })
        #expect(auth.status == .idle)
        #expect(try await mock.thread(for: auth.id).pendingInput == nil)
    }

    @Test func secretIsSavedWithoutShowingItsValue() async throws {
        let mock = makeMock(.happy)
        let id = MockFixtures.SessionID.stagingDeploy
        #expect(try await mock.thread(for: id).pendingInput?.kind == .secret)
        try await mock.resolveInput(sessionId: id, answer("s3cr3t-value", id: "STAGING_DEPLOY_TOKEN"))
        let thread = try await mock.thread(for: id)
        #expect(thread.items.contains { $0.kind == .meta("Secret saved for this project: STAGING_DEPLOY_TOKEN") })
        #expect(
            !thread.items.contains { item in
                if case .userMessage(let text) = item.kind { return text.contains("s3cr3t") }
                return false
            })
    }

    @Test func runnersComeWithTheirLoad() async throws {
        let runners = try await makeMock(.happy).runners()
        #expect(runners.count == 3)
        #expect(runners.first?.metrics != nil)
        await #expect(throws: AvenError.hostUnreachable) { try await makeMock(.offline).runners() }
    }
}
