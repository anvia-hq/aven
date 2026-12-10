import Foundation

enum MockShip {
    enum Fixture: String, Sendable {
        case standard
        case rejectOnce
        case ambiguousOnce
        case reconnectResult
        case noPullRequest
        case runFails
    }

    static let inProgress = "A Ship request is already in progress for this thread."
}

extension MockAvenService {
    nonisolated var supportsShipReadiness: Bool { true }

    func shipReadiness(sessionId: String) async throws -> ShipReadiness {
        let session = try await reachableSession(sessionId)
        try await Task.sleep(for: .seconds(1))
        if hasConfirmedShip(sessionId) { return .noChanges }
        if acceptedShipModes[sessionId] != nil { return .busy(MockShip.inProgress) }
        if session.runnerName == "Aven Cloud" {
            return .blocked("The runner that holds this workspace is offline. Bring the runner back online to Ship.")
        }
        if session.id == MockFixtures.SessionID.terminalHighlight {
            return .blocked(
                "Connect GitHub in Aven on the web to let this workspace open or update pull requests.",
                webURL: URL(string: "https://aven.example.com/api/github/connect"))
        }
        return .ready(session.id == MockFixtures.SessionID.rateLimiter ? .repository : .standard)
    }

    func requestShip(sessionId: String, destination: ShipDestination, mode: ShipDestination.Mode) async throws -> ShipSubmissionOutcome {
        try await Task.sleep(for: .seconds(2))
        let session = try await reachableSession(sessionId)
        guard session.isCreatedByViewer, session.status != .running, session.status != .needsInput,
            session.runnerName != "Aven Cloud", session.id != MockFixtures.SessionID.terminalHighlight,
            !MockDiffs.patch(for: sessionId, scope: .unshipped).isEmpty,
            ShipDestination(session: session) == destination, destination.modes.contains(mode)
        else { return .rejected("The destination or thread state changed. Refresh Ship status before trying again.") }
        guard acceptedShipModes[sessionId] == nil else { return .rejected(MockShip.inProgress) }

        switch shipFixture {
        case .standard, .reconnectResult, .noPullRequest, .runFails:
            beginShip(session: session, mode: mode, fixture: shipFixture)
            return .accepted
        case .rejectOnce:
            shipFixture = .standard
            return .rejected("The runner could not start Ship. Refresh Ship status to check whether you can try again.")
        case .ambiguousOnce:
            shipFixture = .standard
            beginShip(session: session, mode: mode, fixture: .standard)
            return .unconfirmed
        }
    }

    func hasConfirmedShip(_ sessionId: String) -> Bool {
        if let item = latestShipRequest(sessionId), case .shipRequest(.confirmed) = item.kind { return true }
        return false
    }

    func stopShipIfRunning(_ sessionId: String) {
        guard let item = latestShipRequest(sessionId), case .shipRequest(.running) = item.kind else { return }
        setShipState(.failed("The Ship run was stopped before a pull request was confirmed."), itemID: item.id, sessionId: sessionId)
        acceptedShipModes[sessionId] = nil
    }

    private func beginShip(session: SessionSummary, mode: ShipDestination.Mode, fixture: MockShip.Fixture) {
        let sessionId = session.id
        let itemID = "ship-\(UUID().uuidString)"
        acceptedShipModes[sessionId] = mode
        emit(sessionId, .threadItemAppended(.init(id: itemID, kind: .shipRequest(.accepted), timestamp: .now)))
        Task { await advanceShip(session: session, mode: mode, fixture: fixture, itemID: itemID) }
    }

    private func advanceShip(session: SessionSummary, mode: ShipDestination.Mode, fixture: MockShip.Fixture, itemID: String) async {
        let id = session.id
        let demonstratesReconnect = fixture == .reconnectResult
        try? await Task.sleep(for: .seconds(demonstratesReconnect ? 10 : 5))
        guard isShip(itemID, in: id, at: .accepted) else { return }
        guard let current = try? await reachableSession(id), current.status != .running, current.status != .needsInput else {
            setShipState(
                .failed("The runner couldn’t start the Ship run while the thread was unavailable or busy."),
                itemID: itemID, sessionId: id)
            acceptedShipModes[id] = nil
            return
        }
        guard isShip(itemID, in: id, at: .accepted) else { return }
        emit(id, .statusChanged(.running, summary: "Shipping changes"))
        setShipState(.running, itemID: itemID, sessionId: id)

        try? await Task.sleep(for: .seconds(demonstratesReconnect ? 6 : 4))
        guard isShip(itemID, in: id, at: .running) else { return }
        if fixture == .runFails {
            let reason = "The runner couldn’t push these changes."
            emit(id, .runFailed(message: reason))
            setShipState(.failed(reason), itemID: itemID, sessionId: id)
            acceptedShipModes[id] = nil
            return
        }
        emit(id, .runCompleted(summary: "Ship run finished"))
        guard fixture != .noPullRequest else { return }

        try? await Task.sleep(for: .seconds(3))
        guard isShip(itemID, in: id, at: .awaitingResult) else { return }
        if demonstratesReconnect {
            emit(id, .connectionChanged(.reconnecting))
            try? await Task.sleep(for: .seconds(5))
        }
        guard isShip(itemID, in: id, at: .awaitingResult) else { return }
        guard let pullRequest = confirmedPullRequest(for: session, mode: mode) else { return }
        commit(id) { $0.pullRequest = pullRequest }
        setShipState(.confirmed(pullRequest), itemID: itemID, sessionId: id)
    }

    private func confirmedPullRequest(for session: SessionSummary, mode: ShipDestination.Mode) -> PullRequestRef? {
        if case .update = mode, let existing = session.pullRequest { return existing }
        let number = max(42, (session.pullRequest?.number ?? 0) + 1)
        guard let url = URL(string: "https://github.com/anvia-hq/\(session.projectName)/pull/\(number)") else { return nil }
        return PullRequestRef(number: number, url: url, state: .draft)
    }

    private func latestShipRequest(_ sessionId: String) -> ThreadItem? {
        try? storedThread(for: sessionId).items.last { item in
            if case .shipRequest = item.kind { return true }
            return false
        }
    }

    private func isShip(_ itemID: String, in sessionId: String, at state: ShipRequestState) -> Bool {
        guard let item = latestShipRequest(sessionId) else { return false }
        return item.id == itemID && item.kind == .shipRequest(state)
    }

    private func setShipState(_ state: ShipRequestState, itemID: String, sessionId: String) {
        guard var thread = try? storedThread(for: sessionId), let index = thread.items.firstIndex(where: { $0.id == itemID }) else {
            return
        }
        thread.items[index].kind = .shipRequest(state)
        emit(
            sessionId,
            .threadSynced(
                .init(
                    items: thread.items, context: thread.context, usage: thread.usage, limits: thread.limits,
                    pendingInput: thread.pendingInput, queuedSteers: thread.queuedSteers, hiddenCount: thread.hiddenCount)
            )
        )
    }
}
