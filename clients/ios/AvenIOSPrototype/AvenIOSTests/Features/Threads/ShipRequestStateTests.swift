import Foundation
import Testing

@testable import AvenIOS

@MainActor
@Suite("Ship transcript")
struct ShipRequestStateTests {
    @Test func runCompletionPreservesTheRequestUntilAnAuthoritativeResultArrives() async throws {
        let id = MockFixtures.SessionID.landingCopy
        let service = makeMock(.happy)
        let session = try await service.reachableSession(id)
        let viewModel = ThreadDetailViewModel(session: session, service: service)
        await viewModel.load()

        var item = ThreadItem(id: "ship-test", kind: .shipRequest(.accepted), timestamp: .now)
        viewModel.apply(event(.threadItemAppended(item), for: id, sequence: session.lastSequence + 1))
        #expect(viewModel.allItems.last?.kind == .shipRequest(.accepted))

        item.kind = .shipRequest(.running)
        viewModel.apply(event(.threadSynced(.init(items: [item], context: nil, usage: nil)), for: id, sequence: session.lastSequence + 2))
        viewModel.apply(event(.runCompleted(summary: "Ship run finished"), for: id, sequence: session.lastSequence + 3))
        #expect(viewModel.session.status == .idle)
        #expect(viewModel.session.pullRequest?.number == 24)
        #expect(viewModel.allItems.last?.kind == .shipRequest(.awaitingResult))
        viewModel.apply(event(.connectionChanged(.reconnecting), for: id, sequence: session.lastSequence + 5))
        #expect(viewModel.isReconnecting)
        #expect(viewModel.allItems.last?.kind == .shipRequest(.awaitingResult))

        let pull = PullRequestRef(number: 42, url: try #require(URL(string: "https://github.com/example/repo/pull/42")), state: .draft)
        item.kind = .shipRequest(.confirmed(pull))
        viewModel.apply(event(.threadSynced(.init(items: [item], context: nil, usage: nil)), for: id, sequence: session.lastSequence + 6))
        #expect(!viewModel.isReconnecting)
        #expect(viewModel.allItems.filter { $0.id == item.id }.map(\.kind) == [.shipRequest(.confirmed(pull))])
    }

    @Test func shipPromptMarkerMatchesTheWholeInternalMessageOnly() {
        #expect(ShipRequestState.hidesPrompt("<ship_request>\nInternal Ship instructions\n</ship_request>"))
        #expect(!ShipRequestState.hidesPrompt("Explain the <ship_request> marker."))
        #expect(!ShipRequestState.hidesPrompt("<ship_request>\nUnfinished example."))
    }

    private func event(_ kind: AgentEvent.Kind, for sessionId: String, sequence: Int) -> AgentEvent {
        .init(eventId: "event-\(sequence)", sequence: sequence, sessionId: sessionId, timestamp: .now, kind: kind)
    }
}
