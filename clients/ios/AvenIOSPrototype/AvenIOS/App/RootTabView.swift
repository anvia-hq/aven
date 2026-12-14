import SwiftUI

/// The app's tabs (PRD v0.2 §6): Threads, Activity, Settings. The thread list is loaded and kept
/// live here, so every tab sees the same data while the app is in the foreground.
struct RootTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var threadsModel: ThreadListViewModel
    @State private var activityModel: ActivityViewModel
    @State private var settingsModel: SettingsViewModel
    private let service: any AvenService
    private let signInService: any SignInService

    init(container: DependencyContainer) {
        service = container.avenService
        signInService = container.signInService
        let home = ThreadListViewModel(service: container.avenService, unreadStore: container.unreadStore)
        _threadsModel = State(initialValue: home)
        _activityModel = State(
            initialValue: ActivityViewModel(home: home, service: container.avenService, botChatService: container.botChatService))
        _settingsModel = State(
            initialValue: SettingsViewModel(
                service: container.avenService, remote: container.remoteService, notifications: container.notificationSettings))
    }

    private var activityTrigger: ActivityTrigger {
        ActivityTrigger(phase: scenePhase, attempt: threadsModel.connectionAttempt, isOnline: threadsModel.canCreateSession)
    }

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            NavigationStack(path: $router.threadsPath) {
                ThreadListView(model: threadsModel, workspaceName: settingsModel.workspaceNameInHeader)
                    .navigationDestination(for: ThreadRoute.self) { route in
                        switch route {
                        case .projects:
                            ProjectsView(home: threadsModel, service: service)
                        case .detail(let session):
                            ThreadDetailView(model: ThreadDetailViewModel(session: session, service: service, home: threadsModel))
                        }
                    }
            }
            .tabItem { Label("Threads", systemImage: "bubble.left.and.text.bubble.right") }
            .tag(AppTab.threads)

            NavigationStack {
                ActivityView(model: activityModel)
            }
            .tabItem { Label("Activity", systemImage: "bell.badge") }
            .badge(activityModel.badgeCount)
            .tag(AppTab.activity)

            NavigationStack {
                SettingsView(home: threadsModel, model: settingsModel) {
                    router.threadsPath = []
                    activityModel.reset()
                    threadsModel.reloadContext()
                    router.selectedTab = .threads
                }
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(AppTab.settings)
        }
        .onChange(of: router.openThreadID, initial: true) { _, id in
            threadsModel.setOpenThread(id)
        }
        // Load while the app is active; going to the background cancels the live updates, and
        // coming back re-syncs the snapshot. A retry or sign-in/out restarts both.
        .task(id: LoadTrigger(phase: scenePhase, attempt: threadsModel.connectionAttempt)) {
            guard scenePhase == .active else { return }
            await threadsModel.load()
            await threadsModel.observeEvents()
        }
        .task(id: activityTrigger) {
            if threadsModel.state == .signedOut || threadsModel.isSessionExpired { activityModel.reset() }
            guard scenePhase == .active, threadsModel.canCreateSession else { return }
            await activityModel.observeMentions()
        }
        .task(id: activityTrigger) {
            if threadsModel.state == .signedOut { settingsModel.resetWorkspaces() }
            guard scenePhase == .active, threadsModel.canCreateSession else { return }
            await settingsModel.loadWorkspaces()
        }
        .sheet(item: $router.presentedSheet) { sheet in
            switch sheet {
            case .newThread:
                NewThreadSheet(model: NewThreadViewModel(service: service, home: threadsModel)) { thread in
                    router.presentedSheet = nil
                    threadsModel.add(thread)
                    // The list's copy follows the server's events; it may already say the run started.
                    router.openThread(threadsModel.sessions.first { $0.id == thread.id } ?? thread)
                }
            case .signIn:
                SignInView(service: signInService) {
                    router.threadsPath = []
                    activityModel.reset()
                    settingsModel.resetWorkspaces()
                    threadsModel.reloadContext()
                }
            }
        }
    }
}

private struct LoadTrigger: Equatable {
    let phase: ScenePhase
    let attempt: Int
}

private struct ActivityTrigger: Equatable {
    let phase: ScenePhase
    let attempt: Int
    let isOnline: Bool
}

#if DEBUG
#Preview("App, mock data") {
    RootTabView(container: DependencyContainer(avenService: PreviewData.service(.happy)))
        .previewChrome()
}

#Preview("App, live updates") {
    RootTabView(container: DependencyContainer(avenService: PreviewData.service(.liveUpdates)))
        .previewChrome()
}

#Preview("App, not signed in") {
    RootTabView(container: DependencyContainer(avenService: PreviewData.service(.signedOut)))
        .previewChrome()
}
#endif
