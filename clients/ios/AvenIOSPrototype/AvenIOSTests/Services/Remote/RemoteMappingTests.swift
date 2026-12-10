import Foundation
import Testing

@testable import AvenIOS

@Suite("RemoteMapping")
struct RemoteMappingTests {
    @Test func threadRowStatus() throws {
        #expect(RemoteMapping.status(of: try row(running: true)) == .running)
        #expect(RemoteMapping.status(of: try row(awaitingAnswer: true)) == .needsInput)
        #expect(RemoteMapping.status(of: try row(lastError: "boom")) == .failed)
        #expect(RemoteMapping.status(of: try row(lastRunBy: nil)) == .notStarted)
        #expect(RemoteMapping.status(of: try row()) == .idle)
    }

    @Test func summaryUsesTheTranscriptForQuestionAndSteps() throws {
        let transcript = Transcript(messages: [
            WireMessage(id: "m-0", role: .user, parts: [.text("Add a rate limiter")]),
            WireMessage(
                id: "m-1", role: .assistant,
                parts: [
                    .tool(WireTool(id: "t1", name: "read", target: "src/app.ts", status: .done)),
                    .tool(askUser()),
                ]),
        ])
        let summary = RemoteMapping.summary(thread: try row(awaitingAnswer: true), projectName: "api", transcript: transcript)
        #expect(summary.status == .needsInput)
        #expect(summary.pendingInputCount == 1)
        #expect(summary.pendingQuestion?.hasPrefix("Which store?") == true)
        #expect(summary.lastEventSummary.hasPrefix("Asks: Which store?"))
        // The list-safe label is the tool name; the path stays in `target` (PRD §11).
        #expect(summary.recentSteps.map(\.label) == ["read"])
        #expect(summary.recentSteps.map(\.target) == ["src/app.ts"])
        #expect(summary.projectName == "api")
        #expect(summary.branch == "aven/limiter")
        #expect(summary.pullRequest?.number == 12)
        #expect(summary.pullRequest?.state == .open)
    }

    @Test func itemsGroupToolsAndPairQuestionsWithAnswers() {
        var answered = askUser()
        answered.status = .done
        answered.output = #"{"answers":[{"questionId":"store","value":"Redis"}]}"#
        let transcript = Transcript(messages: [
            WireMessage(id: "m-0", role: .user, parts: [.text("Add a rate limiter")]),
            WireMessage(
                id: "m-1", role: .assistant,
                parts: [
                    .text("Looking around."),
                    .reasoning("thinking"),
                    .tool(WireTool(id: "t1", name: "read", target: "a.ts", status: .done)),
                    .tool(WireTool(id: "t2", name: "bash", target: "bun test", status: .error)),
                    .tool(answered),
                    .text("Using Redis."),
                ]),
        ])

        let items = RemoteMapping.items(from: transcript, at: referenceDate)
        #expect(items.map(\.id) == ["m-0-user", "m-1-0", "activity-m-1-1", "m-1-4", "m-1-4-answer", "m-1-5"])
        #expect(items[2].steps.map(\.kind) == [.generation, .tool, .tool])
        #expect(items[2].steps.last?.detail == "failed")
        #expect(items[4].kind == .userMessage("Redis"))
        #expect(items[5].kind == .agentMessage("Using Redis."))
    }

    @Test func failedRunEndsWithAMetaLine() {
        var transcript = Transcript()
        transcript.apply(.runStart(prompt: "go"))
        transcript.apply(.error(message: "No provider"))
        let items = RemoteMapping.items(from: transcript, at: referenceDate)
        #expect(items.last?.kind == .failure("No provider"))
    }

    @Test func questionsBecomePendingInput() throws {
        let pending = try #require(RemoteMapping.pendingInput(from: askUser()))
        #expect(pending.kind == .question)
        #expect(pending.questions.first?.choices.map(\.label) == ["Redis", "Memory"])
        #expect(pending.questions.first?.allowsCustom == false)

        var secret = askUser()
        secret.name = "request_secret"
        secret.questions = [WireQuestion(id: "TOKEN", text: "Deploy token")]
        #expect(RemoteMapping.pendingInput(from: secret)?.kind == .secret)
        #expect(RemoteMapping.pendingInput(from: secret)?.questions.first?.acceptsFreeText == true)
    }

    @Test func secretRequestWaitsAndNeverShowsTheValue() {
        var transcript = Transcript()
        transcript.apply(.runStart(prompt: "deploy"))
        var secret = WireTool(
            id: "s1", name: "request_secret", target: "", status: .running, questions: [WireQuestion(id: "TOKEN", text: "Deploy token")])
        transcript.apply(.toolStart(secret))
        transcript.apply(.done)
        #expect(RemoteMapping.status(of: transcript) == .needsInput)

        transcript.apply(.runResume)
        transcript.apply(.toolEnd(id: "s1", status: .done, output: #"{"answers":[{"questionId":"TOKEN","value":"stored as TOKEN"}]}"#))
        secret.status = .done
        let items = RemoteMapping.items(from: transcript, at: referenceDate)
        #expect(items.contains { $0.kind == .meta("Secret saved: TOKEN") })
        #expect(RemoteMapping.status(of: transcript) == .running)
    }

    @Test func limitsAndStaleStats() {
        let limits = RemoteMapping.limits(
            [WirePlanLimit(window: "five_hour", status: "allowed", percent: 78, resetsAt: nil)], now: referenceDate)
        #expect(limits.first?.name == "5-hour")
        #expect(limits.first?.used == 0.78)

        let stale = WireRuntimeStats(
            cores: 4, cpuPercent: 10, memoryUsedBytes: 1, memoryTotalBytes: 2, diskUsedBytes: 1, diskTotalBytes: 2,
            reportedAt: "2026-11-30T10:00:00Z")
        #expect(RemoteMapping.metrics(stale, now: RemoteMapping.date("2026-11-30T10:05:00Z")!) == nil)
        #expect(RemoteMapping.metrics(stale, now: RemoteMapping.date("2026-11-30T10:00:30Z")!)?.memory == 0.5)
    }

    @Test func parsesServerDates() {
        #expect(RemoteMapping.date("2026-11-30T10:00:00.123Z") != nil)
        #expect(RemoteMapping.date("2026-11-30T10:00:00Z") != nil)
    }

    // MARK: - Helpers

    private func askUser() -> WireTool {
        WireTool(
            id: "q1", name: "ask_user", target: "", status: .running,
            questions: [
                WireQuestion(
                    id: "store", text: "Which store?",
                    choices: [
                        WireChoice(label: "Redis", value: "Redis"), WireChoice(label: "Memory", value: "Memory"),
                    ])
            ]
        )
    }

    @Test func modelEffortComesFromTheRow() throws {
        var row = try row()
        row.modelId = "sonnet-5.5"
        row.reasoningEffort = "high"
        let summary = RemoteMapping.summary(thread: row, projectName: "api")
        #expect(summary.modelName == "sonnet-5.5")
        #expect(summary.reasoningEffort == "high")
    }

    @Test func pinsComeFromTheRow() throws {
        var pinned = try row()
        pinned.pinnedAt = "2026-11-30T09:00:00.000Z"
        #expect(RemoteMapping.summary(thread: pinned, projectName: "api").pinnedAt == RemoteMapping.date("2026-11-30T09:00:00.000Z"))
        #expect(RemoteMapping.summary(thread: try row(), projectName: "api").pinnedAt == nil)
    }

    @Test func creatorIsTheViewerUnlessBothSidesSayOtherwise() throws {
        var theirs = try row()
        theirs.createdBy = "u-sam"
        theirs.createdByName = "Sam Rivera"

        let other = RemoteMapping.summary(thread: theirs, projectName: "api", viewerId: "u-me")
        #expect(!other.isCreatedByViewer)
        #expect(other.creatorName == "Sam Rivera")
        #expect(RemoteMapping.summary(thread: theirs, projectName: "api", viewerId: "u-sam").isCreatedByViewer)
        // Unknown viewer or creator: the server decides.
        #expect(RemoteMapping.summary(thread: theirs, projectName: "api").isCreatedByViewer)
        #expect(RemoteMapping.summary(thread: try row(), projectName: "api", viewerId: "u-me").isCreatedByViewer)
    }
}

/// A `GET /threads` row as the server sends it.
func row(
    id: String = "t-1",
    running: Bool = false,
    awaitingAnswer: Bool = false,
    lastError: String? = nil,
    lastRunBy: String? = "u-1",
    state: String = "open"
) throws -> WireThread {
    var json: [String: Any] = [
        "id": id, "projectId": "p-1", "title": "Add a rate limiter", "running": running,
        "awaitingAnswer": awaitingAnswer, "state": state, "updatedAt": "2026-11-30T10:00:00.000Z",
        "pullRequests": [["number": 12, "url": "https://github.com/o/r/pull/12", "branch": "aven/limiter", "title": "x", "state": "open"]],
    ]
    if let lastError { json["lastError"] = lastError }
    if let lastRunBy { json["lastRunBy"] = lastRunBy }
    return try JSONDecoder().decode(WireThread.self, from: JSONSerialization.data(withJSONObject: json))
}
