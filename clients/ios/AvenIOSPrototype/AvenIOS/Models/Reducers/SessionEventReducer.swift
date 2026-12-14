import Foundation

/// Applies live events to the session list. Pure, so ordering/dedup rules are unit-testable.
enum SessionEventReducer {
    static func apply(_ event: AgentEvent, to sessions: [SessionSummary]) -> [SessionSummary] {
        guard let index = sessions.firstIndex(where: { $0.id == event.sessionId }) else {
            // Unknown session: only a creation event can add it.
            switch event.kind {
            case .sessionCreated(var created), .sessionSynced(var created):
                created.lastSequence = max(created.lastSequence, event.sequence)
                return sessions + [created]
            default:
                return sessions
            }
        }

        var session = sessions[index]

        // Thread items carry their own sequence space on the thread screen; they don't change
        // the summary and must not advance its sequence (that would drop the next status event).
        switch event.kind {
        case .threadItemAppended, .threadSynced, .connectionChanged, .steerQueued, .steerResolved: return sessions
        default: break
        }

        // Drop duplicates and out-of-order replays (PRD F-06).
        guard event.sequence > session.lastSequence else { return sessions }
        session.lastSequence = event.sequence
        session.updatedAt = max(session.updatedAt, event.timestamp)

        switch event.kind {
        case .sessionCreated, .threadItemAppended, .threadSynced, .connectionChanged, .steerQueued, .steerResolved:
            break

        case .sessionSynced(var synced):
            // The host is the source of truth: take its summary whole.
            synced.lastSequence = event.sequence
            session = synced

        case .statusChanged(let status, let summary):
            // Never claim a run finished from a generic status change; wait for a run event.
            guard !status.isTerminal else { break }
            if status == .running, session.runStartedAt == nil {
                session.runStartedAt = event.timestamp
            }
            session.status = status
            if let summary { session.lastEventSummary = summary }

        case .inputRequested(let summary):
            session.status = .needsInput
            session.pendingInputCount += 1
            session.lastEventSummary = summary
            session.pendingQuestion = question(from: summary)
            session.pendingKind = .question

        case .inputResolved(let summary):
            session.pendingInputCount = max(0, session.pendingInputCount - 1)
            if session.pendingInputCount == 0 {
                session.pendingQuestion = nil
                if session.status == .needsInput { session.status = .running }
            }
            if let summary { session.lastEventSummary = summary }

        case .runCompleted(let summary):
            finish(&session, as: .idle, summary: summary)

        case .runFailed(let message):
            finish(&session, as: .failed, summary: message)

        case .stepAppended(let step):
            var steps = session.recentSteps.map { previous -> AgentStep in
                var finished = previous
                finished.isLive = false
                finished.progress = nil
                return finished
            }
            steps.removeAll { $0.id == step.id }
            steps.append(step)
            session.recentSteps = Array(steps.suffix(AgentStep.visibleLimit))
            session.lastEventSummary = step.label
        }

        var updated = sessions
        updated[index] = session
        return updated
    }

    private static func finish(_ session: inout SessionSummary, as status: SessionStatus, summary: String) {
        session.status = status
        session.pendingInputCount = 0
        session.pendingQuestion = nil
        session.lastEventSummary = summary
        session.recentSteps = session.recentSteps.map { step in
            var done = step
            done.isLive = false
            done.progress = nil
            return done
        }
    }

    /// "Asks: Use Redis?" → "Use Redis?"
    static func question(from summary: String) -> String {
        let prefix = "Asks: "
        return summary.hasPrefix(prefix) ? String(summary.dropFirst(prefix.count)) : summary
    }
}
