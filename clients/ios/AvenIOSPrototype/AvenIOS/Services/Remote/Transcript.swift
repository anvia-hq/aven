import Foundation

/// One thread's transcript as the run stream builds it, plus whether a run is live.
///
/// `apply` must behave exactly like `applyEvent` / `isRunning` in the Aven repo's
/// `packages/protocol/src/events.ts`; `AvenIOSTests/TranscriptTests` replays the shared fixtures
/// (`packages/protocol/fixtures/reducer.json`) to check it.
struct Transcript: Equatable, Sendable {
    static let spawnAgentToolName = "spawn_agent"
    static let askUserToolName = "ask_user"
    static let requestSecretToolName = "request_secret"
    /// Tools that stop the run until the person answers.
    static let waitingToolNames: Set<String> = [askUserToolName, requestSecretToolName]
    static let subagentToolsKept = 50
    static let toolDidNotRun = "The call did not run: it ended without a result."

    var messages: [WireMessage] = []
    var running = false
    /// Token totals of the thread (snapshot totals plus every later `usage` turn).
    var totals: WireTokens = .zero
    /// How full the context is, from the latest model call that reported it.
    var context: WireContext?
    /// Plan limits of the thread's subscription backend; windows that reset are left out.
    var limits: [WirePlanLimit] = []
    /// Why the latest run failed, until the next one starts.
    var error: String?
    /// Messages sent into the run that the agent has not taken yet. Kept beside `messages`, as
    /// the web keeps them beside its reducer's state (decision 0098).
    var steers: [WireQueuedSteer] = []
    /// Earlier messages the snapshot left out (decision 0168); loaded page by page on request.
    var hidden = 0

    mutating func apply(_ event: WireRunEvent) {
        switch event {
        case .snapshot(let messages, let running, let usage, let error, let steers, let hidden):
            self.messages = messages
            self.steers = steers
            self.hidden = hidden
            self.running = running
            totals = usage?.totals ?? .zero
            context = usage?.context
            // A snapshot without limits keeps the ones already known (as the web does).
            if let incoming = usage?.limits { limits = incoming }
            self.error = error

        case .steer(let id, let prompt):
            steers.removeAll { $0.id == id }
            apply(.runStart(prompt: prompt))

        case .steerQueued(let steer):
            if !steers.contains(where: { $0.id == steer.id }) { steers.append(steer) }

        case .steerRejected(let id, _):
            steers.removeAll { $0.id == id }

        case .runStart(let prompt):
            running = true
            error = nil
            let n = messages.count
            messages.append(WireMessage(id: "m-\(n)", role: .user, parts: [.text(prompt)]))
            messages.append(WireMessage(id: "m-\(n + 1)", role: .assistant, parts: []))

        case .runResume:
            running = true
            error = nil

        case .text(let delta):
            appendDelta(delta, reasoning: false)

        case .reasoning(let delta):
            appendDelta(delta, reasoning: true)

        case .toolStart(let tool):
            changeLastAssistant { $0.append(.tool(tool)) }

        case .toolEnd(let id, let status, let output, let artifacts):
            changeLastAssistant { parts in
                for index in parts.indices {
                    if case .tool(let tool) = parts[index], tool.id == id {
                        var ended = Self.ended(tool, status: status, output: output)
                        // As `applyEvent` does: the images and videos the call showed.
                        if let artifacts { ended.artifacts = artifacts }
                        parts[index] = .tool(ended)
                    }
                }
            }

        case .subagent(let index, let subagentEvent):
            changeLastAssistant { parts in
                guard
                    let call = parts.lastIndex(where: { part in
                        if case .tool(let tool) = part { return tool.name == Self.spawnAgentToolName && tool.status == .running }
                        return false
                    }), case .tool(var tool) = parts[call]
                else { return }
                tool.subagents = tool.subagents?.map { subagent in
                    subagent.index == index ? Self.applying(subagentEvent, to: subagent) : subagent
                }
                parts[call] = .tool(tool)
            }

        case .usage(let turn, let context):
            guard messages.contains(where: { $0.role == .assistant }) else { return }
            totals = totals.adding(turn)
            if let context, context.usedTokens > 0 { self.context = context }

        case .limits(let incoming):
            // `mergeLimits`: an update for one window replaces that window only.
            let windows = Set(incoming.map(\.window))
            limits = limits.filter { !windows.contains($0.window) } + incoming

        case .done:
            running = false
            endRunningTools()

        case .error(let message):
            running = false
            error = message
            endRunningTools()

        case .unknown:
            break
        }
    }

    // MARK: - Derived state

    /// The `ask_user` or `request_secret` call the person can answer now. Mirrors
    /// `answerableQuestion` in packages/protocol/src/events.ts: no live run, no failure, and
    /// the last message is the assistant's with such a tool still `running`.
    var pendingQuestion: WireTool? {
        guard !running, error == nil,
            let last = messages.last, last.role == .assistant
        else { return nil }
        for part in last.parts.reversed() {
            if case .tool(let tool) = part, Self.waitingToolNames.contains(tool.name),
                tool.questions != nil, tool.status == .running
            {
                return tool
            }
        }
        return nil
    }

    // MARK: - Helpers

    private mutating func appendDelta(_ delta: String, reasoning: Bool) {
        changeLastAssistant { parts in
            switch (parts.last, reasoning) {
            case (.text(let existing)?, false):
                parts[parts.count - 1] = .text(existing + delta)
            case (.reasoning(let existing)?, true):
                parts[parts.count - 1] = .reasoning(existing + delta)
            default:
                // A blank delta opens nothing, as on the web: it would split the tool calls around it.
                guard !delta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                parts.append(reasoning ? .reasoning(delta) : .text(delta))
            }
        }
    }

    /// A run that ends closes every tool still running, except a question waiting on the person.
    private mutating func endRunningTools() {
        for messageIndex in messages.indices where messages[messageIndex].role == .assistant {
            for partIndex in messages[messageIndex].parts.indices {
                guard case .tool(let tool) = messages[messageIndex].parts[partIndex],
                    tool.status == .running, tool.questions == nil
                else { continue }
                messages[messageIndex].parts[partIndex] = .tool(Self.ended(tool, status: .error, output: Self.toolDidNotRun))
            }
        }
    }

    private static func ended(_ tool: WireTool, status: WireToolStatus, output: String?) -> WireTool {
        var ended = tool
        ended.status = status
        ended.output = output
        ended.subagents = tool.subagents?.map { subagent in
            var settled = subagent
            if settled.status == .running { settled.status = status }
            return settled
        }
        return ended
    }

    private static func applying(_ event: WireSubagentEvent, to subagent: WireSubagent) -> WireSubagent {
        var next = subagent
        switch event {
        case .toolStart(let tool):
            next.tools = Array((subagent.tools + [tool]).suffix(subagentToolsKept))
        case .toolEnd(let id, let status):
            next.tools = subagent.tools.map { tool in
                var updated = tool
                if tool.id == id { updated.status = status }
                return updated
            }
        case .end(let status, let output):
            next.status = status
            next.output = output
        case .unknown:
            break
        }
        return next
    }

    private mutating func changeLastAssistant(_ change: (inout [WirePart]) -> Void) {
        guard let index = messages.lastIndex(where: { $0.role == .assistant }) else { return }
        change(&messages[index].parts)
    }
}
