import Testing

@testable import AvenIOS

@Suite("ThreadFilter")
struct ThreadFilterTests {
    let sessions = [
        session("auth", title: "Fix auth refresh", project: "aven-desktop", status: .needsInput),
        session("rate", title: "Add rate limiter", project: "aven-agents", status: .running),
        session("copy", title: "Landing copy", project: "aven-landing-page", status: .idle),
        session("fetch", title: "Web fetch tool", project: "aven-agents", status: .failed),
    ]

    @Test func blankQueryAndNoGroupReturnsEverything() {
        #expect(ThreadFilter.apply(sessions, query: "   ", group: nil).count == sessions.count)
    }

    @Test func queryMatchesTitleCaseInsensitively() {
        let result = ThreadFilter.apply(sessions, query: "AUTH", group: nil)
        #expect(result.map(\.id) == ["auth"])
    }

    @Test func queryMatchesProjectName() {
        let result = ThreadFilter.apply(sessions, query: "agents", group: nil)
        #expect(Set(result.map(\.id)) == ["rate", "fetch"])
    }

    @Test func groupFilterKeepsOnlyThatGroup() {
        let result = ThreadFilter.apply(sessions, query: "", group: .failed)
        #expect(result.map(\.id) == ["fetch"])
    }

    @Test func queryAndGroupCombine() {
        let result = ThreadFilter.apply(sessions, query: "agents", group: .running)
        #expect(result.map(\.id) == ["rate"])
    }

    @Test func noMatchReturnsEmpty() {
        #expect(ThreadFilter.apply(sessions, query: "kubernetes", group: nil).isEmpty)
    }

    @Test func countsPerGroup() {
        let counts = ThreadFilter.counts(sessions + [session("q", status: .notStarted)])
        #expect(counts[.running] == 2)
        #expect(counts[.needsInput] == 1)
        #expect(counts[.failed] == 1)
        #expect(counts[.idle] == 1)
    }

    // MARK: Snoozed and archived (F-10)

    private var shelvedMix: [SessionSummary] {
        var snoozed = session("z", status: .idle)
        snoozed.state = .snoozed
        var archived = session("a", status: .failed)
        archived.state = .archived
        return [session("o", status: .idle), snoozed, archived]
    }

    @Test func defaultListHidesSnoozedAndArchived() {
        #expect(ThreadFilter.apply(shelvedMix, query: "", group: nil).map(\.id) == ["o"])
        #expect(ThreadFilter.apply(shelvedMix, query: "", group: .failed).isEmpty)
    }

    @Test func archivedFilterShowsOnlySnoozedAndArchived() {
        #expect(ThreadFilter.apply(shelvedMix, query: "", group: .archived).map(\.id) == ["z", "a"])
    }

    @Test func shelvedThreadsCountOnlyTowardArchived() {
        #expect(ThreadFilter.counts(shelvedMix) == [.idle: 1, .archived: 2])
    }

    @Test func searchAloneKeepsShelvedThreads() {
        #expect(ThreadFilter.matching(shelvedMix, query: "").count == 3)
    }
}
