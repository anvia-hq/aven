import Foundation

// Wire types of the Aven control plane, mirroring `packages/protocol/src/events.ts` and
// `docs/products/0004-native-client-contract.md` in the Aven repo (../aven). Adapted from
// Aven's `clients/macos/AvenKit` (Apache-2.0, © Anvia).
//
// Decoding is lenient on purpose: unknown fields are ignored, unknown part and event types decode
// to `.unknown`, so the server can grow without breaking this app.

struct WireDiffLine: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case add, del, ctx }
    var type: Kind
    var text: String
}

struct WireChoice: Codable, Equatable, Sendable {
    var label: String
    var value: String
}

struct WireQuestion: Codable, Equatable, Sendable {
    var id: String
    var text: String
    var choices: [WireChoice]?
    var allowCustom: Bool?
}

enum WireToolStatus: String, Codable, Equatable, Sendable {
    case running, done, error
}

struct WireSubagent: Codable, Equatable, Sendable {
    var index: Int
    var description: String?
    var type: String?
    var status: WireToolStatus
    var tools: [WireTool]
    var output: String?
}

struct WireTool: Codable, Equatable, Sendable {
    var id: String
    var name: String
    /// What the tool acted on: a path, command or query.
    var target: String
    var status: WireToolStatus
    var diff: [WireDiffLine]?
    var output: String?
    var questions: [WireQuestion]?
    var subagents: [WireSubagent]?
    var artifacts: [WireArtifact]?
}

/// `Artifact`: an image or video a tool showed.
struct WireArtifact: Codable, Equatable, Sendable {
    var name: String
    var mediaType: String
    var caption: String?
}

/// A row of `GET /threads/:id/pull-requests/checks` (`ThreadPullRequestCheck`).
struct WirePullRequestCheck: Decodable, Equatable, Sendable {
    var number: Int
    var url: String
    var title: String
    var state: String
    var checksState: String
    var failing: [String]?
}

enum WirePart: Equatable, Sendable, Codable {
    case text(String)
    /// The model's reasoning on its way to what follows it.
    case reasoning(String)
    case tool(WireTool)
    /// A part type this app does not know yet. Kept so the transcript keeps its shape.
    case unknown(String)

    private enum CodingKeys: String, CodingKey { case type, text, tool }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "text": self = .text(try container.decode(String.self, forKey: .text))
        case "reasoning": self = .reasoning(try container.decode(String.self, forKey: .text))
        case "tool": self = .tool(try container.decode(WireTool.self, forKey: .tool))
        default: self = .unknown(type)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let text):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
        case .reasoning(let text):
            try container.encode("reasoning", forKey: .type)
            try container.encode(text, forKey: .text)
        case .tool(let tool):
            try container.encode("tool", forKey: .type)
            try container.encode(tool, forKey: .tool)
        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }
}

struct WireTokens: Codable, Equatable, Sendable {
    var inputTokens: Int
    var outputTokens: Int
    var cacheWriteTokens: Int
    var cacheReadTokens: Int

    static let zero = WireTokens(inputTokens: 0, outputTokens: 0, cacheWriteTokens: 0, cacheReadTokens: 0)

    func adding(_ other: WireTokens) -> WireTokens {
        WireTokens(
            inputTokens: inputTokens + other.inputTokens,
            outputTokens: outputTokens + other.outputTokens,
            cacheWriteTokens: cacheWriteTokens + other.cacheWriteTokens,
            cacheReadTokens: cacheReadTokens + other.cacheReadTokens
        )
    }
}

struct WireContext: Codable, Equatable, Sendable {
    var usedTokens: Int
    var contextWindow: Int
}

/// A plan limit window of a subscription backend (Claude/Codex), decision 0274.
struct WirePlanLimit: Codable, Equatable, Sendable {
    /// `five_hour` or `seven_day`.
    var window: String
    /// `allowed`, `allowed_warning` or `rejected`.
    var status: String
    /// 0...100.
    var percent: Double
    /// Epoch milliseconds.
    var resetsAt: Double?
}

struct WireUsage: Codable, Equatable, Sendable {
    var totals: WireTokens
    var context: WireContext?
    var limits: [WirePlanLimit]?
}

struct WireMessage: Codable, Equatable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    var id: String
    var role: Role
    var parts: [WirePart]
}

/// What one subagent of a running `spawn_agent` call did.
enum WireSubagentEvent: Equatable, Sendable, Decodable {
    case toolStart(WireTool)
    case toolEnd(id: String, status: WireToolStatus)
    case end(status: WireToolStatus, output: String?)
    case unknown

    private enum CodingKeys: String, CodingKey { case type, tool, id, status, output }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "tool_start": self = .toolStart(try c.decode(WireTool.self, forKey: .tool))
        case "tool_end":
            self = .toolEnd(id: try c.decode(String.self, forKey: .id), status: try c.decode(WireToolStatus.self, forKey: .status))
        case "end":
            self = .end(
                status: try c.decode(WireToolStatus.self, forKey: .status), output: try c.decodeIfPresent(String.self, forKey: .output))
        default: self = .unknown
        }
    }
}

/// A message sent while the agent works, waiting for it (`QueuedSteer`).
struct WireQueuedSteer: Codable, Equatable, Sendable {
    var id: String
    var prompt: String
}

/// One server-sent run event from `GET /threads/:id/events`.
enum WireRunEvent: Equatable, Sendable, Decodable {
    case snapshot(
        messages: [WireMessage], running: Bool, usage: WireUsage?, error: String?, steers: [WireQueuedSteer] = [], hidden: Int = 0)
    case runStart(prompt: String)
    /// The agent took a message sent into its run; the reducer treats it as `run_start`.
    case steer(id: String?, prompt: String)
    /// A message sent into the run waits for the agent's next step.
    case steerQueued(WireQueuedSteer)
    /// A waiting message will not be taken.
    case steerRejected(id: String, reason: String?)
    case runResume
    case text(delta: String)
    case reasoning(delta: String)
    case toolStart(WireTool)
    case toolEnd(id: String, status: WireToolStatus, output: String?, artifacts: [WireArtifact]? = nil)
    case subagent(index: Int, event: WireSubagentEvent)
    case usage(turn: WireTokens, context: WireContext?)
    case limits([WirePlanLimit])
    case done
    case error(message: String)
    case unknown

    private enum CodingKeys: String, CodingKey {
        case type, messages, running, usage, error, prompt, delta, tool, id, status, output, message
        case index, event, turn, context, limits, steers, reason, artifacts, hidden
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "snapshot":
            self = .snapshot(
                messages: try c.decode([WireMessage].self, forKey: .messages),
                running: try c.decodeIfPresent(Bool.self, forKey: .running) ?? false,
                usage: try c.decodeIfPresent(WireUsage.self, forKey: .usage),
                error: try c.decodeIfPresent(String.self, forKey: .error),
                steers: (try? c.decodeIfPresent([WireQueuedSteer].self, forKey: .steers)) ?? [],
                hidden: (try? c.decodeIfPresent(Int.self, forKey: .hidden)) ?? 0
            )
        case "run_start": self = .runStart(prompt: try c.decode(String.self, forKey: .prompt))
        case "steer":
            self = .steer(id: try c.decodeIfPresent(String.self, forKey: .id), prompt: try c.decode(String.self, forKey: .prompt))
        case "steer_queued":
            self = .steerQueued(
                WireQueuedSteer(id: try c.decode(String.self, forKey: .id), prompt: try c.decode(String.self, forKey: .prompt)))
        case "steer_rejected":
            self = .steerRejected(id: try c.decode(String.self, forKey: .id), reason: try c.decodeIfPresent(String.self, forKey: .reason))
        case "run_resume": self = .runResume
        case "text": self = .text(delta: try c.decode(String.self, forKey: .delta))
        case "reasoning": self = .reasoning(delta: try c.decode(String.self, forKey: .delta))
        case "tool_start": self = .toolStart(try c.decode(WireTool.self, forKey: .tool))
        case "tool_end":
            self = .toolEnd(
                id: try c.decode(String.self, forKey: .id),
                status: try c.decode(WireToolStatus.self, forKey: .status),
                output: try c.decodeIfPresent(String.self, forKey: .output),
                artifacts: try? c.decodeIfPresent([WireArtifact].self, forKey: .artifacts)
            )
        case "subagent":
            self = .subagent(index: try c.decode(Int.self, forKey: .index), event: try c.decode(WireSubagentEvent.self, forKey: .event))
        case "usage":
            self = .usage(
                turn: try c.decode(WireTokens.self, forKey: .turn), context: try c.decodeIfPresent(WireContext.self, forKey: .context))
        case "limits": self = .limits(try c.decodeIfPresent([WirePlanLimit].self, forKey: .limits) ?? [])
        case "done": self = .done
        case "error": self = .error(message: try c.decodeIfPresent(String.self, forKey: .message) ?? "The run failed.")
        default: self = .unknown
        }
    }
}

// MARK: - REST resources

struct WireProject: Decodable, Equatable, Sendable {
    var id: String
    var name: String
    var runtimeId: String?
}

/// A runner's latest load report (`HostStats` + `reportedAt`), decision 0091.
struct WireRuntimeStats: Decodable, Equatable, Sendable {
    var cores: Int?
    var cpuPercent: Double?
    var memoryUsedBytes: Double
    var memoryTotalBytes: Double
    var diskUsedBytes: Double
    var diskTotalBytes: Double
    var reportedAt: String?
}

/// Body of `PATCH /threads/:id`: only the fields being changed.
struct WireThreadUpdate: Encodable, Equatable, Sendable {
    var title: String?
    var state: String?

    init(_ change: ThreadChange) {
        switch change {
        case .rename(let title): self.title = title
        case .state(let state): self.state = state.rawValue
        }
    }
}

/// `GET /threads/:id/diff`: `{ available: false }`, or the patch.
struct WireThreadDiff: Decodable, Equatable, Sendable {
    var available: Bool
    var patch: String?
    var truncated: Bool?
    var branch: String?
}

/// `user` of `GET /auth/get-session`.
struct WireUser: Decodable, Equatable, Sendable {
    var id: String
    var email: String?
    var name: String?
}

/// A row of `GET /runtimes`.
struct WireRuntime: Decodable, Equatable, Sendable {
    var id: String
    var name: String
    var online: Bool
    var isCloud: Bool
    var stats: WireRuntimeStats?
    var lastSeenAt: String?

    private enum CodingKeys: String, CodingKey { case id, name, online, isCloud, stats, lastSeenAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? false
        isCloud = try c.decodeIfPresent(Bool.self, forKey: .isCloud) ?? false
        stats = try? c.decodeIfPresent(WireRuntimeStats.self, forKey: .stats)
        lastSeenAt = try c.decodeIfPresent(String.self, forKey: .lastSeenAt)
    }
}

/// `GET /platform/config`: public, read before sign-in.
struct WirePlatformConfig: Decodable, Equatable, Sendable {
    var registrationEnabled: Bool
    var githubLogin: Bool
    var emailLogin: Bool
    var version: String?

    private enum CodingKeys: String, CodingKey { case registrationEnabled, githubLogin, emailLogin, version }

    init(registrationEnabled: Bool, githubLogin: Bool, emailLogin: Bool, version: String?) {
        self.registrationEnabled = registrationEnabled
        self.githubLogin = githubLogin
        self.emailLogin = emailLogin
        self.version = version
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        registrationEnabled = try c.decodeIfPresent(Bool.self, forKey: .registrationEnabled) ?? false
        githubLogin = try c.decodeIfPresent(Bool.self, forKey: .githubLogin) ?? false
        // An older server without the flag only had email sign-in.
        emailLogin = try c.decodeIfPresent(Bool.self, forKey: .emailLogin) ?? true
        version = try c.decodeIfPresent(String.self, forKey: .version)
    }
}

struct WirePullRequest: Decodable, Equatable, Sendable {
    var number: Int
    var url: String
    var branch: String?
    var state: String?
}

/// A row of `GET /threads`. Fields beyond the contract's core are optional: older servers lack them.
struct WireThread: Decodable, Equatable, Sendable {
    var id: String
    var projectId: String
    var title: String
    var runtimeId: String?
    var running: Bool
    var awaitingAnswer: Bool
    var state: String?
    var parentThreadId: String?
    var lastRunBy: String?
    var createdBy: String?
    var createdByName: String?
    var pinnedAt: String?
    var lastError: String?
    var modelId: String?
    var reasoningEffort: String?
    var pullRequests: [WirePullRequest]
    var createdAt: String?
    var updatedAt: String

    private enum CodingKeys: String, CodingKey {
        case id, projectId, title, runtimeId, running, awaitingAnswer, state, parentThreadId, lastRunBy
        case createdBy, createdByName, pinnedAt, lastError, modelId, reasoningEffort, pullRequests, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        projectId = try c.decode(String.self, forKey: .projectId)
        title = try c.decode(String.self, forKey: .title)
        runtimeId = try c.decodeIfPresent(String.self, forKey: .runtimeId)
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        awaitingAnswer = try c.decodeIfPresent(Bool.self, forKey: .awaitingAnswer) ?? false
        state = try c.decodeIfPresent(String.self, forKey: .state)
        parentThreadId = try c.decodeIfPresent(String.self, forKey: .parentThreadId)
        lastRunBy = try c.decodeIfPresent(String.self, forKey: .lastRunBy)
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
        createdByName = try c.decodeIfPresent(String.self, forKey: .createdByName)
        pinnedAt = try c.decodeIfPresent(String.self, forKey: .pinnedAt)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        modelId = try c.decodeIfPresent(String.self, forKey: .modelId)
        reasoningEffort = try c.decodeIfPresent(String.self, forKey: .reasoningEffort)
        pullRequests = (try? c.decodeIfPresent([WirePullRequest].self, forKey: .pullRequests)) ?? []
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decode(String.self, forKey: .updatedAt)
    }
}

/// `GET /threads/:id`: the thread plus the latest messages of its transcript.
struct WireThreadDetail: Decodable, Sendable {
    var thread: WireThread
    var messages: [WireMessage]
    /// How many earlier messages are not in `messages`.
    var hidden: Int

    private enum CodingKeys: String, CodingKey { case messages, hidden }

    init(from decoder: Decoder) throws {
        thread = try WireThread(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messages = try c.decodeIfPresent([WireMessage].self, forKey: .messages) ?? []
        hidden = try c.decodeIfPresent(Int.self, forKey: .hidden) ?? 0
    }
}

/// `GET /threads/:id/messages?before=`: up to 100 earlier messages, and how many are still before them.
struct WireMessagesPage: Decodable, Sendable {
    var messages: [WireMessage]
    var hidden: Int
}

struct WireAnswer: Codable, Equatable, Sendable {
    var questionId: String
    var value: String
}

/// Body of `POST /threads/:id/answer`.
struct WireAnswerBody: Encodable, Equatable, Sendable {
    var answers: [WireAnswer]
    var secretScope: String?
    var skipSecrets: Bool?
}

/// A long-running command on the thread's runner (`ProcessView`).
struct WireProcess: Decodable, Equatable, Sendable {
    var id: String
    var command: String
    /// `running`, `exited` or `stopped`.
    var status: String
    var exitCode: Int?
    var startedAt: String
    var endedAt: String?
}

struct WireProcesses: Decodable, Equatable, Sendable {
    var processes: [WireProcess]
}
