import Foundation
import Observation

@MainActor
@Observable
final class ProjectsViewModel {
    struct Section: Identifiable, Equatable {
        let project: ProjectRef
        let threads: [SessionSummary]

        var id: String { project.id }
    }

    enum ViewState: Equatable {
        case loading
        case ready([Section], offline: Bool)
        case error(AvenError)
    }

    struct LoadKey: Equatable {
        let connectionAttempt: Int
        let scope: ThreadListScope?
        let isOnline: Bool
        let retry: Int
    }

    let home: ThreadListViewModel
    private let service: any AvenService
    private var retryCount = 0
    private var result: (key: LoadKey, catalog: Result<[ProjectRef], AvenError>)?

    init(home: ThreadListViewModel, service: any AvenService) {
        self.home = home
        self.service = service
    }

    var loadKey: LoadKey {
        LoadKey(connectionAttempt: home.connectionAttempt, scope: home.snapshotScope, isOnline: home.canCreateSession, retry: retryCount)
    }

    var state: ViewState {
        if home.isSessionExpired { return .error(.sessionExpired) }
        if home.isOffline { return .ready(sections(from: home.projects), offline: true) }
        switch home.state {
        case .loading: return .loading
        case .signedOut: return .error(.signedOut)
        case .sessionExpired: return .error(.sessionExpired)
        case .error(let error):
            if ThreadReadOnlyReason(error: error) == .offline { return .ready([], offline: true) }
            return .error(error)
        case .loaded, .empty: break
        }
        guard let result, result.key == loadKey else { return .loading }
        switch result.catalog {
        case .success(let projects): return .ready(sections(from: projects), offline: false)
        case .failure(let error): return .error(error)
        }
    }

    func load(_ key: LoadKey) async {
        guard key.isOnline, key == loadKey, result?.key != key else { return }
        let catalog: Result<[ProjectRef], AvenError>
        do {
            catalog = .success(try await service.projects())
        } catch is CancellationError {
            return
        } catch {
            catalog = .failure(error as? AvenError ?? .unknown)
        }
        // Retry, sign-in and workspace changes invalidate in-flight responses.
        guard key == loadKey, !Task.isCancelled else { return }
        if case .failure(let error) = catalog { home.reportConnectionFailure(error) }
        result = (key, catalog)
    }

    func retry() {
        if home.canCreateSession {
            retryCount += 1
        } else {
            home.retry()
        }
    }

    private func sections(from projects: [ProjectRef]) -> [Section] {
        let threads = Dictionary(grouping: home.sessions.filter { !$0.isShelved }, by: \.projectId)
        return projects.sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }.map { project in
            Section(project: project, threads: (threads[project.id] ?? []).sorted(by: ThreadGrouping.isMoreRecent))
        }
    }
}
