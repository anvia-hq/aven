import Testing

@testable import AvenIOS

@Suite("SessionEventReducer")
struct SessionEventReducerTests {
    let base = [session("s1", status: .running, sequence: 10)]

    @Test func inputRequestedMovesSessionToNeedsInput() throws {
        let result = SessionEventReducer.apply(
            event("s1", sequence: 11, .inputRequested(summary: "Asks: Redis?")),
            to: base
        )
        let s = try #require(result.first)
        #expect(s.status == .needsInput)
        #expect(s.pendingInputCount == 1)
        #expect(s.lastEventSummary == "Asks: Redis?")
        #expect(s.lastSequence == 11)
    }

    @Test func duplicateEventIsIgnored() {
        let e = event("s1", sequence: 11, .inputRequested(summary: "Asks"))
        let once = SessionEventReducer.apply(e, to: base)
        let twice = SessionEventReducer.apply(e, to: once)
        #expect(twice == once)
        #expect(twice.first?.pendingInputCount == 1)
    }

    @Test func staleEventIsIgnored() {
        let result = SessionEventReducer.apply(
            event("s1", sequence: 9, .runFailed(message: "old failure")),
            to: base
        )
        #expect(result == base)
    }

    @Test func genericStatusChangeCannotClaimCompletion() {
        let result = SessionEventReducer.apply(
            event("s1", sequence: 11, .statusChanged(.idle, summary: nil)),
            to: base
        )
        #expect(result.first?.status == .running)
    }

    @Test func runCompletedIsTerminal() {
        let result = SessionEventReducer.apply(
            event("s1", sequence: 11, .runCompleted(summary: "Done")),
            to: base
        )
        #expect(result.first?.status == .idle)
    }

    @Test func inputResolvedReturnsToRunningWhenNothingPending() {
        var sessions = SessionEventReducer.apply(
            event("s1", sequence: 11, .inputRequested(summary: "Q1")), to: base
        )
        sessions = SessionEventReducer.apply(
            event("s1", sequence: 12, .inputResolved(summary: "A1")), to: sessions
        )
        #expect(sessions.first?.status == .running)
        #expect(sessions.first?.pendingInputCount == 0)
    }

    @Test func unknownSessionIsIgnoredUnlessCreated() {
        let ignored = SessionEventReducer.apply(
            event("ghost", sequence: 1, .runFailed(message: "x")), to: base
        )
        #expect(ignored == base)

        let created = SessionEventReducer.apply(
            event("s2", sequence: 1, .sessionCreated(session("s2", status: .notStarted, sequence: 0))),
            to: base
        )
        #expect(created.map(\.id) == ["s1", "s2"])
    }
}

@Suite("SessionEventReducer steps")
struct SessionEventReducerStepTests {
    let base = [session("s1", status: .running, sequence: 10)]

    func step(_ id: String, live: Bool = true) -> AgentStep {
        AgentStep(id: id, kind: .tool, label: "tool \(id)", detail: "1s", isLive: live)
    }

    @Test func appendedStepBecomesLiveAndOthersSettle() throws {
        var sessions = SessionEventReducer.apply(event("s1", sequence: 11, .stepAppended(step("a"))), to: base)
        sessions = SessionEventReducer.apply(event("s1", sequence: 12, .stepAppended(step("b"))), to: sessions)
        let steps = try #require(sessions.first).recentSteps
        #expect(steps.map(\.id) == ["a", "b"])
        #expect(steps.map(\.isLive) == [false, true])
    }

    @Test func onlyTheLastThreeStepsAreKept() throws {
        var sessions = base
        for (offset, id) in ["a", "b", "c", "d"].enumerated() {
            sessions = SessionEventReducer.apply(event("s1", sequence: 11 + offset, .stepAppended(step(id))), to: sessions)
        }
        #expect(try #require(sessions.first).recentSteps.map(\.id) == ["b", "c", "d"])
    }

    @Test func inputRequestedStoresTheQuestionAndResolveClearsIt() throws {
        var sessions = SessionEventReducer.apply(
            event("s1", sequence: 11, .inputRequested(summary: "Asks: Use Redis?")), to: base
        )
        #expect(try #require(sessions.first).pendingQuestion == "Use Redis?")
        sessions = SessionEventReducer.apply(event("s1", sequence: 12, .inputResolved(summary: nil)), to: sessions)
        #expect(try #require(sessions.first).pendingQuestion == nil)
    }

    @Test func finishingARunSettlesLiveSteps() throws {
        var sessions = SessionEventReducer.apply(event("s1", sequence: 11, .stepAppended(step("a"))), to: base)
        sessions = SessionEventReducer.apply(event("s1", sequence: 12, .runFailed(message: "boom")), to: sessions)
        let s = try #require(sessions.first)
        #expect(s.status == .failed)
        #expect(s.recentSteps.allSatisfy { !$0.isLive })
    }

    @Test func threadItemsLeaveTheSummaryAndItsSequenceAlone() throws {
        let start = [session("a", status: .running, sequence: 5)]
        let item = ThreadItem(id: "m1", kind: .agentMessage("hi"), timestamp: referenceDate)
        let after = SessionEventReducer.apply(event("a", sequence: 6, .threadItemAppended(item)), to: start)
        #expect(after == start)
    }
}
