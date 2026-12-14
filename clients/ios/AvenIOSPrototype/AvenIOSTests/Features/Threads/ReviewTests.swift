import Foundation
import Testing

@testable import AvenIOS

@Suite("Artifacts and pull request checks")
struct ReviewTests {
    @Test func toolEndKeepsTheArtifactsAndTheThreadShowsThemAfterTheCall() throws {
        var transcript = Transcript()
        let decode = { (json: String) in try JSONDecoder().decode(WireRunEvent.self, from: Data(json.utf8)) }
        transcript.apply(try decode(#"{"type":"run_start","prompt":"show me"}"#))
        transcript.apply(try decode(#"{"type":"tool_start","tool":{"id":"t1","name":"show","target":"","status":"running"}}"#))
        let ended = """
            {"type":"tool_end","id":"t1","status":"done","artifacts":[
              {"name":"a.png","mediaType":"image/png","caption":"After"},{"name":"run.mp4","mediaType":"video/mp4"}]}
            """
        transcript.apply(try decode(ended))

        guard case .tool(let tool) = transcript.messages.last?.parts.first else {
            Issue.record("Expected the tool part")
            return
        }
        #expect(tool.artifacts?.map(\.name) == ["a.png", "run.mp4"])

        let items = RemoteMapping.items(from: transcript, at: .now)
        guard case .artifacts(let artifacts) = items.last?.kind else {
            Issue.record("Expected the artifacts after the call, got \(items.map(\.kind))")
            return
        }
        #expect(artifacts.map(\.isVideo) == [false, true])
        #expect(artifacts[0].spokenName == "Image: After")
        #expect(artifacts[1].spokenName == "Video run.mp4")
    }

    @Test func checksMapFromTheWire() {
        let wire = WirePullRequestCheck(
            number: 31, url: "https://github.com/o/r/pull/31", title: "Rate limiter", state: "draft", checksState: "failing",
            failing: ["lint"])
        let checks = RemoteMapping.pullRequestChecks(wire)
        #expect(checks?.state == .draft)
        #expect(checks?.checksState == .failing)
        #expect(checks.map(PullRequestChecksViewModel.summary) == "1 check failing")

        var unknown = wire
        unknown.state = "reopened"
        #expect(RemoteMapping.pullRequestChecks(unknown) == nil)
    }

    @MainActor
    @Test func checksLoadForTheThreadsPullRequest() async {
        let session = MockFixtures.sessions(now: referenceDate).first { $0.id == MockFixtures.SessionID.rateLimiter }!
        let model = PullRequestChecksViewModel(pullRequest: session.pullRequest!, sessionId: session.id, service: makeMock(.happy))
        await model.load()
        guard case .loaded(let pulls) = model.state else {
            Issue.record("Expected checks, got \(model.state)")
            return
        }
        #expect(pulls.map(\.number) == [31])
        #expect(pulls.first?.failing == ["e2e (webkit)", "lint"])
    }
}

@MainActor
@Suite("Earlier messages")
struct EarlierMessagesTests {
    private let long = MockFixtures.sessions(now: referenceDate).first { $0.id == MockFixtures.SessionID.settingsMigration }!

    @Test func pagesLoadOldestFirstUntilNoneAreLeft() async {
        let model = ThreadDetailViewModel(session: long, service: makeMock(.happy))
        await model.load()
        let live = model.thread?.items.count ?? 0
        #expect(model.hiddenEarlier == 248)

        await model.loadEarlier()
        #expect(model.hiddenEarlier == 148)
        #expect(model.allItems.count == live + 100)
        #expect(model.allItems.first?.id == "e-148")

        await model.loadEarlier()
        await model.loadEarlier()
        #expect(model.hiddenEarlier == 0)
        #expect(model.allItems.first?.id == "e-0")
        #expect(model.allItems.count == live + 248)

        await model.loadEarlier()
        #expect(model.allItems.count == live + 248, "Nothing left to load")
    }

    @Test func aSnapshotWhoseWindowMovedDropsTheEarlierPages() async {
        let model = ThreadDetailViewModel(session: long, service: makeMock(.happy))
        await model.load()
        await model.loadEarlier()
        let items = model.thread?.items ?? []

        // Same window: the pages stay.
        model.apply(event(long.id, sequence: 900, .threadSynced(ThreadSync(items: items, context: nil, usage: nil, hiddenCount: 248))))
        #expect(model.earlierItems.count == 100)

        // New messages pushed the window on: everything is replaced.
        model.apply(event(long.id, sequence: 901, .threadSynced(ThreadSync(items: items, context: nil, usage: nil, hiddenCount: 250))))
        #expect(model.earlierItems.isEmpty)
        #expect(model.hiddenEarlier == 250)
    }

    @Test func aFailedPageSaysWhyAndCanBeTriedAgain() async {
        let service = FailingEarlierService()
        let model = ThreadDetailViewModel(session: long, service: service)
        await model.load()

        await model.loadEarlier()
        #expect(model.earlierError == AvenError.hostUnreachable.message)
        #expect(model.earlierItems.isEmpty)

        await model.loadEarlier()
        #expect(model.earlierError == nil)
        #expect(model.earlierItems.count == 100)
    }
}

/// The happy mock, except that the first page of earlier messages fails.
private actor FailingEarlierService: AvenService {
    private let base = makeMock(.happy)
    private var failed = false

    func currentHost() async throws -> Host? { try await base.currentHost() }
    func runners() async throws -> [Runner] { try await base.runners() }
    func sessions() async throws -> SessionsSnapshot { try await base.sessions() }
    nonisolated func events() -> AsyncStream<AgentEvent> { AsyncStream { $0.finish() } }
    func thread(for sessionId: String) async throws -> SessionThread { try await base.thread(for: sessionId) }
    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {}

    func earlierMessages(sessionId: String, before hidden: Int) async throws -> EarlierPage {
        if !failed {
            failed = true
            throw AvenError.hostUnreachable
        }
        return try await base.earlierMessages(sessionId: sessionId, before: hidden)
    }
}
