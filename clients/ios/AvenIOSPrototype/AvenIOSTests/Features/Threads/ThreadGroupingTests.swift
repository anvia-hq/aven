import Testing

@testable import AvenIOS

@Suite("ThreadGrouping")
struct ThreadGroupingTests {
    @Test func emptyListHasNoSections() {
        #expect(ThreadGrouping.sections(from: []).isEmpty)
    }

    @Test func singleStatusProducesSingleSection() {
        let sections = ThreadGrouping.sections(from: [
            session("a", status: .idle),
            session("b", status: .idle),
        ])
        #expect(sections.map(\.group) == [.idle])
        #expect(sections.first?.sessions.count == 2)
    }

    @Test func sectionsFollowAttentionFirstOrder() {
        let sections = ThreadGrouping.sections(from: [
            session("f", status: .failed),
            session("c", status: .idle),
            session("q", status: .notStarted),
            session("r", status: .running),
            session("n", status: .needsInput),
        ])
        #expect(sections.map(\.group) == [.needsInput, .running, .failed, .idle])
    }

    @Test func notStartedSessionsAreGroupedWithRunning() {
        let sections = ThreadGrouping.sections(from: [
            session("q", status: .notStarted),
            session("r", status: .running),
        ])
        #expect(sections.map(\.group) == [.running])
        #expect(sections.first?.sessions.count == 2)
    }

    @Test func sessionsAreMostRecentFirst() {
        let sections = ThreadGrouping.sections(from: [
            session("old", secondsAgo: 600),
            session("new", secondsAgo: 10),
            session("mid", secondsAgo: 120),
        ])
        #expect(sections.first?.sessions.map(\.id) == ["new", "mid", "old"])
    }

    @Test func tiesAreBrokenByIdForStableOrder() {
        let sections = ThreadGrouping.sections(from: [
            session("b", secondsAgo: 60),
            session("a", secondsAgo: 60),
        ])
        #expect(sections.first?.sessions.map(\.id) == ["a", "b"])
    }

    @Test(arguments: SessionStatus.allCases)
    func everyStatusMapsToAGroup(status: SessionStatus) {
        #expect(ThreadGrouping.sections(from: [session("x", status: status)]).count == 1)
    }
}
