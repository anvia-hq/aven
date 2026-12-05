#if DEBUG
import SwiftUI

// Debug-only support for Xcode previews: every screen and component can be reviewed in the
// canvas without running the simulator. Nothing here ships in a Release build.

/// Fixed sample data for previews, built from the mock host's fixtures.
@MainActor
enum PreviewData {
    static let now = Date()

    /// Registers the bundled fonts once, as `AvenApp` does at launch.
    static let fonts: Void = AvenFontRegistry.registerBundledFonts()

    static var sessions: [SessionSummary] { MockFixtures.sessions(now: now) }

    static func session(_ id: String) -> SessionSummary {
        sessions.first { $0.id == id } ?? sessions[0]
    }

    static var waitingOnQuestion: SessionSummary { session(MockFixtures.SessionID.authRefresh) }
    static var waitingOnSecret: SessionSummary { session(MockFixtures.SessionID.stagingDeploy) }
    static var running: SessionSummary { session(MockFixtures.SessionID.rateLimiter) }
    static var streaming: SessionSummary { session(MockFixtures.SessionID.settingsMigration) }
    static var notStarted: SessionSummary { session(MockFixtures.SessionID.changelog) }
    static var idle: SessionSummary { session(MockFixtures.SessionID.landingCopy) }
    static var failed: SessionSummary { session(MockFixtures.SessionID.webFetch) }
    static var fork: SessionSummary { session(MockFixtures.SessionID.webFetchRetry) }

    static func thread(for session: SessionSummary) -> SessionThread {
        MockThreads.thread(for: session, hostOnline: true, now: now)
    }

    static func host(_ state: HostConnectionState = .online) -> Host {
        MockFixtures.host(state: state, now: now)
    }

    static var runners: [Runner] { MockFixtures.runners(now: now) }

    static let singleQuestion = PendingInput(
        kind: .question,
        questions: [
            InputQuestion(
                id: "rotation",
                text: "Rotate the refresh token on every request?",
                choices: [.init(label: "Every request", value: "Every request"), .init(label: "Near expiry", value: "Near expiry")]
            )
        ])

    static let freeQuestion = PendingInput(
        kind: .question,
        questions: [
            InputQuestion(id: "window", text: "How long should the rate-limit window be?")
        ])

    static let severalQuestions = PendingInput(
        kind: .question,
        questions: [
            InputQuestion(
                id: "store",
                text: "Where should the limiter keep its counters?",
                choices: [.init(label: "In memory", value: "memory"), .init(label: "Redis", value: "redis")],
                allowsCustom: false
            ),
            InputQuestion(id: "limit", text: "How many requests a minute per host?"),
        ])

    static let secret = PendingInput(
        kind: .secret,
        questions: [
            InputQuestion(id: "STAGING_DEPLOY_TOKEN", text: "Token for the staging deploy API"),
            InputQuestion(id: "SENTRY_DSN", text: "Sentry DSN for the preview build"),
        ])

    /// A mock host for a scenario, with no latency so previews settle at once.
    static func service(_ scenario: MockScenario = .happy) -> MockAvenService {
        MockAvenService(scenario: scenario, latency: .zero, eventInterval: .seconds(2), now: now, keepsStreamOpen: true)
    }
}

extension View {
    /// The app’s chrome with an explicit preview appearance. Pass nil to follow the canvas.
    func previewChrome(router: AppRouter = AppRouter(), appearance: ColorScheme? = .dark) -> some View {
        _ = PreviewData.fonts
        return
            self
            .environment(router)
            .tint(Color.aven.foreground)
            .background(Color.aven.background)
            .preferredColorScheme(appearance)
    }

    /// A component on the screen inset, as it sits on the board.
    func previewCard(appearance: ColorScheme? = .dark) -> some View {
        padding(AvenSpacing.screenInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .previewChrome(appearance: appearance)
    }
}

/// Loads the shared thread list from a mock scenario and keeps it live, as `RootTabView` does.
struct PreviewHomeLoader<Content: View>: View {
    @State private var model: ThreadListViewModel
    private let service: any AvenService
    private let refreshes: Bool
    private let startsEmpty: Bool
    private let content: (ThreadListViewModel) -> Content

    /// - refreshes: load a second time, as pull to refresh does (shows `sessionExpired`).
    /// - startsEmpty: use up the mock's first list load first, so the session ends before
    ///   anything is on screen.
    init(
        _ scenario: MockScenario = .happy,
        refreshes: Bool = false,
        startsEmpty: Bool = false,
        @ViewBuilder content: @escaping (ThreadListViewModel) -> Content
    ) {
        let service = PreviewData.service(scenario)
        self.service = service
        self.refreshes = refreshes
        self.startsEmpty = startsEmpty
        _model = State(initialValue: ThreadListViewModel(service: service))
        self.content = content
    }

    var body: some View {
        content(model)
            .task {
                if startsEmpty { _ = try? await service.sessions() }
                await model.load()
                if refreshes { await model.refresh() }
                await model.observeEvents()
            }
            .previewChrome()
    }
}
#endif
