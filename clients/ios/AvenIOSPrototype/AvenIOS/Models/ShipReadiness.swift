import Foundation

enum ShipReadiness: Equatable, Sendable {
    enum Workflow: Equatable, Sendable {
        case standard
        case repository
    }

    case checking
    case ready(Workflow)
    case noChanges
    case busy(String)
    case blocked(String, webURL: URL? = nil)
}
