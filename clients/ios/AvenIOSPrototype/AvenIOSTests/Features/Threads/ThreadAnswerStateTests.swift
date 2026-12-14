import Foundation
import Testing

@testable import AvenIOS

/// A host whose answers fail as scripted, to drive the composer's error states.
private actor ScriptedAnswerService: AvenService {
    private let base: MockAvenService
    private var failures: [AvenError]
    private let threadAfterFailure: SessionThread?
    private(set) var resolutions: [InputResolution] = []
    private var failed = false

    init(failures: [AvenError], threadAfterFailure: SessionThread? = nil) {
        base = makeMock(.happy)
        self.failures = failures
        self.threadAfterFailure = threadAfterFailure
    }

    func currentHost() async throws -> Host? { try await base.currentHost() }
    func runners() async throws -> [Runner] { try await base.runners() }
    func sessions() async throws -> SessionsSnapshot { try await base.sessions() }
    nonisolated func events() -> AsyncStream<AgentEvent> { AsyncStream { $0.finish() } }

    func thread(for sessionId: String) async throws -> SessionThread {
        if failed, let threadAfterFailure { return threadAfterFailure }
        return try await base.thread(for: sessionId)
    }

    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {
        resolutions.append(resolution)
        guard !failures.isEmpty else { return }
        failed = true
        throw failures.removeFirst()
    }
}

@MainActor
@Suite("Answer states")
struct ThreadAnswerStateTests {
    private let auth = MockFixtures.sessions(now: referenceDate).first { $0.id == MockFixtures.SessionID.authRefresh }!

    @Test func alreadyAnsweredShowsANoticeAndReloads() async {
        var answered = MockThreads.thread(for: auth, hostOnline: true, now: referenceDate)
        answered.pendingInput = nil
        let service = ScriptedAnswerService(failures: [.notWaitingForInput], threadAfterFailure: answered)
        let model = ThreadDetailViewModel(session: auth, service: service)
        await model.load()
        model.draft = "Near expiry"

        await model.send()

        #expect(model.answerNotice != nil)
        #expect(model.sendError == nil, "Not an error to retry")
        #expect(model.failedResolution == nil)
        #expect(model.pendingInput == nil)
        #expect(model.thread?.pendingInput == nil, "The thread was reloaded from the server")
        #expect(model.draft.isEmpty)
    }

    @Test func aNewQuestionClearsTheNotice() async {
        var answered = MockThreads.thread(for: auth, hostOnline: true, now: referenceDate)
        answered.pendingInput = nil
        let model = ThreadDetailViewModel(
            session: auth, service: ScriptedAnswerService(failures: [.notWaitingForInput], threadAfterFailure: answered))
        await model.load()
        await model.choose(.init(label: "Near expiry", value: "Near expiry"))
        #expect(model.answerNotice != nil)

        let next = PendingInput(kind: .question, questions: [InputQuestion(id: "next", text: "And the old tokens?")])
        model.apply(
            event(auth.id, sequence: 99, .threadSynced(ThreadSync(items: answered.items, context: nil, usage: nil, pendingInput: next))))
        #expect(model.answerNotice == nil)
        #expect(model.pendingInput?.questions.first?.id == "next")
    }

    @Test func aFailedChoiceCanBeSentAgainAfterReconnecting() async throws {
        let service = ScriptedAnswerService(failures: [.hostUnreachable])
        let model = ThreadDetailViewModel(session: auth, service: service)
        await model.load()

        await model.choose(.init(label: "Near expiry", value: "Near expiry"))
        #expect(model.sendError == AvenError.hostUnreachable.message)
        #expect(model.failedResolution != nil)
        #expect(model.sendingChoice == nil)

        await model.retryFailedAnswer()
        #expect(await service.resolutions.count == 1)

        await model.load()
        await model.retryFailedAnswer()
        #expect(model.sendError == nil)
        #expect(model.failedResolution == nil)
        let sent = await service.resolutions
        try #require(sent.count == 2)
        #expect(sent[0] == sent[1])
    }

    @Test func aRefusedAnswerIsNotOfferedAgain() async {
        let refused = AvenError(code: "conflict", message: "Only the thread's creator can answer.", recoverable: false)
        let model = ThreadDetailViewModel(session: auth, service: ScriptedAnswerService(failures: [refused]))
        await model.load()
        await model.choose(.init(label: "Near expiry", value: "Near expiry"))
        #expect(model.sendError == refused.message)
        #expect(model.failedResolution == nil)
    }

    @Test func onlyTheCreatorCanProvideASecret() async {
        let teammate = MockFixtures.sessions(now: referenceDate).first { $0.id == MockFixtures.SessionID.webhookKey }!
        #expect(!teammate.isCreatedByViewer)
        let model = ThreadDetailViewModel(session: teammate, service: makeMock(.happy))
        await model.load()
        #expect(model.pendingInput?.kind == .secret)

        #expect(await !model.submit([InputAnswer(questionId: "WEBHOOK_SIGNING_KEY", value: "whsec")]))
        #expect(model.sendError?.contains("creator") == true)
        #expect(model.failedResolution == nil, "A refusal is not offered again")
        #expect(await !model.skipSecrets())
    }
}
