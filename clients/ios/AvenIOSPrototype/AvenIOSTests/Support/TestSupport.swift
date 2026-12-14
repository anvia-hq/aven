import Foundation

@testable import AvenIOS

/// Fixed clock so fixture timestamps are deterministic.
let referenceDate = Date(timeIntervalSince1970: 1_793_000_000)

func makeMock(_ scenario: MockScenario, keepsStreamOpen: Bool = false) -> MockAvenService {
    MockAvenService(scenario: scenario, latency: .zero, eventInterval: .zero, now: referenceDate, keepsStreamOpen: keepsStreamOpen)
}

func session(
    _ id: String,
    title: String? = nil,
    project: String = "aven-desktop",
    status: SessionStatus = .running,
    secondsAgo: TimeInterval = 0,
    pending: Int = 0,
    sequence: Int = 1,
    parent: String? = nil
) -> SessionSummary {
    SessionSummary(
        id: id,
        title: title ?? "Session \(id)",
        projectId: "p-\(project)",
        projectName: project,
        status: status,
        lastEventSummary: "latest",
        updatedAt: referenceDate.addingTimeInterval(-secondsAgo),
        pendingInputCount: pending,
        lastSequence: sequence,
        parentSessionId: parent
    )
}

func event(
    _ sessionId: String,
    sequence: Int,
    _ kind: AgentEvent.Kind,
    secondsAfter: TimeInterval = 1
) -> AgentEvent {
    AgentEvent(
        eventId: "e-\(sessionId)-\(sequence)",
        sequence: sequence,
        sessionId: sessionId,
        timestamp: referenceDate.addingTimeInterval(secondsAfter),
        kind: kind
    )
}

func step(_ id: String, _ kind: AgentStep.Kind = .tool, live: Bool = false, detail: String = "0.1s") -> AgentStep {
    AgentStep(
        id: id, kind: kind, label: "step \(id)", detail: detail, isLive: live, toolName: kind == .tool ? "exec_command" : nil)
}

func thread(_ sessionId: String, items: [ThreadItem]) -> SessionThread {
    SessionThread(
        sessionId: sessionId,
        items: items,
        environment: ThreadEnvironment(hostName: "Mac", isHostOnline: true, projectName: "aven-desktop", repository: nil, branch: nil),
        context: ContextUsage(usedTokens: 1, windowTokens: 10),
        usage: TokenUsage(input: 0, output: 0, cacheRead: 0, cacheWrite: 0, uncached: 0),
        limits: [],
        backgroundTasks: [],
        modelLabel: nil
    )
}
