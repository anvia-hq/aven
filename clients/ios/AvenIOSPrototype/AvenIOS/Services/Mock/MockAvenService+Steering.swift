import Foundation

/// Messages, Stop and new threads on the mock server. A message to a thread that is not running
/// starts a run; one sent while the agent works is queued, then taken at the agent's next step
/// (Aven decision 0098). A message containing "refuse" is refused, to show that state. Stop ends
/// the run and says what was never taken.
extension MockAvenService {
    nonisolated var supportsPhotoMessages: Bool { true }

    func simulateLatency() async throws {
        guard latency > .zero else { return }
        try await Task.sleep(for: latency)
    }

    func send(_ text: String, steerId: String, sessionId: String) async throws -> Bool {
        let session = try await reachableSession(sessionId)
        return try await sendMessage(text, steerId: steerId, session: session, photos: [])
    }

    func sendPhotoMessage(
        _ text: String, photos: [ThreadPhoto], steerId: String, sessionId: String, model: ThreadModelSelection?
    ) async throws -> Bool {
        let session = try await reachableSession(sessionId)
        try failFirstMessageIfRequested(session)
        if session.status != .running, model?.model.id == "codex" {
            throw AvenError(
                code: "mock_model_rejects_photo", message: "This model doesn’t accept photos. Choose another model.", recoverable: false)
        }
        let steered = try await sendMessage(text, steerId: steerId, session: session, photos: photos.map(\.reference))
        if !steered { confirmRunModel(model, sessionId: sessionId) }
        return steered
    }

    private func sendMessage(
        _ text: String, steerId: String, session: SessionSummary, photos: [ThreadPhotoReference]
    ) async throws -> Bool {
        let sessionId = session.id
        if session.status == .needsInput {
            throw AvenError(code: "conflict", message: "The agent is waiting for an answer first.", recoverable: false)
        }
        guard session.status == .running else {
            guard session.isCreatedByViewer else { throw AvenError.notThreadCreator }
            if session.status == .idle, failsNextFollowUp {
                failsNextFollowUp = false
                try await Task.sleep(for: .seconds(4))
                throw AvenError(code: "mock_follow_up", message: "Couldn’t send the message.", recoverable: true)
            }
            // As on the server, the run starts after the request is answered.
            let delay = eventInterval / 2
            Task {
                try? await Task.sleep(for: delay)
                self.startRun(text, sessionId: sessionId, photos: photos)
            }
            return false
        }
        emit(sessionId, .steerQueued(QueuedSteer(id: steerId, text: text, photos: photos)))
        let delay = eventInterval
        Task {
            try? await Task.sleep(for: delay)
            self.settleSteer(steerId, text: text, sessionId: sessionId)
        }
        return true
    }

    func stopRun(sessionId: String) async throws {
        let session = try await reachableSession(sessionId)
        guard session.status == .running else { return }
        stopShipIfRunning(sessionId)
        for steer in queuedSteers(of: sessionId) {
            emit(sessionId, .steerResolved(id: steer.id, .rejected("Not delivered: the run was stopped.")))
        }
        emit(
            sessionId,
            .threadItemAppended(
                ThreadItem(
                    id: "stop-\(sessionId)-\(Int(Date.now.timeIntervalSince1970))", kind: .meta("You stopped the run"), timestamp: .now)))
        emit(sessionId, .runCompleted(summary: "Stopped"))
    }

    func projects() async throws -> [ProjectRef] {
        _ = try await runners()
        return availableProjects
    }

    func createThread(projectId: String, runnerId: String?, title: String) async throws -> SessionSummary {
        let runners = try await runners()
        guard let project = availableProjects.first(where: { $0.id == projectId }) else {
            throw AvenError(code: "invalid_project", message: "This project isn't in your organization anymore.", recoverable: false)
        }
        let runner = runners.first { $0.id == (runnerId ?? project.runnerId) }
        let session = SessionSummary(
            id: "s-new-\(UUID().uuidString.prefix(8).lowercased())", title: title, projectId: project.id, projectName: project.name,
            status: .notStarted, lastEventSummary: "Not started yet", updatedAt: .now, pendingInputCount: 0, lastSequence: 0,
            runnerName: runner?.name)
        add(session)
        return session
    }

    /// The first message of a run: the person's words, then the agent at work until stopped.
    private func startRun(_ text: String, sessionId: String, photos: [ThreadPhotoReference]) {
        let item = ThreadItem(id: "prompt-\(UUID().uuidString)", kind: .userMessage(text), timestamp: .now, photos: photos)
        emit(sessionId, .threadItemAppended(item))
        emit(sessionId, .statusChanged(.running, summary: "Thinking"))
        emit(
            sessionId,
            .stepAppended(
                AgentStep(id: "start-\(UUID().uuidString)", kind: .generation, label: "Thinking", detail: "streaming", isLive: true)))
    }

    private func settleSteer(_ steerId: String, text: String, sessionId: String) {
        // Already settled (the run was stopped meanwhile).
        guard let steer = queuedSteers(of: sessionId).first(where: { $0.id == steerId }) else { return }
        if text.localizedCaseInsensitiveContains("refuse") {
            emit(sessionId, .steerResolved(id: steerId, .rejected("The agent is finishing this step and can't take a message now.")))
            return
        }
        emit(sessionId, .steerResolved(id: steerId, .applied))
        let item = ThreadItem(id: "steer-\(steerId)", kind: .userMessage(text), timestamp: .now, photos: steer.photos)
        emit(sessionId, .threadItemAppended(item))
        emit(
            sessionId,
            .threadItemAppended(
                ThreadItem(id: "steer-ack-\(steerId)", kind: .agentMessage("Noted. Taking that into account."), timestamp: .now)))
    }
}

extension MockAvenService {
    /// A thread's changes. The Aven Cloud runner is offline in the demo, so threads on it have
    /// no diff to show.
    func diff(sessionId: String, scope: DiffScope) async throws -> ThreadDiff? {
        let session = try await reachableSession(sessionId)
        if session.runnerName == "Aven Cloud" { return nil }
        let patch = scope == .unshipped && hasConfirmedShip(sessionId) ? "" : MockDiffs.patch(for: sessionId, scope: scope)
        return ThreadDiff(files: PatchParser.files(in: patch), truncated: false, branch: session.branch)
    }
}

extension MockAvenService {
    /// Synthetic CI: the rate limiter's draft fails two checks; the landing copy's merged PR passed.
    func pullRequestChecks(sessionId: String) async throws -> [PullRequestChecks] {
        let session = try await reachableSession(sessionId)
        guard let pullRequest = session.pullRequest else { return [] }
        let failing = sessionId == MockFixtures.SessionID.rateLimiter ? ["e2e (webkit)", "lint"] : []
        return [
            PullRequestChecks(
                number: pullRequest.number, url: pullRequest.url, title: session.title, state: pullRequest.state ?? .open,
                checksState: failing.isEmpty ? .passing : .failing, failing: failing)
        ]
    }

    func artifact(_ name: String, sessionId: String) async throws -> Data {
        _ = try await reachableSession(sessionId)
        return MockArtifacts.data(for: name)
    }
}

extension MockAvenService {
    func earlierMessages(sessionId: String, before hidden: Int) async throws -> EarlierPage {
        _ = try await reachableSession(sessionId)
        return MockThreads.earlierPage(before: hidden, now: now)
    }
}
