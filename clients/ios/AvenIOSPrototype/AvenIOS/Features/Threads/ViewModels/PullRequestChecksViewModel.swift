import Foundation
import Observation

/// The thread's pull requests and their CI (PRD v0.2 F-31). Read-only.
@MainActor
@Observable
final class PullRequestChecksViewModel {
    enum State: Equatable {
        case loading
        case loaded([PullRequestChecks])
        case failed(String)
    }

    private(set) var state: State = .loading
    /// Shown while loading and when the server has nothing on GitHub to add.
    let pullRequest: PullRequestRef
    private let sessionId: String
    private let service: any AvenService

    init(pullRequest: PullRequestRef, sessionId: String, service: any AvenService) {
        self.pullRequest = pullRequest
        self.sessionId = sessionId
        self.service = service
    }

    func load() async {
        state = .loading
        do {
            let pulls = try await service.pullRequestChecks(sessionId: sessionId)
            let selected = pulls.filter { $0.number == pullRequest.number }
            state = .loaded(selected.isEmpty ? [] : selected + pulls.filter { $0.number != pullRequest.number })
        } catch is CancellationError {
        } catch {
            state = .failed((error as? AvenError)?.message ?? AvenError.unknown.message)
        }
    }

    /// "2 checks failing", "Checks passed", …
    nonisolated static func summary(_ checks: PullRequestChecks) -> String {
        switch checks.checksState {
        case .passing: return "Checks passed"
        case .pending: return "Checks running"
        case .none: return "No checks"
        case .failing:
            let count = checks.failing.count
            return count == 0 ? "Checks failing" : count == 1 ? "1 check failing" : "\(count) checks failing"
        }
    }
}
