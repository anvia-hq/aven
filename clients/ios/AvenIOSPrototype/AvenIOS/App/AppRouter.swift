import Observation
import SwiftUI

/// Tabs of PRD v0.2 §6: Threads, Activity, Settings.
enum AppTab: Hashable {
    case threads
    case activity
    case settings
}

enum ThreadRoute: Hashable {
    case projects
    case detail(SessionSummary)
}

enum AppSheet: String, Identifiable {
    case newThread
    case signIn

    var id: String { rawValue }
}

/// Owns tab selection, the Threads navigation stack and app-level sheets.
/// Each tab keeps its own NavigationStack, so switching tabs never resets another tab's stack.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab
    var threadsPath: [ThreadRoute]
    var presentedSheet: AppSheet?

    init(tab: AppTab = .threads, notificationThread: SessionSummary? = nil) {
        selectedTab = tab
        threadsPath = notificationThread.map { [.detail($0)] } ?? []
    }

    var openThreadID: String? {
        guard selectedTab == .threads, case .detail(let session) = threadsPath.last else { return nil }
        return session.id
    }

    func openThread(_ session: SessionSummary) {
        selectedTab = .threads
        threadsPath.append(.detail(session))
    }

    func showProjects() {
        threadsPath.append(.projects)
    }

    func showSettings() {
        selectedTab = .settings
    }

    func present(_ sheet: AppSheet) {
        presentedSheet = sheet
    }
}
