import Foundation

/// Applies live events to one session's thread. Pure, so the mock host and the thread screen
/// share the same rules and tests can replay events deterministically.
enum ThreadEventReducer {
    static func apply(_ event: AgentEvent, to thread: SessionThread) -> SessionThread {
        guard event.sessionId == thread.sessionId else { return thread }
        var thread = thread

        switch event.kind {
        case .threadItemAppended(let item):
            // Replays after a reconnect are normal; item ids make them idempotent.
            guard !thread.items.contains(where: { $0.id == item.id }) else { return thread }
            thread.items.append(item)

        case .stepAppended(let step):
            thread.items = appending(step, to: thread.items, at: event.timestamp)

        case .runCompleted, .runFailed:
            thread.items = thread.items.map(settlingLiveSteps)
            settleShipRun(event.kind, in: &thread.items)
            thread.pendingInput = nil
            // What the agent never took is not delivered (the server says so per message too).
            thread.queuedSteers = []

        case .inputRequested(let summary):
            // The mock host's incremental form; the server sends `threadSynced` with the questions.
            if thread.pendingInput == nil {
                let text = SessionEventReducer.question(from: summary)
                thread.pendingInput = PendingInput(kind: .question, questions: [InputQuestion(id: "q-\(event.sequence)", text: text)])
            }

        case .inputResolved:
            thread.pendingInput = nil

        case .threadSynced(let sync):
            thread.items = sync.items
            if let context = sync.context { thread.context = context }
            if let usage = sync.usage { thread.usage = usage }
            if let limits = sync.limits { thread.limits = limits }
            thread.pendingInput = sync.pendingInput
            if let queued = sync.queuedSteers { thread.queuedSteers = queued }
            if let hidden = sync.hiddenCount { thread.hiddenCount = hidden }

        case .steerQueued(let steer):
            if !thread.queuedSteers.contains(where: { $0.id == steer.id }) { thread.queuedSteers.append(steer) }

        case .steerResolved(let id, _):
            // Applied: the transcript now has it as the person's message. Rejected: the sender's
            // screen keeps it, with the reason, to send again.
            thread.queuedSteers.removeAll { $0.id == id }

        case .sessionCreated, .statusChanged, .sessionSynced, .connectionChanged:
            break
        }
        return thread
    }

    private static func settleShipRun(_ event: AgentEvent.Kind, in items: inout [ThreadItem]) {
        guard
            let index = items.lastIndex(where: {
                if case .shipRequest = $0.kind { return true }
                return false
            }), case .shipRequest(.running) = items[index].kind
        else { return }

        if case .runFailed = event {
            items[index].kind = .shipRequest(.failed("The Ship run failed before a pull request was confirmed."))
        } else {
            items[index].kind = .shipRequest(.awaitingResult)
        }
    }

    /// Updates a step in place when the host re-sends it (progress), otherwise adds it to the
    /// latest activity group, or starts a new group after a message.
    private static func appending(_ step: AgentStep, to items: [ThreadItem], at timestamp: Date) -> [ThreadItem] {
        var items = items.map(settlingLiveSteps)

        if let index = items.firstIndex(where: { $0.steps.contains { $0.id == step.id } }),
            case .activity(_, var steps) = items[index].kind
        {
            steps = steps.map { $0.id == step.id ? step : $0 }
            items[index].kind = .activity(summary: summary(for: steps), steps: steps)
            return items
        }

        if let last = items.indices.last, case .activity(_, var steps) = items[last].kind {
            steps.append(step)
            items[last].kind = .activity(summary: summary(for: steps), steps: steps)
            return items
        }

        items.append(
            ThreadItem(id: "activity-\(step.id)", kind: .activity(summary: summary(for: [step]), steps: [step]), timestamp: timestamp)
        )
        return items
    }

    private static func settlingLiveSteps(_ item: ThreadItem) -> ThreadItem {
        guard case .activity(let summary, let steps) = item.kind, steps.contains(where: \.isLive) else { return item }
        var settled = item
        settled.kind = .activity(
            summary: summary,
            steps: steps.map { step in
                var done = step
                done.isLive = false
                done.progress = nil
                return done
            }
        )
        return settled
    }

    /// The group's one-line summary; see `ToolSummary`.
    static func summary(for steps: [AgentStep]) -> String {
        ToolSummary.label(for: steps)
    }
}

extension ThreadItem {
    /// Steps of an activity group; empty for every other kind.
    var steps: [AgentStep] {
        if case .activity(_, let steps) = kind { return steps }
        return []
    }
}
