import Foundation
import Testing

@testable import AvenIOS

@Suite("ThreadEventReducer")
struct ThreadEventReducerTests {
    private let message = ThreadItem(id: "m1", kind: .agentMessage("hello"), timestamp: referenceDate)

    @Test func appendsNewItemsOnce() {
        let start = thread("a", items: [])
        let added = ThreadEventReducer.apply(event("a", sequence: 2, .threadItemAppended(message)), to: start)
        let replayed = ThreadEventReducer.apply(event("a", sequence: 2, .threadItemAppended(message)), to: added)
        #expect(replayed.items.map(\.id) == ["m1"])
    }

    @Test func ignoresOtherSessions() {
        let start = thread("a", items: [])
        let after = ThreadEventReducer.apply(event("b", sequence: 2, .threadItemAppended(message)), to: start)
        #expect(after.items.isEmpty)
    }

    @Test func resentStepUpdatesInPlace() {
        let start = thread(
            "a",
            items: [
                ThreadItem(id: "g", kind: .activity(summary: "", steps: [step("s1", live: true, detail: "1/4")]), timestamp: referenceDate)
            ])
        var progressed = step("s1", live: true, detail: "4/4")
        progressed.progress = 1
        let after = ThreadEventReducer.apply(event("a", sequence: 2, .stepAppended(progressed)), to: start)
        #expect(after.items.count == 1)
        #expect(after.items[0].steps.map(\.detail) == ["4/4"])
    }

    @Test func newStepJoinsTheLatestGroupAndSettlesThePreviousOne() {
        let start = thread(
            "a",
            items: [
                ThreadItem(id: "g", kind: .activity(summary: "", steps: [step("s1", live: true)]), timestamp: referenceDate)
            ])
        let after = ThreadEventReducer.apply(event("a", sequence: 2, .stepAppended(step("s2", live: true))), to: start)
        #expect(after.items.count == 1)
        #expect(after.items[0].steps.map(\.isLive) == [false, true])
        if case .activity(let summary, _) = after.items[0].kind {
            #expect(summary == "Ran 2 commands")
        }
    }

    @Test func stepAfterAMessageStartsANewGroup() {
        let start = thread("a", items: [message])
        let after = ThreadEventReducer.apply(event("a", sequence: 2, .stepAppended(step("s1", .generation, live: true))), to: start)
        #expect(after.items.count == 2)
        #expect(after.items[1].steps.map(\.id) == ["s1"])
    }

    @Test func finishedRunSettlesLiveSteps() {
        let start = thread(
            "a",
            items: [
                ThreadItem(id: "g", kind: .activity(summary: "", steps: [step("s1", live: true)]), timestamp: referenceDate)
            ])
        let after = ThreadEventReducer.apply(event("a", sequence: 2, .runCompleted(summary: "Done")), to: start)
        #expect(after.items[0].steps.allSatisfy { !$0.isLive })
    }

    @Test func summaryFollowsToolSummary() {
        #expect(ThreadEventReducer.summary(for: [step("1")]) == "Ran a command")
        #expect(ThreadEventReducer.summary(for: [step("1"), step("2", .generation)]) == "Ran a command")
        #expect(ThreadEventReducer.summary(for: []) == "Thought")
    }
}
