import Testing

@testable import AvenIOS

@MainActor
@Suite("Projects")
struct ProjectsViewModelTests {
    @Test func listsCatalogProjectsAndOrdersUnshelvedThreadsByRecency() async throws {
        let service = makeMock(.happy)
        let home = ThreadListViewModel(service: service)
        let model = ProjectsViewModel(home: home, service: service)
        #expect(model.state == .loading)

        await home.load()
        await model.load(model.loadKey)

        guard case .ready(let sections, offline: false) = model.state else {
            Issue.record("Expected the online project catalog")
            return
        }
        #expect(sections.map(\.id) == ["p-agents", "p-desktop", "p-landing", "p-sandbox"])
        #expect(sections.last?.threads.isEmpty == true)
        let threads = try #require(sections.first?.threads)
        #expect(threads.first?.id == MockFixtures.SessionID.rateLimiter)
        #expect(threads == threads.sorted(by: ThreadGrouping.isMoreRecent))
        #expect(sections.flatMap(\.threads).allSatisfy { !$0.isShelved })
    }

    @Test func workspaceChangeDropsTheOldCatalogAndIgnoresItsLoadKey() async throws {
        let service = makeMock(.happy)
        let home = ThreadListViewModel(service: service)
        let model = ProjectsViewModel(home: home, service: service)
        await home.load()
        let personal = model.loadKey
        await model.load(personal)

        try await service.setActiveOrganization(MockFixtures.studioWorkspace.id)
        await home.refresh()
        #expect(model.state == .loading)
        await model.load(personal)
        #expect(model.state == .loading)

        await model.load(model.loadKey)
        guard case .ready(let sections, offline: false) = model.state else {
            Issue.record("Expected the Studio project catalog")
            return
        }
        #expect(sections.map(\.id) == [MockFixtures.studioProject.id])
        #expect(sections.first?.threads.first?.id == "s-studio-release")
    }

    @Test(arguments: [MockScenario.offlineLaunch, .offlineLaunchNoCache])
    func offlineUsesOnlySavedThreadsThenReloadsCatalog(_ scenario: MockScenario) async {
        let service = makeMock(scenario)
        let home = ThreadListViewModel(service: service)
        let model = ProjectsViewModel(home: home, service: service)
        await home.load()
        await model.load(model.loadKey)

        guard case .ready(let cached, offline: true) = model.state else {
            Issue.record("Expected read-only Projects")
            return
        }
        #expect(cached.map(\.id) == (scenario == .offlineLaunch ? ["p-agents", "p-desktop"] : []))

        model.retry()
        await home.load()
        await model.load(model.loadKey)
        guard case .ready(let fresh, offline: false) = model.state else {
            Issue.record("Expected the online catalog after retry")
            return
        }
        #expect(fresh.contains { $0.id == "p-sandbox" })
    }
}
