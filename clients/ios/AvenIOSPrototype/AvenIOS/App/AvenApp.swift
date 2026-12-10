import SwiftUI
import UIKit

@main
struct AvenApp: App {
    private let container: DependencyContainer
    @State private var profiles: ServerProfilesViewModel?
    @State private var notificationRoute = NotificationRouteModel()
    #if DEBUG
    @State private var deliveredMockNotification = false
    #endif

    init() {
        let container = DependencyContainer.makeDefault()
        self.container = container
        _profiles = State(initialValue: container.makeServerProfiles())
        AvenFontRegistry.registerBundledFonts()
        Self.configureNavigationBar()
    }

    var body: some Scene {
        WindowGroup {
            launchContent
                #if DEBUG
            .task {
                if isColdMockNotification { await deliverMockNotification() }
            }
            .overlay(alignment: .bottomTrailing) {
                if mockNotification != nil && !isColdMockNotification && !deliveredMockNotification {
                    Button("Open mock notification") { Task { await deliverMockNotification() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.trailing, AvenSpacing.md)
                    .padding(.bottom, 84)
                    .accessibilityIdentifier("mockNotification.tap")
                }
            }
                #endif
        }
    }

    @ViewBuilder
    private var launchContent: some View {
        #if DEBUG
        if let mode = UserDefaults.standard.string(forKey: "palettePreview"), mode == "light" || mode == "dark" {
            PalettePreview(scheme: mode == "light" ? .light : .dark)
        } else {
            appContent
        }
        #else
        appContent
        #endif
    }

    @ViewBuilder
    private var appContent: some View {
        Group {
            switch notificationRoute.state {
            case .idle(let tab):
                serverContent(tab: tab)
            case .resolving:
                NotificationRouteStateView(failure: nil, onRecover: notificationRoute.recover)
            case .failed(let failure):
                NotificationRouteStateView(failure: failure, onRecover: notificationRoute.recover)
            case .destination(let destination):
                let isCurrent = profiles?.activeID == destination.profileID && profiles?.contextRevision == destination.contextRevision
                serverContent(thread: isCurrent ? destination.thread : nil)
            }
        }
        .tint(Color.aven.foreground)
    }

    private func serverContent(tab: AppTab = .threads, thread: SessionSummary? = nil) -> some View {
        Group {
            if let profiles, profiles.active == nil {
                ServerPicker(model: profiles, allowsDismissal: false)
            } else {
                ServerContextView(
                    container: profiles?.active?.container ?? container, profiles: profiles, tab: tab, notificationThread: thread)
            }
        }
        .id(profiles?.contextRevision)
    }

    #if DEBUG
    private var mockNotification: MockNotificationRoute? {
        guard profiles != nil else { return nil }
        return UserDefaults.standard.string(forKey: "mockNotificationRoute").flatMap(MockNotificationRoute.init(rawValue:))
    }

    private var isColdMockNotification: Bool {
        UserDefaults.standard.bool(forKey: "mockNotificationColdStart")
    }

    private func deliverMockNotification() async {
        guard !deliveredMockNotification, let fixture = mockNotification, let profiles else { return }
        deliveredMockNotification = true
        let route = fixture.route
        await notificationRoute.receive(route) { await fixture.resolve($0, profiles: profiles) }
        if fixture == .duplicate {
            await notificationRoute.receive(route) { await fixture.resolve($0, profiles: profiles) }
        }
    }
    #endif

    /// Native navigation bar on the Aven background. Titles keep the system font, so they
    /// scale with Dynamic Type without extra work.
    private static func configureNavigationBar() {
        // Bridge the dynamic palette without resolving it at launch. UIKit can resolve the
        // same appearance against the navigation bar's current traits after a system change.
        let ground = UIColor(Color.aven.background)
        let ink = UIColor(Color.aven.foreground)

        let largeTitle: [NSAttributedString.Key: Any] = [.foregroundColor: ink]
        let title: [NSAttributedString.Key: Any] = [.foregroundColor: ink]

        // Collapsed bar (content scrolled under it): opaque background with a hairline.
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = ground
        appearance.shadowColor = UIColor(Color.aven.border)
        appearance.largeTitleTextAttributes = largeTitle
        appearance.titleTextAttributes = title

        // At the scroll edge the bar must stay transparent: an opaque scroll-edge background
        // hides the large title over scroll views (Lists) on current iOS. The screen's own
        // background shows through instead.
        let scrollEdge = UINavigationBarAppearance()
        scrollEdge.configureWithTransparentBackground()
        scrollEdge.largeTitleTextAttributes = largeTitle
        scrollEdge.titleTextAttributes = title

        let navigationBar = UINavigationBar.appearance()
        navigationBar.standardAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.scrollEdgeAppearance = scrollEdge
        navigationBar.compactScrollEdgeAppearance = scrollEdge
    }
}

/// Scopes navigation as well as tab models to the active server. A late completion can only
/// reach the router it captured before a switch.
private struct ServerContextView: View {
    let container: DependencyContainer
    let profiles: ServerProfilesViewModel?
    @State private var router: AppRouter

    init(
        container: DependencyContainer, profiles: ServerProfilesViewModel?,
        tab: AppTab = .threads, notificationThread: SessionSummary? = nil
    ) {
        self.container = container
        self.profiles = profiles
        _router = State(initialValue: AppRouter(tab: tab, notificationThread: notificationThread))
    }

    var body: some View {
        RootTabView(container: container)
            .environment(router)
            .environment(profiles)
    }
}

#if DEBUG
#Preview("Server context, dark") {
    ServerContextView(container: DependencyContainer(avenService: PreviewData.service()), profiles: nil)
        .previewChrome(appearance: .dark)
}

#Preview("Server context, light") {
    ServerContextView(container: DependencyContainer(avenService: PreviewData.service()), profiles: nil)
        .previewChrome(appearance: .light)
}
#endif
