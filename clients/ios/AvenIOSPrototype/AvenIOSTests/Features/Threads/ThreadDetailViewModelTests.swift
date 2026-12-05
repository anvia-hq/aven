import Foundation
import Testing

@testable import AvenIOS

@MainActor
@Suite("ThreadDetailViewModel")
struct ThreadDetailViewModelTests {
    private func fixture(_ id: String) -> SessionSummary {
        MockFixtures.sessions(now: referenceDate).first { $0.id == id }!
    }

    @Test func loadsTheThread() async {
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.authRefresh), service: makeMock(.happy))
        await model.load()
        #expect(model.state == .loaded)
        #expect(model.thread?.items.last?.id == "auth-question")
    }

    @Test func signedOutLoadFails() async {
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.authRefresh), service: makeMock(.signedOut))
        await model.load()
        #expect(model.state == .error(.signedOut))
    }

    @Test func choicesAndDeclineResolveTheQuestion() async throws {
        let service = makeMock(.happy, keepsStreamOpen: true)
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.authRefresh), service: service)
        await model.load()
        #expect(model.singleQuestion?.choices.map(\.label) == ["Every request", "Near expiry"])

        let observer = Task { await model.observeEvents() }
        try await Task.sleep(for: .milliseconds(50))
        await model.choose(.init(label: "Every request", value: "Every request"))
        try await Task.sleep(for: .milliseconds(50))
        observer.cancel()

        #expect(model.session.status == .running)
        #expect(model.pendingInput == nil)
        #expect(model.thread?.items.contains { $0.kind == .userMessage("Every request") } == true)
    }

    @Test func declineEndsTheRun() async throws {
        let service = makeMock(.happy, keepsStreamOpen: true)
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.authRefresh), service: service)
        await model.load()
        let observer = Task { await model.observeEvents() }
        try await Task.sleep(for: .milliseconds(50))
        await model.decline()
        try await Task.sleep(for: .milliseconds(50))
        observer.cancel()
        #expect(model.session.status == .idle)
        #expect(!model.canAnswer)
    }

    @Test func secretRequestUsesTheFormNotTheTextField() async {
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.stagingDeploy), service: makeMock(.happy))
        await model.load()
        #expect(model.pendingInput?.kind == .secret)
        #expect(model.singleQuestion == nil)
        model.draft = "typed"
        #expect(!model.canSend)
    }

    @Test func composerOnlyAcceptsTextWhileTheAgentWaits() async {
        let waiting = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.authRefresh), service: makeMock(.happy))
        await waiting.load()
        #expect(waiting.canAnswer)
        #expect(!waiting.canSend) // empty draft
        waiting.draft = "   "
        #expect(!waiting.canSend)
        waiting.draft = "Near expiry"
        #expect(waiting.canSend)

        let running = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.rateLimiter), service: makeMock(.happy))
        await running.load()
        #expect(!running.canAnswer)
    }

    @Test func answerIsConfirmedByHostEvents() async throws {
        let service = makeMock(.happy, keepsStreamOpen: true)
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.authRefresh), service: service)
        await model.load()

        let observer = Task { await model.observeEvents() }
        // Let the observer subscribe before the answer is broadcast.
        try await Task.sleep(for: .milliseconds(50))

        model.draft = "Near expiry"
        await model.send()
        try await Task.sleep(for: .milliseconds(50))
        observer.cancel()

        #expect(model.sendError == nil)
        #expect(model.draft.isEmpty)
        #expect(model.session.status == .running)
        #expect(model.session.pendingQuestion == nil)
        #expect(model.answeredQuestionIds.contains("auth-question"))
        #expect(model.thread?.items.contains { $0.kind == .userMessage("Near expiry") } == true)
        #expect(!model.canAnswer)
    }

    @Test func offlineAnswerIsBlockedAndKeepsTheDraft() async {
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.authRefresh), service: makeMock(.offline))
        await model.load()
        model.draft = "Near expiry"
        await model.send()
        #expect(model.readOnlyReason == .offline)
        #expect(!model.canAnswer)
        #expect(!model.canSend)
        #expect(model.sendError == nil)
        #expect(model.draft == "Near expiry")
        #expect(!model.isSending)
    }

    @Test func liveScriptUpdatesAnOpenThread() async {
        let model = ThreadDetailViewModel(session: fixture(MockFixtures.SessionID.rateLimiter), service: makeMock(.liveUpdates))
        await model.load()
        await model.observeEvents()
        #expect(model.session.status == .idle)
        #expect(model.thread?.items.last?.id == "rate-done")
        #expect(model.answeredQuestionIds.contains("rate-question"))
    }
}

@MainActor
@Suite("ThreadDetailViewModel connection")
struct ThreadDetailConnectionTests {
    private func connection(_ state: StreamConnection, sessionId: String) -> AgentEvent {
        AgentEvent(eventId: "c-\(state)", sequence: 1, sessionId: sessionId, timestamp: referenceDate, kind: .connectionChanged(state))
    }

    @Test func reconnectingShowsUntilTheNextSnapshot() async {
        let session = MockFixtures.sessions(now: referenceDate).first { $0.id == MockFixtures.SessionID.rateLimiter }!
        let model = ThreadDetailViewModel(session: session, service: makeMock(.happy))
        await model.load()
        let before = model.session

        model.apply(connection(.reconnecting, sessionId: session.id))
        #expect(model.isReconnecting)
        #expect(model.session == before)

        model.apply(
            AgentEvent(
                eventId: "snap", sequence: 99, sessionId: session.id, timestamp: referenceDate,
                kind: .threadSynced(ThreadSync(items: model.thread?.items ?? []))))
        #expect(!model.isReconnecting)
    }

    @Test func connectionEventsLeaveTheListAlone() {
        let sessions = [session("a")]
        let event = AgentEvent(
            eventId: "c", sequence: 50, sessionId: "a", timestamp: referenceDate, kind: .connectionChanged(.reconnecting))
        #expect(SessionEventReducer.apply(event, to: sessions) == sessions)
    }
}
