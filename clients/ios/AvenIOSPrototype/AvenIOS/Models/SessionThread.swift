import Foundation

/// Everything the thread screen shows for one thread: transcript items, environment, usage,
/// limits, background processes and what the agent waits on.
struct SessionThread: Sendable, Hashable {
    var sessionId: String
    var items: [ThreadItem]
    var environment: ThreadEnvironment
    var context: ContextUsage
    var usage: TokenUsage
    var limits: [UsageLimit]
    var backgroundTasks: [BackgroundTask]
    /// Model label shown in the composer, e.g. "Sonnet 5.5 Medium".
    var modelLabel: String?
    /// What the agent waits on now, if anything.
    var pendingInput: PendingInput? = nil
    /// Set while a cloud sandbox is being prepared for the run (`sandbox_status`).
    var sandboxPhase: SandboxPhase? = nil
    /// Messages sent while the agent works that it has not taken yet.
    var queuedSteers: [QueuedSteer] = []
    /// Earlier messages not loaded yet; "Load earlier messages" fetches them.
    var hiddenCount = 0
}

/// The whole thread as the host has it now (items, and usage when the host reported it).
struct ThreadSync: Sendable, Hashable {
    var items: [ThreadItem]
    var context: ContextUsage?
    var usage: TokenUsage?
    var limits: [UsageLimit]? = nil
    var pendingInput: PendingInput? = nil
    /// The waiting messages, as the server has them; `nil` leaves the thread's list alone.
    var queuedSteers: [QueuedSteer]? = nil
    /// Earlier messages this snapshot left out; `nil` leaves the thread's count alone.
    var hiddenCount: Int? = nil
}

/// A page of earlier messages, oldest first, and how many are still before it.
struct EarlierPage: Sendable, Hashable {
    var items: [ThreadItem]
    var hidden: Int
}

/// One entry in a thread, oldest first.
struct ThreadItem: Identifiable, Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        /// Something the human wrote (first prompt, follow-ups, answers).
        case userMessage(String)
        /// Agent prose. Inline Markdown only: bold, italics, `code`.
        case agentMessage(String)
        /// Collapsed run of tool calls/generations, e.g. "Ran 3 commands" or "Worked for 22s".
        case activity(summary: String, steps: [AgentStep])
        /// The agent's question to the human.
        case question(String)
        /// Small metadata line after a turn: context size and time.
        case meta(String)
        /// The run failed; the server's message (`lastError` / `error`).
        case failure(String)
        /// Images or videos a tool call showed, shown together.
        case artifacts([Artifact])
        /// An authoritative Ship request snapshot with presentation-safe details.
        case shipRequest(ShipRequestState)
    }

    let id: String
    var kind: Kind
    var timestamp: Date
    var photos: [ThreadPhotoReference] = []
}

struct ThreadEnvironment: Sendable, Hashable {
    var hostName: String
    var isHostOnline: Bool
    var projectName: String
    /// "owner/repo" when the project has a remote.
    var repository: String?
    var branch: String?
}

struct ContextUsage: Sendable, Hashable {
    var usedTokens: Int
    var windowTokens: Int

    var fraction: Double { windowTokens > 0 ? Double(usedTokens) / Double(windowTokens) : 0 }
}

struct TokenUsage: Sendable, Hashable {
    var input: Int
    var output: Int
    var cacheRead: Int
    var cacheWrite: Int
    var uncached: Int

    /// Share of input served from cache.
    var cacheHitRate: Double {
        let total = cacheRead + cacheWrite + uncached
        return total > 0 ? Double(cacheRead) / Double(total) : 0
    }
}

struct UsageLimit: Identifiable, Sendable, Hashable {
    let id: String
    var name: String
    /// 0...1
    var used: Double
    var resetsIn: String
}

/// A long-running command the agent started on the runner (Aven `processes`). Read-only on iOS.
struct BackgroundTask: Identifiable, Sendable, Hashable {
    enum State: Sendable, Hashable {
        case running
        case exited(code: Int)
        case stopped
    }

    let id: String
    var command: String
    var state: State
    /// "Running for 8 minutes", "56 minutes ago".
    var detail: String
}

/// Aven Cloud sandbox preparation (`sandbox_status` event).
enum SandboxPhase: String, Sendable, Hashable {
    case preparing, ready
}
