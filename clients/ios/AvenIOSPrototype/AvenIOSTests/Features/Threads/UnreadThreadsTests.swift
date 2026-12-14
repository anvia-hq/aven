import Testing

@testable import AvenIOS

@Suite("Unread threads")
struct UnreadThreadsTests {
    @Test func dropsThreadsMissingFromTheSnapshot() {
        var unread = UnreadThreads(ids: ["a", "gone"])
        unread.observeSnapshot([session("a", status: .idle), session("running")], openID: nil)
        #expect(unread.ids == ["a"])

        unread.observeSnapshot([session("a", status: .idle)], openID: nil)
        unread.observeSnapshot([session("a", status: .idle), session("running", status: .idle)], openID: nil)
        #expect(unread.ids == ["a"])
    }

    @Test func unchangedSnapshotPreservesPreviousUnread() {
        var unread = UnreadThreads(ids: ["a"])
        unread.observeSnapshot([session("a", status: .idle), session("b", status: .idle)], openID: "b")
        #expect(unread.ids == ["a"])
    }

    @Test func onlyKnownRunningThreadsThatStopBecomeUnread() {
        var unread = UnreadThreads()
        unread.observeSnapshot([session("finishes"), session("running"), session("idle", status: .idle)], openID: nil)
        unread.observeSnapshot(
            [session("finishes", status: .idle), session("running"), session("idle", status: .idle), session("new", status: .idle)],
            openID: nil)
        #expect(unread.ids == ["finishes"])

        unread.markRead("finishes")
        unread.observe(session("finishes", status: .idle), openID: nil)
        #expect(unread.ids.isEmpty)
    }

    @Test func openThreadClearsTheMarkAndCanBecomeUnreadOnALaterRun() {
        var unread = UnreadThreads(ids: ["a"])
        unread.observe(session("a"), openID: "a")
        unread.observe(session("a", status: .idle), openID: "a")
        #expect(unread.ids.isEmpty)

        unread.observe(session("a"), openID: "a")
        unread.observe(session("a", status: .idle), openID: nil)
        #expect(unread.ids == ["a"])
    }
}
