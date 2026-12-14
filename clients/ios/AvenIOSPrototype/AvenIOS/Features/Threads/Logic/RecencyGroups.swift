import Foundation

/// Splits threads by when they were last touched, as Aven's web list does
/// (`apps/platform/src/modules/threads/recency-groups.ts`): Today, Yesterday, Last 7 days,
/// Last 30 days, Older. A fork goes with its root thread, into the group of whichever in that
/// family was touched last. Today starts at local midnight, not 24 hours ago.
struct RecencyGroup: Identifiable, Sendable, Hashable {
    enum Period: String, CaseIterable, Sendable, Hashable {
        case today, yesterday, week, month, older

        var label: String {
            switch self {
            case .today: "Today"
            case .yesterday: "Yesterday"
            case .week: "Last 7 days"
            case .month: "Last 30 days"
            case .older: "Older"
            }
        }
    }

    let id: Period
    /// In the order they came in.
    let sessions: [SessionSummary]

    var label: String { id.label }

    /// Groups in display order; empty groups are left out.
    static func make(_ sessions: [SessionSummary], now: Date, calendar: Calendar = .current) -> [RecencyGroup] {
        let day: TimeInterval = 86_400
        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-day)
        let weekAgo = now.addingTimeInterval(-7 * day)
        let monthAgo = now.addingTimeInterval(-30 * day)

        let byId = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func root(of session: SessionSummary) -> String {
            var current = session
            var seen: Set<String> = []
            while let parent = current.parentSessionId, !seen.contains(current.id), let next = byId[parent] {
                seen.insert(current.id)
                current = next
            }
            return current.id
        }

        var latest: [String: Date] = [:]
        for session in sessions {
            let key = root(of: session)
            latest[key] = max(latest[key] ?? .distantPast, session.updatedAt)
        }

        func group(of session: SessionSummary) -> Period {
            let at = latest[root(of: session)] ?? session.updatedAt
            if at >= startOfToday { return .today }
            if at >= startOfYesterday { return .yesterday }
            if at >= weekAgo { return .week }
            if at >= monthAgo { return .month }
            return .older
        }

        let grouped = Dictionary(grouping: sessions, by: group(of:))
        return Period.allCases.compactMap { id in
            guard let items = grouped[id], !items.isEmpty else { return nil }
            return RecencyGroup(id: id, sessions: items)
        }
    }
}
