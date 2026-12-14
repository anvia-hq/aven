import Foundation

/// Changes to sessions and threads, as the app applies them.
///
/// The Aven server sends whole state (`sessionSynced`, `threadSynced`, built from its snapshot-first
/// SSE stream and list polling). The mock host also uses the incremental kinds. `sequence` only
/// grows per session; the client ignores an event whose sequence is not greater than the last one.
struct AgentEvent: Identifiable, Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        case sessionCreated(SessionSummary)
        /// Non-terminal status change (e.g. not started → running). Terminal statuses arrive via run events.
        case statusChanged(SessionStatus, summary: String?)
        /// The agent waits on the person (question or secret).
        case inputRequested(summary: String)
        case inputResolved(summary: String?)
        case runCompleted(summary: String)
        case runFailed(message: String)
        /// A new span started in the current run (tool call, generation, question).
        case stepAppended(AgentStep)
        /// A new item in the thread (message, activity group, question).
        /// Only the thread screen uses it; the session list ignores it.
        case threadItemAppended(ThreadItem)
        /// The host's current summary of a session, replacing the client's copy (or adding it when
        /// new). Used by the Aven server client, whose sessions come as whole rows, not deltas.
        case sessionSynced(SessionSummary)
        /// The host's current thread contents, replacing the thread screen's items. Only the
        /// thread screen uses it; the session list ignores it.
        case threadSynced(ThreadSync)
        /// The thread screen's live stream dropped and is reattaching. The next `threadSynced`
        /// (the snapshot after reconnecting) means it is live again. Thread screen only.
        case connectionChanged(StreamConnection)
        /// A message sent while the agent works is waiting for its next step (`steer_queued`).
        /// Thread screen only.
        case steerQueued(QueuedSteer)
        /// The agent took a waiting message, which is now in the transcript (`steer`), or it will
        /// not take it (`steer_rejected`). Thread screen only.
        case steerResolved(id: String, SteerOutcome)
    }

    let eventId: String
    let sequence: Int
    let sessionId: String
    let timestamp: Date
    let kind: Kind

    var id: String { eventId }
}

/// A message sent while the agent works, waiting for the agent's next step (Aven decision 0098).
struct QueuedSteer: Identifiable, Sendable, Hashable {
    /// The client's `steerId`.
    let id: String
    var text: String
    var photos: [ThreadPhotoReference] = []
}

enum SteerOutcome: Sendable, Hashable {
    case applied
    /// With the server's reason when it gave one.
    case rejected(String?)
}

/// The state of a thread's live stream (Aven's SSE `GET /threads/:id/events`).
enum StreamConnection: Sendable, Hashable {
    case live, reconnecting
}
