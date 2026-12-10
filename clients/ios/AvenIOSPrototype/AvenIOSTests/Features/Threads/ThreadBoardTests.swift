import Foundation
import Testing

@testable import AvenIOS

@Suite("ThreadBoard")
struct ThreadBoardTests {
    @Test func emptyInputMakesEmptyBoard() {
        #expect(ThreadBoard.make(from: []).isEmpty)
    }

    @Test func runningComesBeforeNotStartedEvenWhenOlder() {
        let board = ThreadBoard.make(from: [
            session("q", status: .notStarted, secondsAgo: 5),
            session("r", status: .running, secondsAgo: 600),
        ])
        #expect(board.active.map(\.id) == ["r", "q"])
    }

    @Test func endedSessionsGoToEarlierMostRecentFirst() {
        let board = ThreadBoard.make(from: [
            session("f", status: .failed, secondsAgo: 300),
            session("c", status: .idle, secondsAgo: 60),
            session("i", status: .idle, secondsAgo: 900),
        ])
        #expect(board.earlier.map(\.id) == ["c", "f", "i"])
        #expect(board.active.isEmpty)
    }
}

@Suite("RunFormat")
struct RunFormatTests {
    @Test func elapsedUsesMinutesSecondsThenHours() {
        let start = referenceDate
        #expect(RunFormat.elapsed(from: start, to: start.addingTimeInterval(552)) == "9:12")
        #expect(RunFormat.elapsed(from: start, to: start.addingTimeInterval(3765)) == "1:02:45")
        #expect(RunFormat.elapsed(from: start, to: start.addingTimeInterval(-5)) == "0:00")
    }

    @Test func tokensAreCompact() {
        #expect(RunFormat.tokens(920) == "920 tok")
        #expect(RunFormat.tokens(18_400) == "18.4k tok")
        #expect(RunFormat.tokens(152_000) == "152k tok")
    }

    @Test func ageIsCompact() {
        let now = referenceDate
        #expect(RunFormat.age(of: now.addingTimeInterval(-30), now: now) == "30s")
        #expect(RunFormat.age(of: now.addingTimeInterval(-3 * 3600), now: now) == "3h")
        #expect(RunFormat.age(of: now.addingTimeInterval(-2 * 86_400), now: now) == "2d")
    }

    @Test func forksSitUnderTheirParentInEarlier() {
        let board = ThreadBoard.make(from: [
            session("parent", status: .failed, secondsAgo: 600),
            session("other", status: .idle, secondsAgo: 300),
            session("fork", status: .idle, secondsAgo: 60, parent: "parent"),
        ])
        #expect(board.earlierRows.map(\.id) == ["other", "parent", "fork"])
        #expect(board.earlierRows.map(\.isNested) == [false, false, true])
    }

    @Test func forkWhoseParentIsNotEarlierStaysTopLevel() {
        let board = ThreadBoard.make(from: [
            session("parent", status: .running),
            session("fork", status: .idle, secondsAgo: 60, parent: "parent"),
        ])
        #expect(board.earlierRows.map(\.id) == ["fork"])
        #expect(board.earlierRows.first?.isNested == false)
    }

    /// Pins collect quiet threads, newest pin first; waiting, running and shelved ones stay put.
    @Test func pinnedQuietThreadsGetTheirOwnArea() {
        func pinned(_ id: String, status: SessionStatus, pinnedSecondsAgo: TimeInterval, state: ThreadState = .open) -> SessionSummary {
            var s = session(id, status: status)
            s.pinnedAt = referenceDate.addingTimeInterval(-pinnedSecondsAgo)
            s.state = state
            return s
        }
        let board = ThreadBoard.make(from: [
            pinned("old", status: .idle, pinnedSecondsAgo: 900),
            pinned("new", status: .failed, pinnedSecondsAgo: 60),
            pinned("asks", status: .needsInput, pinnedSecondsAgo: 30),
            pinned("runs", status: .running, pinnedSecondsAgo: 30),
            pinned("shelf", status: .idle, pinnedSecondsAgo: 10, state: .archived),
            session("plain", status: .idle),
        ])
        #expect(board.pinned.map(\.id) == ["new", "old"])
        #expect(board.needsInput.map(\.id) == ["asks"])
        #expect(board.active.map(\.id) == ["runs"])
        #expect(Set(board.earlier.map(\.id)) == ["shelf", "plain"])
    }
}
