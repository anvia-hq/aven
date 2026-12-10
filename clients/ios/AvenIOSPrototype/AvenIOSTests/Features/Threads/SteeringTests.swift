import Foundation
import Testing

@testable import AvenIOS

/// Steering a live run (Aven decision 0098): the wire events, the transcript's waiting list,
/// and the thread screen's bubbles.
@Suite("Steering on the wire")
struct SteeringWireTests {
    private func decode(_ json: String) throws -> WireRunEvent {
        try JSONDecoder().decode(WireRunEvent.self, from: Data(json.utf8))
    }

    @Test func queuedThenTakenBecomesThePersonsMessage() throws {
        var transcript = Transcript()
        transcript.apply(try decode(#"{"type":"snapshot","messages":[],"running":true,"steers":[{"id":"s-old","prompt":"earlier"}]}"#))
        #expect(transcript.steers.map(\.id) == ["s-old"])

        let queued = try decode(#"{"type":"steer_queued","id":"s1","prompt":"also test 429"}"#)
        transcript.apply(queued)
        #expect(transcript.steers.map(\.id) == ["s-old", "s1"])
        #expect(RemoteMapping.steerEvent(queued) == .steerQueued(QueuedSteer(id: "s1", text: "also test 429")))

        let taken = try decode(#"{"type":"steer","id":"s1","prompt":"also test 429"}"#)
        transcript.apply(taken)
        #expect(transcript.steers.map(\.id) == ["s-old"])
        #expect(transcript.messages.first?.role == .user)
        #expect(RemoteMapping.steerEvent(taken) == .steerResolved(id: "s1", .applied))

        let refused = try decode(#"{"type":"steer_rejected","id":"s-old","reason":"Not delivered"}"#)
        transcript.apply(refused)
        #expect(transcript.steers.isEmpty)
        #expect(RemoteMapping.steerEvent(refused) == .steerResolved(id: "s-old", .rejected("Not delivered")))
    }

    @Test func otherEventsAreNotSteering() throws {
        #expect(RemoteMapping.steerEvent(try decode(#"{"type":"run_start","prompt":"go"}"#)) == nil)
    }
}

@MainActor
@Suite("Steering on the thread screen")
struct SteeringTests {
    private let running = MockFixtures.sessions(now: referenceDate).first { $0.id == MockFixtures.SessionID.rateLimiter }!

    private func observed(_ service: MockAvenService) async -> (ThreadDetailViewModel, Task<Void, Never>) {
        let model = ThreadDetailViewModel(session: running, service: service)
        await model.load()
        let observer = Task { await model.observeEvents() }
        try? await Task.sleep(for: .milliseconds(50))
        return (model, observer)
    }

    @Test func aMessageIsQueuedThenTakenIntoTheTranscript() async throws {
        let (model, observer) = await observed(makeMock(.happy, keepsStreamOpen: true))
        defer { observer.cancel() }
        #expect(model.isSteering)

        model.draft = "  Also add a test for the 429 path  "
        #expect(model.canSend)
        await model.send()
        #expect(model.draft.isEmpty)

        // The mock's agent takes it at its next step.
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.steerBubbles.isEmpty)
        #expect(model.thread?.items.contains { $0.kind == .userMessage("Also add a test for the 429 path") } == true)
    }

    @Test func aRefusedMessageSaysWhyAndCanBeSentAgainOrDiscarded() async throws {
        let (model, observer) = await observed(makeMock(.happy, keepsStreamOpen: true))
        defer { observer.cancel() }

        model.draft = "Please refuse this"
        await model.send()
        try await Task.sleep(for: .milliseconds(150))

        guard case .failed(let reason) = model.steerBubbles.first?.state else {
            Issue.record("Expected a refused message, got \(model.steerBubbles)")
            return
        }
        #expect(reason.contains("can't take a message"))

        model.discardSteer(model.steerBubbles[0].id)
        #expect(model.steerBubbles.isEmpty)
    }

    @Test func aFailedRequestKeepsTheMessageWithTheReason() async {
        let model = ThreadDetailViewModel(session: running, service: UnreachableSendService())
        await model.load()
        model.draft = "Use the existing bucket"
        await model.send()

        #expect(model.steerBubbles.map(\.state) == [.failed(AvenError.hostUnreachable.message)])
        #expect(model.steerBubbles.first?.text == "Use the existing bucket")
    }

    @Test func stopEndsTheRunOnceTheServerSaysSo() async throws {
        let (model, observer) = await observed(makeMock(.happy, keepsStreamOpen: true))
        defer { observer.cancel() }

        await model.stop()
        try await Task.sleep(for: .milliseconds(100))

        #expect(model.session.status == .idle)
        #expect(!model.isStopping)
        #expect(!model.isSteering)
        #expect(model.thread?.items.last?.kind == .meta("You stopped the run"))
    }

    @Test func messagesFromAnotherScreenShowAsQueued() async {
        let model = ThreadDetailViewModel(session: running, service: makeMock(.happy))
        await model.load()
        let items = model.thread?.items ?? []
        model.apply(
            event(
                running.id, sequence: 900,
                .threadSynced(
                    ThreadSync(items: items, context: nil, usage: nil, queuedSteers: [QueuedSteer(id: "web-1", text: "From the web")]))))

        #expect(model.steerBubbles == [SteerBubble(id: "web-1", text: "From the web", state: .queued)])
    }
}

/// The happy mock, except that sending a message cannot reach the server.
private actor UnreachableSendService: AvenService {
    private let base = makeMock(.happy)

    func currentHost() async throws -> Host? { try await base.currentHost() }
    func runners() async throws -> [Runner] { try await base.runners() }
    func sessions() async throws -> SessionsSnapshot { try await base.sessions() }
    nonisolated func events() -> AsyncStream<AgentEvent> { AsyncStream { $0.finish() } }
    func thread(for sessionId: String) async throws -> SessionThread { try await base.thread(for: sessionId) }
    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {}
    func send(_ text: String, steerId: String, sessionId: String) async throws -> Bool { throw AvenError.hostUnreachable }
}
