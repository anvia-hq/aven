import Foundation

/// Status of a thread as shown on iOS, derived from what the Aven server reports
/// (PRD v0.2 §7). The client never infers a terminal status on its own.
enum SessionStatus: String, Sendable, Hashable, CaseIterable {
    /// Created, but no run has started yet (`lastRunBy == null`, no messages).
    case notStarted
    /// A run is live on the server.
    case running
    /// The agent waits on the person: an `ask_user` question or a `request_secret`.
    case needsInput
    /// The latest run failed (`lastError`, or the snapshot's `error`).
    case failed
    /// Nothing running and nothing waiting. Aven does not tell a cancelled run from a finished one.
    case idle

    /// A terminal status may only be reached through an explicit run event from the server.
    var isTerminal: Bool {
        switch self {
        case .failed, .idle: true
        case .notStarted, .running, .needsInput: false
        }
    }
}

/// Lightweight read model for one agent session, used by the Threads list.
///
/// Maps to a row of Aven's `GET /threads`, enriched from the thread's transcript when it is
/// running or waiting (PRD v0.2 §5.2).
struct SessionSummary: Identifiable, Sendable, Hashable {
    let id: String
    var title: String
    var projectId: String
    var projectName: String
    var status: SessionStatus
    /// Short, host-redacted description of the latest activity. Never a raw command or secret.
    var lastEventSummary: String
    var updatedAt: Date
    /// Number of unanswered questions / approvals.
    var pendingInputCount: Int
    /// Highest event sequence already applied to this summary; used to drop duplicate or stale events.
    var lastSequence: Int

    // Live-run details for the run board. Proposed bridge fields: Aven already stores run start
    // (`agent_runs.createdAt`), model/provider and token usage, and per-run stream items
    // (`tool_call`, `text_delta`, `question_requested`) the host can summarise into steps.
    var runStartedAt: Date? = nil
    var modelName: String? = nil
    /// The model's reasoning effort the thread runs with (`low`, `medium`, `high`, …).
    var reasoningEffort: String? = nil
    var tokenCount: Int? = nil
    /// The latest steps of the current run, oldest first, at most `AgentStep.visibleLimit`.
    var recentSteps: [AgentStep] = []
    /// The question the agent is waiting on, when `status == .needsInput`.
    var pendingQuestion: String? = nil
    /// What the agent waits for, when `status == .needsInput`.
    var pendingKind: PendingInput.Kind = .question

    // Thread identity (from the `/threads` row).
    /// Git branch the thread works on, e.g. "aven/d3df9a69".
    var branch: String? = nil
    /// Pull request opened from this session. Read-only on iOS.
    var pullRequest: PullRequestRef? = nil
    /// Set when this session is a fork of another one.
    var parentSessionId: String? = nil
    /// The runner the thread runs on (`runtimeId` → `GET /runtimes` name), when known.
    var runnerName: String? = nil
    /// Open, snoozed or archived (`/threads` `state`). The list hides snoozed and archived
    /// threads unless the Archived filter is on (F-10).
    var state: ThreadState = .open
    /// Who started the thread (`/threads` `createdByName`), when the server says.
    var creatorName: String? = nil
    /// False when someone else created the thread. Only the creator can answer a request for a
    /// secret (the server refuses others with `409`), so the secret form turns read-only.
    var isCreatedByViewer: Bool = true
    /// When the signed-in person pinned the thread (`/threads` `pinnedAt`); pins are per person.
    var pinnedAt: Date? = nil

    var isPinned: Bool { pinnedAt != nil }

    /// Snoozed or archived: out of the default list.
    var isShelved: Bool { state != .open }
}

/// Aven's thread states (`packages/protocol/src/types.ts`).
enum ThreadState: String, Sendable, Hashable {
    case open, snoozed, archived
}

/// A change to a thread's own fields (`PATCH /threads/:id`). Only the thread's creator may make
/// one; the server refuses anyone else.
enum ThreadChange: Sendable, Hashable {
    case rename(String)
    /// Open (restore), snoozed or archived. Aven's snooze has no wake-up time.
    case state(ThreadState)

    /// For "Couldn't … the thread".
    var verb: String {
        switch self {
        case .rename: "rename"
        case .state(.open): "restore"
        case .state(.snoozed): "snooze"
        case .state(.archived): "archive"
        }
    }
}

struct PullRequestRef: Sendable, Hashable, Identifiable {
    /// Aven's pull request states (`packages/protocol/src/types.ts`).
    enum State: String, Sendable, Hashable {
        case open, draft, merged, closed
    }

    var id: URL { url }
    var number: Int
    var url: URL
    var state: State? = nil
}

/// One span of an agent run, summarised by the host (Anvia's trace "span").
struct AgentStep: Identifiable, Sendable, Hashable {
    enum Kind: String, Sendable, Hashable {
        case generation
        case tool
        case question
    }

    static let visibleLimit = 3

    let id: String
    var kind: Kind
    /// Short label that is safe to show in the thread list: the run's narration when there is
    /// one ("Running the test suite"), else the tool name ("exec_command") or "Thinking".
    var label: String
    /// Duration or progress text, e.g. "1.04s", "12/40", "streaming".
    var detail: String
    var isLive: Bool
    /// 0...1 when the host can report progress for a live step.
    var progress: Double? = nil
    /// What the tool acted on: a command, path or URL. Sensitive (PRD §11): shown in the thread's
    /// transcript only, never in the list, notifications or logs.
    var target: String? = nil
    /// The tool's name (`exec_command`, `edit`, …) for tool steps; groups steps in summaries.
    var toolName: String? = nil
}

/// A project (Aven "workspace") that sessions belong to.
struct ProjectRef: Identifiable, Sendable, Hashable {
    let id: String
    var name: String
    /// The runner its threads run on unless one is chosen (`/projects` `runtimeId`).
    var runnerId: String? = nil
}
