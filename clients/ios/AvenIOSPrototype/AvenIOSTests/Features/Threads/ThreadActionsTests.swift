import Foundation
import Testing

@testable import AvenIOS

/// The happy mock, except that the server refuses pins.
private actor RefusingPinService: AvenService {
    private let base = makeMock(.happy)

    func currentHost() async throws -> Host? { try await base.currentHost() }
    func runners() async throws -> [Runner] { try await base.runners() }
    func sessions() async throws -> SessionsSnapshot { try await base.sessions() }
    nonisolated func events() -> AsyncStream<AgentEvent> { AsyncStream { $0.finish() } }
    func thread(for sessionId: String) async throws -> SessionThread { try await base.thread(for: sessionId) }
    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {}
    func setPinned(_ pinned: Bool, sessionId: String) async throws -> Date? { throw AvenError.hostUnreachable }
}

@MainActor
@Suite("Thread actions")
struct ThreadActionsTests {
    private func session(_ id: String, in model: ThreadListViewModel) -> SessionSummary {
        model.sessions.first { $0.id == id }!
    }

    @Test func pinningMovesAQuietThreadToPinned() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()
        let thread = session(MockFixtures.SessionID.landingCopy, in: model)
        #expect(model.board.pinned.isEmpty)

        await model.togglePin(thread)

        #expect(model.board.pinned.map(\.id) == [MockFixtures.SessionID.landingCopy])
        #expect(!model.board.earlier.contains { $0.id == MockFixtures.SessionID.landingCopy })

        await model.togglePin(session(MockFixtures.SessionID.landingCopy, in: model))
        #expect(model.board.pinned.isEmpty)
    }

    @Test func aRefusedPinGoesBack() async {
        let model = ThreadListViewModel(service: RefusingPinService())
        await model.load()

        await model.togglePin(session(MockFixtures.SessionID.landingCopy, in: model))

        #expect(!session(MockFixtures.SessionID.landingCopy, in: model).isPinned)
        #expect(model.actionError?.hasPrefix("Couldn't pin the thread.") == true)
    }

    @Test func renameAndArchiveShowOnceTheServerTookThem() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()
        let id = MockFixtures.SessionID.landingCopy

        await model.apply(.rename("  Landing copy, round two  "), to: session(id, in: model))
        #expect(session(id, in: model).title == "Landing copy, round two")

        await model.apply(.rename("   "), to: session(id, in: model))
        #expect(session(id, in: model).title == "Landing copy, round two", "An empty name is ignored")

        await model.apply(.state(.archived), to: session(id, in: model))
        #expect(session(id, in: model).state == .archived)
        #expect(!model.board.earlier.contains { $0.id == id }, "Archived threads leave the default list")

        await model.apply(.state(.open), to: session(id, in: model))
        #expect(session(id, in: model).state == .open)
    }

    @Test func onlyTheCreatorAndOnlyOnlineCanChangeAThread() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()
        #expect(model.canChange(session(MockFixtures.SessionID.landingCopy, in: model)))
        #expect(!model.canChange(session(MockFixtures.SessionID.webhookKey, in: model)))

        let offline = ThreadListViewModel(service: makeMock(.offline))
        await offline.load()
        if let any = offline.sessions.first {
            #expect(!offline.canChange(any))
        }
    }
}
