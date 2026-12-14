import Foundation
import Testing

@testable import AvenIOS

@MainActor
@Suite("ThreadListViewModel")
struct ThreadListViewModelTests {
    @Test func startsLoadingThenLoadsHappyData() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        #expect(model.state == .loading)

        await model.load()

        #expect(model.state == .loaded)
        #expect(model.host?.connectionState == .online)
        #expect(model.sections.first?.group == .needsInput)
        #expect(model.canCreateSession)
        #expect(!model.isOffline)
    }

    @Test func emptyScenarioShowsEmptyState() async {
        let model = ThreadListViewModel(service: makeMock(.empty))
        await model.load()
        #expect(model.state == .empty)
        #expect(model.canCreateSession)
    }

    @Test func signedOutScenarioShowsSignedOut() async {
        let model = ThreadListViewModel(service: makeMock(.signedOut))
        await model.load()
        #expect(model.state == .signedOut)
        #expect(!model.canCreateSession)
    }

    @Test func errorThenRetryRecovers() async {
        let model = ThreadListViewModel(service: makeMock(.error))
        await model.load()
        #expect(model.state == .error(.hostUnreachable))

        await model.load()
        #expect(model.state == .loaded)
    }

    @Test func retryBumpsConnectionAttempt() {
        let model = ThreadListViewModel(service: makeMock(.error))
        model.retry()
        #expect(model.connectionAttempt == 1)
    }

    @Test func offlineShowsCachedDataButBlocksMutations() async throws {
        let model = ThreadListViewModel(service: makeMock(.offline))
        await model.load()
        #expect(model.state == .loaded)
        #expect(model.isOffline)
        #expect(model.isShowingCachedData)
        #expect(!model.canCreateSession)
        let waiting = try #require(model.sessions.first { $0.id == MockFixtures.SessionID.authRefresh })
        #expect(!model.canChange(waiting))
    }

    @Test(arguments: [MockScenario.offlineLaunch, .offlineLaunchNoCache])
    func offlineLaunchRecoversWithFreshThreads(_ scenario: MockScenario) async throws {
        let model = ThreadListViewModel(service: makeMock(scenario))
        await model.load()

        #expect(!model.canCreateSession)
        #expect(!model.sessions.contains { $0.id == MockFixtures.SessionID.stagingDeploy })
        if scenario == .offlineLaunch {
            #expect(model.isShowingCachedData)
            #expect(model.lastThreadsUpdate != nil)
            let savedThread = try #require(model.sessions.first)
            #expect(!model.canChange(savedThread))
        } else {
            #expect(model.state == .error(.hostUnreachable))
            #expect(model.sessions.isEmpty)
            #expect(model.lastThreadsUpdate == nil)
        }

        await model.load()

        #expect(model.canCreateSession)
        #expect(!model.isShowingCachedData)
        let freshThread = try #require(model.sessions.first { $0.id == MockFixtures.SessionID.stagingDeploy })
        #expect(model.canChange(freshThread))
    }

    @Test func searchAndFilterNarrowSections() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()

        model.searchText = "landing"
        #expect(model.sections.flatMap(\.sessions).allSatisfy { $0.projectName.contains("landing") })
        #expect(model.isFiltering)

        model.selectedGroup = .idle
        #expect(model.sections.map(\.group) == [.idle])

        model.clearFilters()
        #expect(!model.isFiltering)
        #expect(model.sections.count == ThreadGroup.statusGroups.count)
    }

    @Test func chipCountsFollowSearchButNotStatusFilter() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()
        model.selectedGroup = .failed
        #expect(model.groupCounts[.idle] == 5)
    }

    @Test func projectsAreDistinctAndSorted() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()
        #expect(model.projects.map(\.name) == ["aven-agents", "aven-desktop", "aven-landing-page"])
    }

    @Test func liveEventsMoveSessionThroughStates() async throws {
        let model = ThreadListViewModel(service: makeMock(.liveUpdates))
        await model.load()
        await model.observeEvents()

        let rate = try #require(model.sessions.first { $0.id == MockFixtures.SessionID.rateLimiter })
        #expect(rate.status == .idle)
        #expect(rate.pendingInputCount == 0)
        #expect(rate.lastSequence == 22)
        #expect(rate.recentSteps.allSatisfy { !$0.isLive })
        #expect(model.showsNew(rate))
    }

    @Test func unreadSurvivesReloadAndOpeningPersistsClear() async throws {
        let suite = "test.unread.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UnreadThreadStore(defaults: defaults)
        let mock = makeMock(.liveUpdates)
        let id = MockFixtures.SessionID.rateLimiter
        let original = ThreadListViewModel(service: mock, unreadStore: store)
        await original.load()
        await original.observeEvents()

        let scope = try #require(original.snapshotScope)
        let legacyKey = "aven.threads.unread.\(scope.server)\n\(scope.viewerID)\n\(scope.organizationID ?? "")"
        #expect(defaults.stringArray(forKey: legacyKey)?.contains(id) == true)

        let reloaded = ThreadListViewModel(service: mock, unreadStore: store)
        await reloaded.load()
        let completed = try #require(reloaded.sessions.first { $0.id == id })
        #expect(reloaded.showsNew(completed))

        reloaded.setOpenThread(id)
        #expect(!reloaded.showsNew(completed))

        let afterReading = ThreadListViewModel(service: mock, unreadStore: store)
        await afterReading.load()
        #expect(!afterReading.showsNew(completed))
    }

    @Test func completionSeenInDetailStaysReadWhenTheListCatchesUpAfterLeaving() async throws {
        let mock = makeMock(.happy)
        let home = ThreadListViewModel(service: mock)
        await home.load()
        let id = MockFixtures.SessionID.rateLimiter
        let running = try #require(home.sessions.first { $0.id == id })
        let detail = ThreadDetailViewModel(session: running, service: mock, home: home)
        home.setOpenThread(id)
        let completed = event(id, sequence: running.lastSequence + 1, .runCompleted(summary: "Done"))
        detail.apply(completed)
        home.setOpenThread(nil)
        home.apply(completed)

        let stopped = try #require(home.sessions.first { $0.id == id })
        #expect(stopped.status == .idle)
        #expect(!home.showsNew(stopped))
    }

    @Test func eventsAreNotObservedWhenNotLoaded() async {
        let model = ThreadListViewModel(service: makeMock(.signedOut))
        await model.load()
        await model.observeEvents() // returns immediately
        #expect(model.sessions.isEmpty)
    }
}

@MainActor
@Suite("ThreadListViewModel board")
struct ThreadListBoardTests {
    @Test func boardSplitsHappyDataIntoThreeAreas() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()
        let board = model.board
        #expect(
            board.needsInput.map(\.id) == [
                MockFixtures.SessionID.authRefresh, MockFixtures.SessionID.stagingDeploy, MockFixtures.SessionID.cacheLayer,
                MockFixtures.SessionID.webhookKey,
            ])
        #expect(board.runningCount == 2)
        #expect(board.notStartedCount == 1)
        #expect(board.earlier.count == 6) // includes the fork of "Add web search and fetch tools"; snoozed and archived are hidden
        #expect(model.runningCount == 2)
    }

    @Test func statusFilterNarrowsTheBoard() async {
        let model = ThreadListViewModel(service: makeMock(.happy))
        await model.load()
        model.selectedGroup = .failed
        #expect(model.board.needsInput.isEmpty)
        #expect(model.board.active.isEmpty)
        #expect(model.board.earlier.map(\.id) == [MockFixtures.SessionID.webFetch])
    }
}

@MainActor
@Suite("ThreadListViewModel session and server states")
struct ThreadListSessionStateTests {
    @Test func expiredSessionKeepsTheThreadsReadOnly() async {
        let model = ThreadListViewModel(service: makeMock(.sessionExpired))
        await model.load()
        #expect(model.state == .loaded)
        #expect(model.canCreateSession)

        await model.refresh()
        #expect(model.isSessionExpired)
        #expect(model.state == .loaded)
        #expect(!model.sessions.isEmpty)
        #expect(!model.canCreateSession)
        #expect(model.newThreadHint == ThreadReadOnlyReason.sessionExpired.message)
        #expect(model.host?.connectionState == .authExpired)
    }

    @Test func sessionThatEndsBeforeAnythingLoadedShowsItsOwnState() async {
        let mock = makeMock(.sessionExpired)
        _ = try? await mock.sessions()
        let model = ThreadListViewModel(service: mock)
        await model.load()
        #expect(model.state == .sessionExpired)
        #expect(model.isSessionExpired)
    }

    @Test func signingInAgainClearsTheExpiredSession() async {
        let mock = makeMock(.sessionExpired)
        let model = ThreadListViewModel(service: mock)
        await model.load()
        await model.refresh()
        #expect(model.isSessionExpired)

        await mock.markSignedIn()
        await model.load()
        #expect(!model.isSessionExpired)
        #expect(model.canCreateSession)
    }

    @Test func unsupportedServerIsAnErrorWithoutRetry() async {
        let model = ThreadListViewModel(service: makeMock(.incompatible))
        await model.load()
        #expect(model.state == .error(.incompatibleServer))
        #expect(!AvenError.incompatibleServer.recoverable)
    }
}
