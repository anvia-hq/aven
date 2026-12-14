import Foundation

/// The run board's areas, in reading order: threads waiting on the person, threads working
/// now, pinned threads, and everything else. A pinned thread that waits or runs stays in that
/// area, where it needs attention; pins are for finding a quiet thread again (PRD F-16).
struct ThreadBoard: Sendable, Hashable {
    var needsInput: [SessionSummary]
    var active: [SessionSummary]
    var pinned: [SessionSummary] = []
    var earlier: [SessionSummary]

    var isEmpty: Bool { needsInput.isEmpty && active.isEmpty && pinned.isEmpty && earlier.isEmpty }

    /// Pinned threads, most recently pinned first.
    var pinnedRows: [BoardRow] { pinned.map { BoardRow(session: $0, isNested: false) } }

    /// Earlier sessions as thread rows: most recent first, each fork right under its parent
    /// when the parent is in the list too.
    var earlierRows: [BoardRow] { Self.rows(for: earlier) }

    /// Earlier sessions split by recency (Today, Yesterday, …), each as nested rows. A fork's
    /// group is its family's, so it always sits under its parent.
    func earlierSections(now: Date, calendar: Calendar = .current) -> [EarlierSection] {
        RecencyGroup.make(earlier, now: now, calendar: calendar).map { group in
            EarlierSection(id: group.id, rows: Self.rows(for: group.sessions))
        }
    }

    private static func rows(for sessions: [SessionSummary]) -> [BoardRow] {
        let ids = Set(sessions.map(\.id))
        let roots = sessions.filter { session in
            guard let parent = session.parentSessionId else { return true }
            return !ids.contains(parent)
        }
        return roots.flatMap { root in
            [BoardRow(session: root, isNested: false)]
                + sessions.filter { $0.parentSessionId == root.id }.map { BoardRow(session: $0, isNested: true) }
        }
    }

    var runningCount: Int { active.filter { $0.status == .running }.count }
    var notStartedCount: Int { active.filter { $0.status == .notStarted }.count }

    static func make(from sessions: [SessionSummary]) -> ThreadBoard {
        var board = ThreadBoard(needsInput: [], active: [], earlier: [])
        for session in sessions {
            switch session.status {
            case .needsInput: board.needsInput.append(session)
            case .running, .notStarted: board.active.append(session)
            case .idle, .failed:
                // A shelved thread stays with the shelved ones, pinned or not.
                if session.isPinned, !session.isShelved {
                    board.pinned.append(session)
                } else {
                    board.earlier.append(session)
                }
            }
        }
        board.pinned.sort { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
        board.needsInput.sort(by: ThreadGrouping.isMoreRecent)
        // Running before not started; within each, most recent activity first.
        board.active.sort { lhs, rhs in
            if (lhs.status == .running) != (rhs.status == .running) { return lhs.status == .running }
            return ThreadGrouping.isMoreRecent(lhs, rhs)
        }
        board.earlier.sort(by: ThreadGrouping.isMoreRecent)
        return board
    }
}

/// One recency group of the board's earlier threads.
struct EarlierSection: Identifiable, Sendable, Hashable {
    let id: RecencyGroup.Period
    let rows: [BoardRow]

    var label: String { id.label }
}

struct BoardRow: Identifiable, Sendable, Hashable {
    let session: SessionSummary
    let isNested: Bool
    var id: String { session.id }
}
