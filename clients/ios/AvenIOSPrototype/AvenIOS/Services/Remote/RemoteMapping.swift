import Foundation

/// Turns Aven's wire shapes (threads, transcripts) into this app's read models. Pure, so the
/// rules are unit-tested without a server.
enum RemoteMapping {
    // MARK: - Session summaries

    /// A thread row as a session. With a `transcript` (from the thread's detail or its live
    /// stream) the status and live details come from it; without, from the row alone.
    /// `viewerId` is the signed-in user; when either side is unknown the thread counts as theirs
    /// and the server has the last word.
    static func summary(
        thread: WireThread,
        projectName: String?,
        transcript: Transcript? = nil,
        updatedAt: Date? = nil,
        viewerId: String? = nil
    ) -> SessionSummary {
        let status = transcript.map(status(of:)) ?? status(of: thread)
        let pending = transcript?.pendingQuestion.flatMap(pendingInput(from:))
        let question = pending?.summary
        let steps = transcript.map(recentSteps(of:)) ?? []
        let pullRequest = thread.pullRequests.first
        let updated = updatedAt ?? date(thread.updatedAt) ?? .now

        return SessionSummary(
            id: thread.id,
            title: thread.title,
            projectId: thread.projectId,
            projectName: projectName ?? "Project",
            status: status,
            lastEventSummary: lastEventSummary(
                status: status, thread: thread, transcript: transcript, question: question, kind: pending?.kind),
            updatedAt: updated,
            pendingInputCount: status == .needsInput ? 1 : 0,
            lastSequence: 0,
            runStartedAt: status == .running ? updated : nil,
            modelName: thread.modelId,
            reasoningEffort: thread.reasoningEffort,
            tokenCount: transcript.flatMap {
                $0.totals.inputTokens + $0.totals.outputTokens > 0 ? $0.totals.inputTokens + $0.totals.outputTokens : nil
            },
            recentSteps: steps,
            pendingQuestion: status == .needsInput ? (question ?? "The agent is waiting for your answer.") : nil,
            pendingKind: pending?.kind ?? .question,
            branch: pullRequest?.branch ?? (thread.lastRunBy == nil ? nil : threadBranch(thread.id)),
            pullRequest: pullRequest.flatMap { pr in
                URL(string: pr.url).map { PullRequestRef(number: pr.number, url: $0, state: pr.state.flatMap(PullRequestRef.State.init)) }
            },
            parentSessionId: thread.parentThreadId,
            state: thread.state.flatMap(ThreadState.init) ?? .open,
            creatorName: thread.createdByName,
            isCreatedByViewer: viewerId == nil || thread.createdBy == nil || thread.createdBy == viewerId,
            pinnedAt: thread.pinnedAt.flatMap(date)
        )
    }

    /// The steering events the thread screen shows: queued, then taken or refused.
    static func steerEvent(_ event: WireRunEvent) -> AgentEvent.Kind? {
        switch event {
        case .steerQueued(let steer): .steerQueued(QueuedSteer(id: steer.id, text: steer.prompt))
        case .steer(let id?, _): .steerResolved(id: id, .applied)
        case .steerRejected(let id, let reason): .steerResolved(id: id, .rejected(reason))
        default: nil
        }
    }

    static func status(of thread: WireThread) -> SessionStatus {
        if thread.running { return .running }
        if thread.awaitingAnswer { return .needsInput }
        if thread.lastError != nil { return .failed }
        if thread.lastRunBy == nil { return .notStarted }
        return .idle
    }

    static func status(of transcript: Transcript) -> SessionStatus {
        if transcript.running { return .running }
        if transcript.pendingQuestion != nil { return .needsInput }
        if transcript.error != nil { return .failed }
        if transcript.messages.isEmpty { return .notStarted }
        return .idle
    }

    private static func lastEventSummary(
        status: SessionStatus, thread: WireThread, transcript: Transcript?, question: String?, kind: PendingInput.Kind?
    ) -> String {
        switch status {
        case .needsInput:
            return kind == .secret ? "Needs a secret: \(question ?? "")" : "Asks: \(question ?? "a question")"
        case .running:
            return transcript.flatMap { recentSteps(of: $0).last?.label } ?? "Working"
        case .failed:
            return oneLine(transcript?.error ?? thread.lastError ?? "The run failed", max: 120)
        case .notStarted:
            return "Not started yet"
        case .idle:
            if let text = transcript.flatMap(lastAssistantText) { return oneLine(text, max: 120) }
            return "Done"
        }
    }

    private static func lastAssistantText(_ transcript: Transcript) -> String? {
        for message in transcript.messages.reversed() where message.role == .assistant {
            for part in message.parts.reversed() {
                if case .text(let text) = part, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
            }
        }
        return nil
    }

    /// The latest steps of the last assistant message, oldest first.
    static func recentSteps(of transcript: Transcript) -> [AgentStep] {
        guard let last = transcript.messages.last(where: { $0.role == .assistant }) else { return [] }
        let steps = last.parts.enumerated().compactMap { index, part in step(from: part, id: "\(last.id)-\(index)") }
        return Array(steps.suffix(AgentStep.visibleLimit))
    }

    // MARK: - Thread items

    /// The transcript as thread items, oldest first. Ids are stable across re-maps (message id +
    /// part index), so SwiftUI keeps rows in place while text streams in.
    static func items(from transcript: Transcript, at date: Date) -> [ThreadItem] {
        var items: [ThreadItem] = []

        for message in transcript.messages {
            switch message.role {
            case .user:
                let text = message.parts.compactMap { part -> String? in
                    if case .text(let text) = part { return text }
                    return nil
                }.joined(separator: "\n\n")
                items.append(ThreadItem(id: "\(message.id)-user", kind: .userMessage(text), timestamp: date))

            case .assistant:
                var group: [AgentStep] = []
                var groupId: String?

                func closeGroup() {
                    if let groupId, !group.isEmpty {
                        items.append(
                            ThreadItem(
                                id: groupId,
                                kind: .activity(summary: ThreadEventReducer.summary(for: group), steps: group),
                                timestamp: date
                            ))
                    }
                    group = []
                    groupId = nil
                }

                for (index, part) in message.parts.enumerated() {
                    let id = "\(message.id)-\(index)"
                    switch part {
                    case .text(let text):
                        closeGroup()
                        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                        items.append(ThreadItem(id: id, kind: .agentMessage(text), timestamp: date))

                    case .tool(let tool) where tool.name == Transcript.askUserToolName:
                        closeGroup()
                        items.append(ThreadItem(id: id, kind: .question(questionText(tool)), timestamp: date))
                        let answers = answerValues(tool)
                        if !answers.isEmpty {
                            items.append(
                                ThreadItem(id: "\(id)-answer", kind: .userMessage(answers.joined(separator: "\n")), timestamp: date))
                        }

                    case .tool(let tool) where tool.name == Transcript.requestSecretToolName:
                        closeGroup()
                        items.append(ThreadItem(id: id, kind: .question(questionText(tool)), timestamp: date))
                        // Secret values never come back; the output only says where they went.
                        if tool.status != .running {
                            let names = (tool.questions ?? []).map(\.id).joined(separator: ", ")
                            let note = tool.status == .done ? "Secret saved: \(names)" : "Secret not provided"
                            items.append(ThreadItem(id: "\(id)-answer", kind: .meta(note), timestamp: date))
                        }

                    case .tool, .reasoning:
                        guard let step = step(from: part, id: id) else { continue }
                        if groupId == nil { groupId = "activity-\(id)" }
                        group.append(step)
                        // What a call showed goes right after it, outside the collapsed group.
                        if case .tool(let tool) = part, let shown = tool.artifacts, !shown.isEmpty {
                            closeGroup()
                            let artifacts = shown.map { Artifact(name: $0.name, mediaType: $0.mediaType, caption: $0.caption) }
                            items.append(ThreadItem(id: "\(id)-artifacts", kind: .artifacts(artifacts), timestamp: date))
                        }

                    case .unknown:
                        continue
                    }
                }
                closeGroup()
            }
        }

        if let error = transcript.error, !transcript.running {
            items.append(
                ThreadItem(
                    id: "error-\(transcript.messages.count)", kind: .failure(oneLine(error, max: 200)), timestamp: date))
        }
        return items
    }

    private static func step(from part: WirePart, id: String) -> AgentStep? {
        switch part {
        case .tool(let tool) where !Transcript.waitingToolNames.contains(tool.name):
            let detail: String =
                switch tool.status {
                case .running: "running"
                case .done: "done"
                case .error: "failed"
                }
            // The label stays the tool name so the list never shows a raw command or path
            // (PRD §11); the target is kept apart for the transcript.
            let target = oneLine(tool.target, max: 200)
            return AgentStep(
                id: id,
                kind: .tool,
                label: tool.name,
                detail: detail,
                isLive: tool.status == .running,
                target: target.isEmpty ? nil : target,
                toolName: tool.name
            )
        case .reasoning:
            return AgentStep(id: id, kind: .generation, label: "Thinking", detail: "", isLive: false)
        default:
            return nil
        }
    }

    // MARK: - Questions and secrets

    /// The agent's question or secret request as the app's model.
    static func pendingInput(from tool: WireTool) -> PendingInput? {
        guard let questions = tool.questions, !questions.isEmpty else { return nil }
        let kind: PendingInput.Kind = tool.name == Transcript.requestSecretToolName ? .secret : .question
        return PendingInput(
            kind: kind,
            questions: questions.map { question in
                let choices = (question.choices ?? []).map { InputQuestion.Choice(label: $0.label, value: $0.value) }
                return InputQuestion(
                    id: question.id,
                    text: question.text,
                    choices: choices,
                    allowsCustom: choices.isEmpty || question.allowCustom == true
                )
            })
    }

    /// The question as a thread item: its text, and its choices when it has any.
    static func questionText(_ tool: WireTool) -> String {
        let questions = tool.questions ?? []
        if tool.name == Transcript.requestSecretToolName {
            return (["The agent needs a secret:"] + questions.map { "\($0.id): \($0.text)" }).joined(separator: "\n")
        }
        if questions.count == 1, let only = questions.first {
            return only.text + choicesLine(only)
        }
        return questions.enumerated()
            .map { index, question in "\(index + 1). \(question.text)\(choicesLine(question))" }
            .joined(separator: "\n")
    }

    private static func choicesLine(_ question: WireQuestion) -> String {
        guard let choices = question.choices, !choices.isEmpty else { return "" }
        return "\nOptions: " + choices.map(\.label).joined(separator: " · ")
    }

    /// The answers recorded on an answered `ask_user` call (`{"answers":[{questionId, value}]}`).
    static func answerValues(_ tool: WireTool) -> [String] {
        struct Output: Decodable { var answers: [WireAnswer] }
        guard tool.status != .running, let output = tool.output,
            let decoded = try? JSONDecoder().decode(Output.self, from: Data(output.utf8))
        else { return [] }
        return decoded.answers.map(\.value)
    }

    /// The request body for a resolution; `nil` for a decline, which has its own endpoint.
    static func answerBody(for resolution: InputResolution) -> WireAnswerBody? {
        switch resolution {
        case .answers(let answers, let scope):
            return WireAnswerBody(
                answers: answers.map { WireAnswer(questionId: $0.questionId, value: $0.value) },
                secretScope: scope.rawValue,
                skipSecrets: nil
            )
        case .skipSecrets(let ids):
            // The server needs a non-empty value per question; with `skipSecrets` it stores none.
            return WireAnswerBody(answers: ids.map { WireAnswer(questionId: $0, value: "skip") }, secretScope: nil, skipSecrets: true)
        case .decline:
            return nil
        }
    }

    // MARK: - Runners and limits

    static func runner(_ runtime: WireRuntime, now: Date) -> Runner {
        Runner(
            id: runtime.id,
            name: runtime.name,
            isOnline: runtime.online,
            isCloud: runtime.isCloud,
            // Kept when stale: Settings shows it dimmed; the header uses only current load.
            metrics: runtime.online ? runtime.stats.map(load) : nil,
            lastSeenAt: runtime.lastSeenAt.flatMap(date),
            metricsReportedAt: runtime.online ? runtime.stats?.reportedAt.flatMap(date) : nil
        )
    }

    /// Load as fractions; a reading older than a minute is stale (as on the web) and dropped.
    static func metrics(_ stats: WireRuntimeStats, now: Date) -> HostMetrics? {
        if let reported = stats.reportedAt.flatMap(date), now.timeIntervalSince(reported) > Runner.staleAfter { return nil }
        return load(stats)
    }

    /// Load as fractions, however old.
    static func load(_ stats: WireRuntimeStats) -> HostMetrics {
        func fraction(_ used: Double, _ total: Double) -> Double { total > 0 ? min(1, max(0, used / total)) : 0 }
        return HostMetrics(
            cpu: min(1, max(0, (stats.cpuPercent ?? 0) / 100)),
            memory: fraction(stats.memoryUsedBytes, stats.memoryTotalBytes),
            disk: fraction(stats.diskUsedBytes, stats.diskTotalBytes)
        )
    }

    /// A pull request's CI summary; one with an unknown state or address is left out.
    static func pullRequestChecks(_ wire: WirePullRequestCheck) -> PullRequestChecks? {
        guard let url = URL(string: wire.url), let state = PullRequestRef.State(rawValue: wire.state) else { return nil }
        return PullRequestChecks(
            number: wire.number, url: url, title: wire.title, state: state,
            checksState: PullRequestChecks.ChecksState(rawValue: wire.checksState) ?? .none, failing: wire.failing ?? [])
    }

    static func limits(_ limits: [WirePlanLimit], now: Date) -> [UsageLimit] {
        limits.map { limit in
            let name =
                switch limit.window {
                case "five_hour": "5-hour"
                case "seven_day": "Weekly"
                default: limit.window
                }
            var resets = limit.status == "rejected" ? "Limit reached" : ""
            if let at = limit.resetsAt {
                let date = Date(timeIntervalSince1970: at / 1000)
                let text = "resets \(date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))"
                resets = resets.isEmpty ? text : "\(resets) · \(text)"
            }
            return UsageLimit(id: limit.window, name: name, used: min(1, max(0, limit.percent / 100)), resetsIn: resets)
        }
    }

    static func backgroundTask(_ process: WireProcess, now: Date) -> BackgroundTask {
        let started = date(process.startedAt)
        let ended = process.endedAt.flatMap(date)
        let state: BackgroundTask.State =
            switch process.status {
            case "running": .running
            case "stopped": .stopped
            default: .exited(code: process.exitCode ?? 0)
            }
        let detail: String
        if case .running = state, let started {
            detail = "Started \(started.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))"
        } else if let ended {
            detail = ended.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        } else {
            detail = ""
        }
        return BackgroundTask(id: process.id, command: process.command, state: state, detail: detail)
    }

    /// Aven names a thread's branch after its id (`threadBranch` in packages/protocol).
    static func threadBranch(_ threadId: String) -> String {
        "aven/\(threadId.prefix(8))"
    }

    // MARK: - Usage

    static func context(_ transcript: Transcript) -> ContextUsage? {
        transcript.context.map { ContextUsage(usedTokens: $0.usedTokens, windowTokens: $0.contextWindow) }
    }

    static func usage(_ tokens: WireTokens) -> TokenUsage {
        TokenUsage(
            input: tokens.inputTokens,
            output: tokens.outputTokens,
            cacheRead: tokens.cacheReadTokens,
            cacheWrite: tokens.cacheWriteTokens,
            uncached: max(0, tokens.inputTokens - tokens.cacheReadTokens - tokens.cacheWriteTokens)
        )
    }

    // MARK: - Helpers

    static func date(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? (try? Date.ISO8601FormatStyle().parse(text))
    }

    static func oneLine(_ text: String, max: Int) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > max ? String(line.prefix(max - 1)) + "…" : line
    }
}
