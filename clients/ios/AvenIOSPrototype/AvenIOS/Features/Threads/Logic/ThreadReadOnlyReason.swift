import Foundation

enum ThreadReadOnlyReason: Equatable {
    case offline
    case sessionExpired
    case reconnecting

    init?(error: AvenError) {
        switch error {
        case .hostUnreachable, .serverUnreachable: self = .offline
        case .sessionExpired: self = .sessionExpired
        default: return nil
        }
    }

    var message: String {
        switch self {
        case .offline: "Thread changes are unavailable while offline."
        case .sessionExpired: "Your session ended. Sign in again to make changes."
        case .reconnecting: "Thread changes are unavailable while reconnecting."
        }
    }
}
