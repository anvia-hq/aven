import Foundation
import Testing

@testable import AvenIOS

/// The happy mock, except that the first message cannot reach the server the first time.
private actor FirstSendFailsService: AvenService {
    private let base = makeMock(.happy)
    private(set) var created = 0
    private(set) var sentModels: [ThreadModelSelection?] = []

    func currentHost() async throws -> Host? { try await base.currentHost() }
    func runners() async throws -> [Runner] { try await base.runners() }
    func sessions() async throws -> SessionsSnapshot { try await base.sessions() }
    nonisolated func events() -> AsyncStream<AgentEvent> { AsyncStream { $0.finish() } }
    func thread(for sessionId: String) async throws -> SessionThread { try await base.thread(for: sessionId) }
    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {}
    func projects() async throws -> [ProjectRef] { try await base.projects() }

    func createThread(projectId: String, runnerId: String?, title: String) async throws -> SessionSummary {
        created += 1
        return try await base.createThread(projectId: projectId, runnerId: runnerId, title: title)
    }

    func sendRunMessage(_ text: String, steerId: String, sessionId: String, model: ThreadModelSelection?) async throws -> Bool {
        sentModels.append(model)
        if sentModels.count == 1 { throw AvenError.hostUnreachable }
        return try await base.sendRunMessage(text, steerId: steerId, sessionId: sessionId, model: model)
    }
}

@MainActor
@Suite("New thread")
struct NewThreadViewModelTests {
    @Test func titlesComeFromThePromptAsOnTheWeb() {
        #expect(NewThreadViewModel.title(for: "  Fix the login  ") == "Fix the login")
        let long = String(repeating: "a", count: 60)
        #expect(NewThreadViewModel.title(for: long) == String(repeating: "a", count: 47) + "...")
        #expect(NewThreadViewModel.title(for: "   ") == "New thread")
    }

    @Test func loadsProjectsAndOnlineRunners() async {
        let model = NewThreadViewModel(service: makeMock(.happy))
        await model.load()
        #expect(model.phase == .ready)
        #expect(model.projects.map(\.name) == ["aven-desktop", "aven-agents", "aven-landing-page", "aven-sandbox"])
        #expect(model.runners.allSatisfy { $0.isOnline })
        #expect(!model.canStart, "Needs a project and a prompt")

        model.search = "landing"
        #expect(model.visibleProjects.map(\.id) == ["p-landing"])
    }

    @Test func startCreatesTheThreadAndStartsTheAgent() async {
        let service = makeMock(.happy)
        let model = NewThreadViewModel(service: service)
        await model.load()
        model.prompt = "Cache fetch results for an hour"
        #expect(!model.canStart)
        model.selectedProjectId = "p-agents"
        model.prompt = "  \n  "
        #expect(!model.canStart)
        model.prompt = "Cache fetch results for an hour"
        #expect(model.canStart)

        let thread = await model.start()
        // The run starts just after the request is answered, as on the server.
        try? await Task.sleep(for: .milliseconds(100))

        #expect(thread?.title == "Cache fetch results for an hour")
        #expect(thread?.projectName == "aven-agents")
        let list = try? await service.sessions().sessions
        #expect(list?.first { $0.id == thread?.id }?.status == .running)
    }

    @Test func aFailedFirstMessageKeepsTheDraftAndTheThread() async {
        let service = FirstSendFailsService()
        let model = NewThreadViewModel(service: service)
        await model.load()
        model.selectedProjectId = "p-agents"
        model.prompt = "Add a cache"
        let provider = MockModelCatalog.providers[0]
        let selection = ThreadModelSelection(
            providerID: provider.id, providerName: provider.name, model: provider.models[1], effort: "medium")
        model.selectedModel = selection

        #expect(await model.start() == nil)
        #expect(model.prompt == "Add a cache")
        #expect(model.selectedModel == selection)
        #expect(model.error?.contains("was created") == true)
        #expect(model.created != nil)
        #expect(!model.canChangeTarget)

        // Start again sends to the same thread; it does not make another.
        #expect(await model.start() != nil)
        #expect(await service.created == 1)
        #expect(await service.sentModels == [selection, selection])
    }

    @Test func offlineCannotLoadProjects() async {
        let model = NewThreadViewModel(service: makeMock(.offline))
        await model.load()
        #expect(model.phase == .failed(AvenError.hostUnreachable.message))
    }
}

@Suite("Next-run model effort")
struct ThreadModelSelectionTests {
    @Test func selectingAModelKeepsCompatibleEffortAndResetsUnsupportedEffort() {
        let provider = MockModelCatalog.providers[0]
        let sonnet = provider.models[0]
        let haiku = provider.models[1]
        let draft = ThreadModelSelection(providerID: provider.id, providerName: provider.name, model: sonnet, effort: "high")

        #expect(draft.resolvedEffort == "high")
        let corrected = draft.choosing(haiku, from: provider)
        #expect(corrected.effort == nil)
        #expect(corrected.resolvedEffort == "low")

        var compatible = draft
        compatible.effort = "medium"
        #expect(compatible.choosing(haiku, from: provider).resolvedEffort == "medium")

        let otherProvider = MockModelCatalog.providers[1]
        let withoutEffort = draft.choosing(otherProvider.models[0], from: otherProvider)
        #expect(withoutEffort.effort == nil)
        #expect(withoutEffort.resolvedEffort == nil)
    }
}

@Suite("Thread overview")
struct ThreadOverviewTests {
    @Test func modelReadsWithItsEffort() {
        #expect(ThreadOverview.modelText(model: "sonnet-5.5", effort: "medium") == "sonnet-5.5 · Medium effort")
        #expect(ThreadOverview.modelText(model: "sonnet-5.5", effort: nil) == "sonnet-5.5")
        #expect(ThreadOverview.modelText(model: nil, effort: "high") == nil)
    }

    @Test func emptySectionsAreLeftOut() {
        #expect(!ThreadOverview.showsContext(ContextUsage(usedTokens: 0, windowTokens: 0)))
        #expect(ThreadOverview.showsContext(ContextUsage(usedTokens: 0, windowTokens: 200_000)))
        #expect(!ThreadOverview.showsUsage(TokenUsage(input: 0, output: 0, cacheRead: 0, cacheWrite: 0, uncached: 0)))
        #expect(ThreadOverview.showsUsage(TokenUsage(input: 1, output: 0, cacheRead: 0, cacheWrite: 0, uncached: 0)))
    }
}

extension NewThreadViewModelTests {
    @Test func retriesTheSameTargetWithTheSkillAndPhoto() async throws {
        let service = MockAvenService(
            scenario: .happy, latency: .zero, eventInterval: .milliseconds(20), modelFixtures: .init(failsNextFirstMessage: true))
        let model = NewThreadViewModel(service: service)
        await model.load()
        model.selectedProjectId = "p-agents"
        model.prompt = "/summarize the cache changes"
        model.selectedModel = .init(
            providerID: "anthropic", providerName: "Anthropic", model: MockModelCatalog.defaultModel, effort: "high")
        let photo = ThreadPhoto(name: "sample.png", mediaType: "image/png", data: Data([1, 2, 3]))
        await model.importPhotos(count: 1) { _ in photo }

        #expect(!model.workspaceReady)
        #expect(await model.start() == nil)
        let target = try #require(model.created)
        #expect(model.workspaceReady)
        #expect(!model.canChangeTarget)
        #expect(model.prompt == "/summarize the cache changes")
        #expect(model.photoDraft.photos == [photo])
        #expect(model.selectedModel?.resolvedEffort == "high")

        let started = await model.start()
        #expect(started?.id == target.id)
        #expect(model.photoDraft.photos.isEmpty)
        let matches = try await service.sessions().sessions.filter { $0.title == target.title }
        #expect(matches.map(\.id) == [target.id])
    }

    @Test func discardReleasesDraftWithoutRemovingTheCreatedThread() async throws {
        let service = MockAvenService(scenario: .happy, latency: .zero, modelFixtures: .init(failsNextFirstMessage: true))
        let model = NewThreadViewModel(service: service)
        await model.load()
        model.selectedProjectId = "p-agents"
        model.prompt = "/summarize"
        await model.importPhotos(count: 1) { _ in ThreadPhoto(name: "sample.png", mediaType: "image/png", data: Data([1])) }
        #expect(await model.start() == nil)
        let target = try #require(model.created)
        model.discardDraft()

        #expect(!model.hasDraft)
        #expect(model.photoDraft.photos.isEmpty)
        #expect(!model.workspaceReady)
        #expect(model.canChangeTarget)
        #expect(try await service.sessions().sessions.contains { $0.id == target.id })
    }
}
