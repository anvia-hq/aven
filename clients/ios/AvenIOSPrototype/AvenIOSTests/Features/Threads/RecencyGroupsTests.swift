import Foundation
import Testing

@testable import AvenIOS

/// Same cases as Aven's `recency-groups.test.ts`.
@Suite("RecencyGroup")
struct RecencyGroupsTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 15))!

    private func thread(_ id: String, hoursAgo hours: Double, parent: String? = nil) -> SessionSummary {
        var item = session(id, status: .idle, parent: parent)
        item.updatedAt = Self.now.addingTimeInterval(-hours * 3600)
        return item
    }

    private func ids(_ sessions: [SessionSummary]) -> [[String]] {
        RecencyGroup.make(sessions, now: Self.now, calendar: Self.calendar).map { [$0.label] + $0.sessions.map(\.id) }
    }

    @Test func splitsIntoTodayYesterdayLast7Last30AndOlder() {
        let result = ids([
            thread("a", hoursAgo: 1),
            thread("y", hoursAgo: 20),
            thread("b", hoursAgo: 24 * 3),
            thread("c", hoursAgo: 24 * 20),
            thread("o", hoursAgo: 24 * 45),
            thread("d", hoursAgo: 2),
        ])
        #expect(
            result == [
                ["Today", "a", "d"],
                ["Yesterday", "y"],
                ["Last 7 days", "b"],
                ["Last 30 days", "c"],
                ["Older", "o"],
            ])
    }

    @Test func todayStartsAtMidnightNot24HoursAgo() {
        #expect(ids([thread("late", hoursAgo: 14), thread("early", hoursAgo: 16)]) == [["Today", "late"], ["Yesterday", "early"]])
    }

    @Test func omitsEmptyGroups() {
        #expect(ids([thread("old", hoursAgo: 24 * 15)]) == [["Last 30 days", "old"]])
        #expect(ids([]).isEmpty)
    }

    @Test func olderThan30DaysLandsInOlder() {
        #expect(ids([thread("stale", hoursAgo: 24 * 45)]) == [["Older", "stale"]])
    }

    @Test func forkStaysWithItsParentInTheGroupOfWhicheverWasTouchedLast() {
        let result = ids([
            thread("fork", hoursAgo: 1, parent: "parent"),
            thread("parent", hoursAgo: 24 * 10),
            thread("other", hoursAgo: 24 * 10),
        ])
        #expect(result == [["Today", "fork", "parent"], ["Last 30 days", "other"]])
    }

    @Test func boardSectionsNestTheForkUnderItsParent() {
        let board = ThreadBoard.make(from: [
            thread("fork", hoursAgo: 1, parent: "parent"),
            thread("parent", hoursAgo: 24 * 10),
            thread("other", hoursAgo: 24 * 10),
        ])
        let sections = board.earlierSections(now: Self.now, calendar: Self.calendar)
        #expect(sections.map(\.id) == [.today, .month])
        #expect(sections[0].rows.map(\.id) == ["parent", "fork"])
        #expect(sections[0].rows.map(\.isNested) == [false, true])
    }
}
