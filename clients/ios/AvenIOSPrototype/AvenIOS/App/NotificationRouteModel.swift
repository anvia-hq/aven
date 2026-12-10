import Foundation
import Observation

/// A notification identifies its destination without carrying a title or transcript.
struct NotificationRoute: Equatable, Sendable {
    let eventID: String
    let profileID: URL
    let workspaceID: String
    let threadID: String
}

struct NotificationDestination: Equatable, Sendable {
    let profileID: URL
    let contextRevision: Int
    let thread: SessionSummary
}

enum NotificationRouteFailure: Error, Equatable, Sendable {
    case signInRequired
    case missingProfile
    case unavailable
    case denied

    var recoveryTab: AppTab {
        switch self {
        case .signInRequired, .missingProfile: .settings
        case .unavailable, .denied: .threads
        }
    }
}

@MainActor
@Observable
final class NotificationRouteModel {
    enum State: Equatable {
        case idle(AppTab)
        case resolving
        case destination(NotificationDestination)
        case failed(NotificationRouteFailure)
    }

    private(set) var state: State = .idle(.threads)
    private var receivedEvents: Set<String> = []

    func receive(
        _ route: NotificationRoute,
        resolve: (NotificationRoute) async -> Result<NotificationDestination, NotificationRouteFailure>
    ) async {
        guard state != .resolving, receivedEvents.insert(route.eventID).inserted else { return }
        state = .resolving
        switch await resolve(route) {
        case .success(let destination):
            guard destination.profileID == route.profileID, destination.thread.id == route.threadID else {
                state = .failed(.denied)
                return
            }
            state = .destination(destination)
        case .failure(let reason):
            state = .failed(reason)
        }
    }

    func recover() {
        guard case .failed(let reason) = state else { return }
        state = .idle(reason.recoveryTab)
    }
}
