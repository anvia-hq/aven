import Foundation

enum ThreadFilter {
    /// Filters by search text (title or project name, case- and diacritic-insensitive)
    /// and optionally by group. Both conditions must match. Snoozed and archived threads only
    /// show under `.archived`; every other group, and no group, leaves them out (F-10).
    static func apply(
        _ sessions: [SessionSummary],
        query: String,
        group: ThreadGroup?
    ) -> [SessionSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return sessions.filter { session in
            let matchesGroup: Bool =
                switch group {
                case .archived: session.isShelved
                case .some(let group): !session.isShelved && ThreadGroup(status: session.status) == group
                case nil: !session.isShelved
                }
            return matchesGroup && matches(session, trimmedQuery: trimmed)
        }
    }

    /// Search alone: title or project name, whatever the group or state. Drives the chip counts.
    static func matching(_ sessions: [SessionSummary], query: String) -> [SessionSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return sessions.filter { matches($0, trimmedQuery: trimmed) }
    }

    private static func matches(_ session: SessionSummary, trimmedQuery: String) -> Bool {
        trimmedQuery.isEmpty
            || session.title.localizedStandardContains(trimmedQuery)
            || session.projectName.localizedStandardContains(trimmedQuery)
    }

    /// Session count per group, used by the filter chips. Snoozed and archived threads count
    /// only toward `.archived`.
    static func counts(_ sessions: [SessionSummary]) -> [ThreadGroup: Int] {
        sessions.reduce(into: [:]) { counts, session in
            counts[session.isShelved ? .archived : ThreadGroup(status: session.status), default: 0] += 1
        }
    }
}
