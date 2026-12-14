import Foundation

/// Groups shown on the Threads home, in display order (PRD v0.2 F-10): what needs you, what
/// runs, what failed, then the rest.
enum ThreadGroup: String, CaseIterable, Identifiable, Sendable, Hashable {
    case needsInput
    case running
    case failed
    case idle
    /// Snoozed and archived threads, whatever their status. Not a status group: these threads
    /// are left out of every other group (F-10).
    case archived

    /// The groups a status maps to, in display order.
    static let statusGroups: [ThreadGroup] = [.needsInput, .running, .failed, .idle]

    var id: String { rawValue }

    init(status: SessionStatus) {
        switch status {
        case .needsInput: self = .needsInput
        case .notStarted, .running: self = .running
        case .failed: self = .failed
        case .idle: self = .idle
        }
    }

    /// Representative status, used to reuse the status label/icon/tint.
    var representativeStatus: SessionStatus {
        switch self {
        case .needsInput: .needsInput
        case .running: .running
        case .failed: .failed
        case .idle, .archived: .idle
        }
    }
}

struct ThreadSection: Identifiable, Sendable, Hashable {
    let group: ThreadGroup
    let sessions: [SessionSummary]

    var id: ThreadGroup { group }
}

enum ThreadGrouping {
    /// Builds sections in `ThreadGroup` order, each sorted most-recent first.
    /// Empty groups are omitted.
    static func sections(from sessions: [SessionSummary]) -> [ThreadSection] {
        let grouped = Dictionary(grouping: sessions) { ThreadGroup(status: $0.status) }
        return ThreadGroup.statusGroups.compactMap { group in
            guard let items = grouped[group], !items.isEmpty else { return nil }
            return ThreadSection(group: group, sessions: items.sorted(by: isMoreRecent))
        }
    }

    /// Most recent first; ties broken by id so ordering is stable.
    static func isMoreRecent(_ lhs: SessionSummary, _ rhs: SessionSummary) -> Bool {
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
        return lhs.id < rhs.id
    }
}
