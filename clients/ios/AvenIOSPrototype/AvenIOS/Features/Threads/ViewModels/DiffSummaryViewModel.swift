import Foundation
import Observation

/// The thread's Changes sheet (PRD v0.2 F-30): the files a scope changed, read from the
/// server's patch, with Ship readiness for unshipped changes.
@MainActor
@Observable
final class DiffSummaryViewModel {
    enum State: Equatable, Sendable {
        case loading
        case loaded(ThreadDiff)
        /// The runner that holds the workspace is away.
        case unavailable
        case failed(String)
    }

    var scope: DiffScope = .turn
    private(set) var state: State = .loading

    private(set) var readiness: ShipReadiness = .checking
    private(set) var submission: ShipSubmission = .idle
    private(set) var isRefreshingShip = false

    let sessionId: String
    private weak var thread: ThreadDetailViewModel?
    private let service: any AvenService

    init(sessionId: String, service: any AvenService, thread: ThreadDetailViewModel? = nil) {
        self.sessionId = sessionId
        self.service = service
        self.thread = thread
    }

    struct LoadKey: Equatable {
        let scope: DiffScope
        let connection: ThreadReadOnlyReason?
    }

    var loadKey: LoadKey { .init(scope: scope, connection: thread?.readOnlyReason) }
    var showsShip: Bool { scope == .unshipped && service.supportsShipReadiness }
    var shipDestination: ShipDestination? { thread.flatMap { ShipDestination(session: $0.session) } }
    var isSubmittingShip: Bool { submission == .submitting }

    func submitShip(_ mode: ShipDestination.Mode, to destination: ShipDestination) async {
        guard submission == .idle, !isRefreshingShip, showsShip else { return }
        guard case .ready = shipStatus, shipDestination == destination, destination.modes.contains(mode) else {
            submission = .rejected("The destination or thread state changed. Refresh Ship status before trying again.")
            return
        }
        submission = .submitting
        do {
            switch try await service.requestShip(sessionId: sessionId, destination: destination, mode: mode) {
            case .accepted: submission = .accepted
            case .rejected(let reason): submission = .rejected(reason)
            case .unconfirmed: submission = .unconfirmed
            }
        } catch {
            submission = .unconfirmed
        }
    }

    func refreshShip() async {
        guard showsShip, !isRefreshingShip else { return }
        switch submission {
        case .rejected, .unconfirmed: break
        default: return
        }
        isRefreshingShip = true
        defer { isRefreshingShip = false }
        await load()
        if !Task.isCancelled, showsShip, case .ready = shipStatus, shipDestination != nil {
            submission = .idle
        }
    }

    var shipStatus: ShipReadiness {
        if thread?.session.isCreatedByViewer == false {
            return .blocked("Only the person who created this thread can Ship its changes.")
        }
        if let reason = thread?.readOnlyReason {
            return .blocked(reason.message)
        }
        switch readiness {
        case .ready:
            switch state {
            case .loading: return .checking
            case .unavailable: return .blocked("The runner that holds this workspace is offline.")
            case .failed(let reason): return .blocked(reason)
            case .loaded(let diff):
                if diff.files.isEmpty { return .noChanges }
                if thread?.session.status == .running || thread?.session.status == .needsInput {
                    return .busy("Wait for the current run to finish before shipping its changes.")
                }
                return readiness
            }
        default:
            return readiness
        }
    }

    func load() async {
        let requestedScope = scope
        state = .loading
        readiness = .checking
        async let diff = fetchDiff(requestedScope)
        async let ship = fetchShipReadiness(for: requestedScope)
        let result = await diff
        guard !Task.isCancelled, scope == requestedScope else { return }
        state = result
        let gate = await ship
        guard !Task.isCancelled, scope == requestedScope else { return }
        readiness = gate
    }

    private func fetchDiff(_ scope: DiffScope) async -> State {
        do {
            guard let diff = try await service.diff(sessionId: sessionId, scope: scope) else { return .unavailable }
            return .loaded(diff)
        } catch is CancellationError {
            return .loading
        } catch {
            return .failed((error as? AvenError)?.message ?? AvenError.unknown.message)
        }
    }

    private func fetchShipReadiness(for scope: DiffScope) async -> ShipReadiness {
        guard scope == .unshipped, service.supportsShipReadiness, thread?.session.isCreatedByViewer != false,
            thread?.readOnlyReason == nil
        else { return .checking }
        do {
            return try await service.shipReadiness(sessionId: sessionId)
        } catch is CancellationError {
            return .checking
        } catch {
            return .blocked((error as? AvenError)?.message ?? AvenError.unknown.message)
        }
    }

    /// "3 files · +22 −1".
    static func totals(_ diff: ThreadDiff) -> String {
        let files = diff.files.count == 1 ? "1 file" : "\(diff.files.count) files"
        return "\(files) · +\(diff.additions) −\(diff.deletions)"
    }

    /// What an empty scope means.
    static func emptyMessage(for scope: DiffScope) -> String {
        switch scope {
        case .turn: "The latest run didn't change any files."
        case .all: "This thread hasn't changed any files."
        case .unshipped: "Everything this thread changed is shipped."
        }
    }
}
