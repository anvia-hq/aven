import Foundation
import Testing

@testable import AvenKit

@Suite struct ProfileActivityTests {
    @Test func handleFallsBackToEmailThenYou() {
        #expect(ProfileActivity.handle(name: "Randy P.", email: "r@x.dev") == "randyp")
        #expect(ProfileActivity.handle(name: "!!!", email: "randy@x.dev") == "randy")
        #expect(ProfileActivity.handle(name: "", email: "") == "you")
    }

    @Test func spanLabelReadsLikeTheWeb() {
        #expect(ProfileActivity.spanLabel(ms: 0) == "—")
        #expect(ProfileActivity.spanLabel(ms: 30_000) == "1m")
        #expect(ProfileActivity.spanLabel(ms: 5_400_000) == "1.5h")
        #expect(ProfileActivity.spanLabel(ms: 30 * 3_600_000) == "1d 6h")
        #expect(ProfileActivity.spanLabel(ms: 48 * 3_600_000) == "2d")
    }

    @Test func compactNumberAbbreviates() {
        #expect(ProfileActivity.compactNumber(950) == "950")
        #expect(ProfileActivity.compactNumber(1_200) == "1.2K")
        #expect(ProfileActivity.compactNumber(3_000_000) == "3M")
    }

    @Test func heatmapEndsOnTodayAndLeavesLaterCellsEmpty() {
        let days = [ProfileDay(date: "2026-12-02", tokens: 500)]
        let weeks = ProfileActivity.weeks(days: days, today: "2026-12-02")
        #expect(weeks.count == ProfileActivity.heatmapWeeks)
        let last = weeks.last!
        #expect(last.cells.compactMap { $0 }.last == HeatmapCell(date: "2026-12-02", tokens: 500))
        #expect(last.cells.suffix(3).allSatisfy { $0 == nil })
        #expect(weeks.first?.label != nil)
    }

    @Test func seriesFillsGapsWithZero() {
        let days = [ProfileDay(date: "2026-11-30", tokens: 7), ProfileDay(date: "2026-12-02", tokens: 3)]
        let series = ProfileActivity.series(days: days, today: "2026-12-02")
        #expect(series.dates == ["2026-11-30", "2026-12-01", "2026-12-02"])
        #expect(series.values == [7, 0, 3])
    }

    @Test func levelBucketsByShareOfBusiestDay() {
        #expect(ProfileActivity.level(tokens: 0, most: 10) == 0)
        #expect(ProfileActivity.level(tokens: 2, most: 10) == 1)
        #expect(ProfileActivity.level(tokens: 10, most: 10) == 4)
    }
}
