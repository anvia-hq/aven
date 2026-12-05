import Foundation
import Testing

@testable import AvenIOS

/// Replays Aven's shared reducer fixtures (`packages/protocol/fixtures/reducer.json` in the Aven
/// repo, copied here as `reducer-fixtures.json`). The TypeScript reducer passes the same cases, so
/// this keeps the two in step. Refresh the copy when the Aven repo changes it.
@Suite("Transcript (Aven reducer fixtures)")
struct TranscriptTests {
    struct Fixture: Decodable, CustomTestStringConvertible {
        struct Expected: Decodable {
            var messages: [WireMessage]
            var running: Bool
        }

        var name: String
        var events: [WireRunEvent]
        var expected: Expected

        var testDescription: String { name }
    }

    private final class BundleToken {}

    static let fixtures: [Fixture] = {
        guard let url = Bundle(for: BundleToken.self).url(forResource: "reducer-fixtures", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let fixtures = try? JSONDecoder().decode([Fixture].self, from: data)
        else { return [] }
        return fixtures
    }()

    @Test func fixturesAreBundled() {
        #expect(Self.fixtures.count >= 10)
    }

    @Test(arguments: TranscriptTests.fixtures)
    func matchesAvenReducer(_ fixture: Fixture) {
        var transcript = Transcript()
        for event in fixture.events { transcript.apply(event) }
        #expect(transcript.messages == fixture.expected.messages)
        #expect(transcript.running == fixture.expected.running)
    }

    @Test func doneClosesRunningToolsButKeepsAQuestionOpen() {
        var transcript = Transcript()
        transcript.apply(.runStart(prompt: "go"))
        transcript.apply(.toolStart(WireTool(id: "t1", name: "bash", target: "ls", status: .running)))
        transcript.apply(.toolStart(askUser(id: "q1")))
        transcript.apply(.done)

        let parts = transcript.messages.last?.parts ?? []
        guard case .tool(let bash) = parts[0], case .tool(let ask) = parts[1] else {
            Issue.record("expected two tool parts")
            return
        }
        #expect(bash.status == .error)
        #expect(bash.output == Transcript.toolDidNotRun)
        #expect(ask.status == .running)
        #expect(transcript.pendingQuestion?.id == "q1")
    }

    @Test func answeredQuestionResumesTheRun() {
        var transcript = Transcript()
        transcript.apply(.runStart(prompt: "go"))
        transcript.apply(.toolStart(askUser(id: "q1")))
        transcript.apply(.done)
        transcript.apply(.runResume)
        #expect(transcript.running)
        #expect(transcript.pendingQuestion == nil)
        transcript.apply(.toolEnd(id: "q1", status: .done, output: #"{"answers":[{"questionId":"db","value":"Postgres"}]}"#))
        transcript.apply(.text(delta: "Using Postgres."))
        transcript.apply(.done)
        #expect(transcript.pendingQuestion == nil)
        #expect(!transcript.running)
    }

    @Test func usageAddsTurnsAndKeepsTheLatestContext() {
        var transcript = Transcript()
        transcript.apply(.runStart(prompt: "go"))
        let turn = WireTokens(inputTokens: 100, outputTokens: 10, cacheWriteTokens: 20, cacheReadTokens: 50)
        transcript.apply(.usage(turn: turn, context: WireContext(usedTokens: 1_000, contextWindow: 200_000)))
        transcript.apply(.usage(turn: turn, context: nil))
        #expect(transcript.totals.inputTokens == 200)
        #expect(transcript.totals.outputTokens == 20)
        #expect(transcript.context?.usedTokens == 1_000)
    }

    @Test func limitsMergeByWindowAndSurviveASnapshotWithoutThem() {
        var transcript = Transcript()
        let fiveHour = WirePlanLimit(window: "five_hour", status: "allowed", percent: 10, resetsAt: nil)
        let sevenDay = WirePlanLimit(window: "seven_day", status: "allowed", percent: 40, resetsAt: nil)
        transcript.apply(.limits([fiveHour, sevenDay]))
        var later = fiveHour
        later.percent = 55
        transcript.apply(.limits([later]))
        #expect(transcript.limits.map(\.percent) == [40, 55])

        transcript.apply(.snapshot(messages: [], running: false, usage: WireUsage(totals: .zero, context: nil, limits: nil), error: nil))
        #expect(transcript.limits.count == 2)
    }

    @Test func runResumeClearsTheLastError() {
        var transcript = Transcript()
        transcript.apply(.runStart(prompt: "go"))
        transcript.apply(.error(message: "boom"))
        transcript.apply(.runResume)
        #expect(transcript.error == nil)
    }

    @Test func errorEndsTheRunAndIsKeptUntilTheNextOne() {
        var transcript = Transcript()
        transcript.apply(.runStart(prompt: "go"))
        transcript.apply(.error(message: "Provider rejected the key"))
        #expect(!transcript.running)
        #expect(transcript.error == "Provider rejected the key")
        transcript.apply(.runStart(prompt: "again"))
        #expect(transcript.error == nil)
    }

    @Test func unknownEventAndPartTypesDecode() throws {
        let event = try JSONDecoder().decode(WireRunEvent.self, from: Data(#"{"type":"sandbox_status","state":"ready"}"#.utf8))
        #expect(event == .unknown)
        let message = try JSONDecoder().decode(
            WireMessage.self,
            from: Data(#"{"id":"m-1","role":"assistant","parts":[{"type":"image","name":"a.png"},{"type":"text","text":"hi"}]}"#.utf8)
        )
        #expect(message.parts == [.unknown("image"), .text("hi")])
    }

    private func askUser(id: String) -> WireTool {
        WireTool(
            id: id, name: "ask_user", target: "", status: .running,
            questions: [
                WireQuestion(
                    id: "db", text: "Which database?", choices: [WireChoice(label: "Postgres", value: "Postgres")], allowCustom: true)
            ]
        )
    }
}

@Suite("Server-sent events")
struct ServerSentEventTests {
    @Test func parsesDataAndSkipsPings() {
        var parser = ServerSentEventParser()
        var splitter = LineSplitter()
        let stream = "event: ping\ndata: {}\n\n: comment\ndata: {\"type\":\"done\"}\r\n\r\ndata: a\ndata: b\n\n"
        var payloads: [String] = []
        for byte in Array(stream.utf8) {
            if let line = splitter.feed(byte: byte), let payload = parser.feed(line: line) {
                payloads.append(payload)
            }
        }
        #expect(payloads == [#"{"type":"done"}"#, "a\nb"])
    }

    @Test func normalizesServerAddresses() throws {
        #expect(try AvenAPIClient.normalize(server: "localhost:8000").absoluteString == "http://localhost:8000")
        #expect(try AvenAPIClient.normalize(server: "aven.example.com/").absoluteString == "https://aven.example.com/api")
        #expect(try AvenAPIClient.normalize(server: "https://aven.example.com:8443").absoluteString == "https://aven.example.com:8443")
        #expect(throws: AvenAPIError.invalidServer) { try AvenAPIClient.normalize(server: "  ") }
    }
}
