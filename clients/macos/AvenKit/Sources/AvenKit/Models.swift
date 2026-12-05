import Foundation

// The wire types, mirroring packages/protocol/src/events.ts.

public struct DiffLine: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case add, del, ctx }
    public var type: Kind
    public var text: String
}

public struct QuestionChoice: Codable, Equatable, Sendable, Hashable {
    public var label: String
    public var value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

public struct Question: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var choices: [QuestionChoice]?
    public var allowCustom: Bool?

    public init(id: String, text: String, choices: [QuestionChoice]? = nil, allowCustom: Bool? = nil) {
        self.id = id
        self.text = text
        self.choices = choices
        self.allowCustom = allowCustom
    }
}

public struct QuestionAnswer: Codable, Equatable, Sendable {
    public var questionId: String
    public var value: String

    public init(questionId: String, value: String) {
        self.questionId = questionId
        self.value = value
    }
}

public struct AttachmentUpload: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var mediaType: String?
    public var data: String

    private enum CodingKeys: String, CodingKey {
        case name, mediaType, data
    }

    public init(id: String = UUID().uuidString, name: String, mediaType: String? = nil, data: String) {
        self.id = id
        self.name = name
        self.mediaType = mediaType
        self.data = data
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID().uuidString
        name = try c.decode(String.self, forKey: .name)
        mediaType = try c.decodeIfPresent(String.self, forKey: .mediaType)
        data = try c.decode(String.self, forKey: .data)
    }
}

public struct ToolArtifact: Codable, Equatable, Sendable {
    public var name: String
    public var mediaType: String
    public var caption: String?
    public var title: String?
}

public struct Tool: Codable, Equatable, Sendable, Identifiable {
    public enum Status: String, Codable, Sendable { case running, done, error }
    public var id: String
    public var name: String
    /// What the tool acted on: a path, command or query.
    public var target: String
    public var status: Status
    public var diff: [DiffLine]?
    public var output: String?
    public var questions: [Question]?
    public var artifacts: [ToolArtifact]?
}

public enum Part: Equatable, Sendable, Codable {
    case text(String)
    /// The model's reasoning on its way to what follows it (decision 0115).
    case reasoning(String)
    case tool(Tool)

    private enum CodingKeys: String, CodingKey { case type, text, tool }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "text": self = .text(try container.decode(String.self, forKey: .text))
        case "reasoning": self = .reasoning(try container.decode(String.self, forKey: .text))
        case "tool": self = .tool(try container.decode(Tool.self, forKey: .tool))
        case let other:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container, debugDescription: "Unknown part type \(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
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
        }
    }
}

public struct Message: Codable, Equatable, Sendable, Identifiable {
    public enum Role: String, Codable, Sendable { case user, assistant }
    public var id: String
    public var role: Role
    public var parts: [Part]
}

/// One server-sent run event. Types this client does not know are `.unknown` and ignored, so the
/// server can add events without breaking older apps.
public enum RunEvent: Equatable, Sendable, Decodable {
    case snapshot(messages: [Message], running: Bool)
    case runStart(prompt: String)
    case runResume
    case text(delta: String)
    case reasoning(delta: String)
    case toolStart(Tool)
    case toolEnd(id: String, status: Tool.Status, output: String?)
    case done
    case error(message: String)
    case unknown

    private enum CodingKeys: String, CodingKey {
        case type, messages, running, prompt, delta, tool, id, status, output, message
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "snapshot":
            self = .snapshot(
                messages: try c.decode([Message].self, forKey: .messages),
                running: try c.decode(Bool.self, forKey: .running))
        case "run_start": self = .runStart(prompt: try c.decode(String.self, forKey: .prompt))
        case "run_resume": self = .runResume
        case "text": self = .text(delta: try c.decode(String.self, forKey: .delta))
        case "reasoning": self = .reasoning(delta: try c.decode(String.self, forKey: .delta))
        case "tool_start": self = .toolStart(try c.decode(Tool.self, forKey: .tool))
        case "tool_end":
            self = .toolEnd(
                id: try c.decode(String.self, forKey: .id),
                status: try c.decode(Tool.Status.self, forKey: .status),
                output: try c.decodeIfPresent(String.self, forKey: .output))
        case "done": self = .done
        case "error": self = .error(message: try c.decode(String.self, forKey: .message))
        default: self = .unknown
        }
    }
}

// Resources returned by the REST API.

public struct SessionUser: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var email: String
    public var image: String?
}

public struct SessionRecord: Codable, Equatable, Sendable {
    public var id: String
    public var activeOrganizationId: String?
}

public struct SessionInfo: Codable, Equatable, Sendable {
    public var user: SessionUser
    public var session: SessionRecord
}

public struct Project: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The runner that hosts the project's sandboxes; nil only on a project from before sandboxes.
    public var runtimeId: String?
    public var repoFullName: String?
    public var defaultBranch: String?
    public var directory: String?
    public var createdBy: String?

    public init(
        id: String,
        name: String,
        runtimeId: String? = nil,
        repoFullName: String? = nil,
        defaultBranch: String? = nil,
        directory: String? = nil,
        createdBy: String? = nil
    ) {
        self.id = id
        self.name = name
        self.runtimeId = runtimeId
        self.repoFullName = repoFullName
        self.defaultBranch = defaultBranch
        self.directory = directory
        self.createdBy = createdBy
    }
}

public struct ThreadSummary: Codable, Equatable, Sendable, Identifiable, Hashable {
    public var id: String
    public var projectId: String
    public var title: String
    /// Absent on a thread that was just created, which cannot be running yet.
    public var running: Bool
    public var updatedAt: String
    public var state: String
    public var visibility: String
    public var pinnedAt: String?
    public var runtimeId: String?
    public var createdBy: String?
    public var createdByName: String?
    public var awaitingAnswer: Bool

    public var isPinned: Bool { pinnedAt != nil }
    public var isArchived: Bool { state == "archived" }
    public var isShared: Bool { visibility == "workspace" }

    private enum CodingKeys: String, CodingKey {
        case id, projectId, title, running, updatedAt, state, visibility, pinnedAt, runtimeId
        case createdBy, createdByName, awaitingAnswer
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        projectId = try c.decode(String.self, forKey: .projectId)
        title = try c.decode(String.self, forKey: .title)
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        updatedAt = try c.decode(String.self, forKey: .updatedAt)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "open"
        visibility = try c.decodeIfPresent(String.self, forKey: .visibility) ?? "private"
        pinnedAt = try c.decodeIfPresent(String.self, forKey: .pinnedAt)
        runtimeId = try c.decodeIfPresent(String.self, forKey: .runtimeId)
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
        createdByName = try c.decodeIfPresent(String.self, forKey: .createdByName)
        awaitingAnswer = try c.decodeIfPresent(Bool.self, forKey: .awaitingAnswer) ?? false
    }
}

public struct ThreadDetail: Codable, Equatable, Sendable {
    public var id: String
    public var projectId: String
    public var title: String
    public var state: String
    public var visibility: String
    public var running: Bool
    public var awaitingAnswer: Bool
    public var messages: [Message]
    public var hidden: Int
    public var createdBy: String?
    public var createdByName: String?

    private enum CodingKeys: String, CodingKey {
        case id, projectId, title, state, visibility, running, awaitingAnswer
        case messages, hidden, createdBy, createdByName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        projectId = try c.decode(String.self, forKey: .projectId)
        title = try c.decode(String.self, forKey: .title)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "open"
        visibility = try c.decodeIfPresent(String.self, forKey: .visibility) ?? "private"
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        awaitingAnswer = try c.decodeIfPresent(Bool.self, forKey: .awaitingAnswer) ?? false
        messages = try c.decodeIfPresent([Message].self, forKey: .messages) ?? []
        hidden = try c.decodeIfPresent(Int.self, forKey: .hidden) ?? 0
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
        createdByName = try c.decodeIfPresent(String.self, forKey: .createdByName)
    }
}

public struct ThreadMessagesPage: Codable, Equatable, Sendable {
    public var messages: [Message]
    public var hidden: Int
}

public struct RunnerGithub: Codable, Equatable, Sendable {
    public var login: String?

    public init(login: String? = nil) {
        self.login = login
    }
}

public struct RuntimeStats: Codable, Equatable, Sendable {
    public var cores: Int
    public var cpuPercent: Double?
    public var memoryUsedBytes: Double
    public var memoryTotalBytes: Double
    public var diskUsedBytes: Double
    public var diskTotalBytes: Double
    public var sandboxes: Int
    public var reportedAt: String

    public init(
        cores: Int,
        cpuPercent: Double? = nil,
        memoryUsedBytes: Double,
        memoryTotalBytes: Double,
        diskUsedBytes: Double,
        diskTotalBytes: Double,
        sandboxes: Int = 0,
        reportedAt: String
    ) {
        self.cores = cores
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.diskUsedBytes = diskUsedBytes
        self.diskTotalBytes = diskTotalBytes
        self.sandboxes = sandboxes
        self.reportedAt = reportedAt
    }
}

public struct Runtime: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var ownerId: String?
    public var host: Bool
    public var shared: Bool
    public var githubMode: String
    public var github: RunnerGithub?
    public var tokenHint: String
    public var online: Bool
    public var build: String?
    public var outdated: Bool
    public var updateTo: String?
    public var isControlPlane: Bool
    public var isCloud: Bool
    public var parentRuntimeId: String?
    public var canUpdate: Bool
    public var stats: RuntimeStats?
    public var lastSeenAt: String?
    public var createdAt: String?

    public var isSandbox: Bool { isCloud || parentRuntimeId != nil }

    public init(
        id: String,
        name: String,
        online: Bool,
        isCloud: Bool = false,
        parentRuntimeId: String? = nil,
        ownerId: String? = nil,
        host: Bool = false,
        shared: Bool = false,
        githubMode: String = "machine",
        github: RunnerGithub? = nil,
        tokenHint: String = "",
        build: String? = nil,
        outdated: Bool = false,
        updateTo: String? = nil,
        isControlPlane: Bool = false,
        canUpdate: Bool = false,
        stats: RuntimeStats? = nil,
        lastSeenAt: String? = nil,
        createdAt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.ownerId = ownerId
        self.host = host
        self.shared = shared
        self.githubMode = githubMode
        self.github = github
        self.tokenHint = tokenHint
        self.online = online
        self.build = build
        self.outdated = outdated
        self.updateTo = updateTo
        self.isControlPlane = isControlPlane
        self.isCloud = isCloud
        self.parentRuntimeId = parentRuntimeId
        self.canUpdate = canUpdate
        self.stats = stats
        self.lastSeenAt = lastSeenAt
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, ownerId, host, shared, githubMode, github, tokenHint, online, build
        case outdated, updateTo, isControlPlane, isCloud, parentRuntimeId, canUpdate, stats
        case lastSeenAt, createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        ownerId = try c.decodeIfPresent(String.self, forKey: .ownerId)
        host = try c.decodeIfPresent(Bool.self, forKey: .host) ?? false
        shared = try c.decodeIfPresent(Bool.self, forKey: .shared) ?? false
        githubMode = try c.decodeIfPresent(String.self, forKey: .githubMode) ?? "machine"
        github = try c.decodeIfPresent(RunnerGithub.self, forKey: .github)
        tokenHint = try c.decodeIfPresent(String.self, forKey: .tokenHint) ?? ""
        online = try c.decode(Bool.self, forKey: .online)
        build = try c.decodeIfPresent(String.self, forKey: .build)
        outdated = try c.decodeIfPresent(Bool.self, forKey: .outdated) ?? false
        updateTo = try c.decodeIfPresent(String.self, forKey: .updateTo)
        isControlPlane = try c.decodeIfPresent(Bool.self, forKey: .isControlPlane) ?? false
        isCloud = try c.decodeIfPresent(Bool.self, forKey: .isCloud) ?? false
        parentRuntimeId = try c.decodeIfPresent(String.self, forKey: .parentRuntimeId)
        canUpdate = try c.decodeIfPresent(Bool.self, forKey: .canUpdate) ?? false
        stats = try c.decodeIfPresent(RuntimeStats.self, forKey: .stats)
        lastSeenAt = try c.decodeIfPresent(String.self, forKey: .lastSeenAt)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
    }
}

public struct CreatedRuntime: Codable, Equatable, Sendable {
    public var runtime: Runtime
    public var token: String
}

public struct RuntimeUpdateResponse: Codable, Equatable, Sendable {
    public var status: String
}

public struct ActiveMember: Codable, Equatable, Sendable {
    public var id: String
    public var userId: String
    public var organizationId: String
    public var role: String

    public var isOwnerOrAdmin: Bool { role == "owner" || role == "admin" }
}

public struct WorkspaceMember: Equatable, Sendable, Identifiable {
    public enum Status: String, Equatable, Sendable {
        case active
        case pending
    }

    public var id: String
    public var name: String
    public var email: String
    public var role: String
    public var image: String?
    public var status: Status

    public init(
        id: String,
        name: String,
        email: String,
        role: String,
        image: String? = nil,
        status: Status
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.role = role
        self.image = image
        self.status = status
    }
}

public struct OrganizationInvitation: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var email: String
    public var role: String
    public var status: String
}

public struct FullOrganization: Decodable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var members: [WorkspaceMember]

    private struct RawUser: Decodable {
        var name: String
        var email: String
        var image: String?
    }

    private struct RawMember: Decodable {
        var id: String
        var role: String
        var user: RawUser
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, members, invitations
    }

    public init(id: String, name: String, members: [WorkspaceMember]) {
        self.id = id
        self.name = name
        self.members = members
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Workspace"
        let rawMembers = try c.decodeIfPresent([RawMember].self, forKey: .members) ?? []
        let rawInvitations =
            try c.decodeIfPresent([OrganizationInvitation].self, forKey: .invitations) ?? []

        let active = rawMembers.map {
            WorkspaceMember(
                id: $0.id,
                name: $0.user.name,
                email: $0.user.email,
                role: $0.role,
                image: $0.user.image,
                status: .active
            )
        }
        let pending = rawInvitations.compactMap { invitation -> WorkspaceMember? in
            guard invitation.status == "pending" else { return nil }
            return WorkspaceMember(
                id: invitation.id,
                name: invitation.email,
                email: invitation.email,
                role: invitation.role,
                image: nil,
                status: .pending
            )
        }
        members = active + pending
    }
}

public struct CreatedInvitation: Decodable, Equatable, Sendable {
    public var id: String
}

public struct ProviderSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: String
    public var name: String
    public var baseUrl: String?
    public var modelId: String?
    public var hasKey: Bool
    public var keyHint: String?
    public var isDefault: Bool
    public var managed: Bool

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, baseUrl, modelId, hasKey, keyHint, isDefault, managed
    }

    public init(
        id: String,
        kind: String,
        name: String,
        baseUrl: String? = nil,
        modelId: String? = nil,
        hasKey: Bool = false,
        keyHint: String? = nil,
        isDefault: Bool = false,
        managed: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.baseUrl = baseUrl
        self.modelId = modelId
        self.hasKey = hasKey
        self.keyHint = keyHint
        self.isDefault = isDefault
        self.managed = managed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        name = try c.decode(String.self, forKey: .name)
        baseUrl = try c.decodeIfPresent(String.self, forKey: .baseUrl)
        modelId = try c.decodeIfPresent(String.self, forKey: .modelId)
        hasKey = try c.decodeIfPresent(Bool.self, forKey: .hasKey) ?? false
        keyHint = try c.decodeIfPresent(String.self, forKey: .keyHint)
        isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        managed = try c.decodeIfPresent(Bool.self, forKey: .managed) ?? false
    }
}

public struct ProviderModels: Codable, Equatable, Sendable {
    public struct EffortChoices: Codable, Equatable, Sendable {
        public var options: [String]
        public var defaultValue: String?
    }

    public var models: [String]
    public var labels: [String: String]?
    public var efforts: [String: EffortChoices]?
}

public struct ListedModels: Codable, Equatable, Sendable {
    public var models: [String]
    public var labels: [String: String]?
}

public struct PlatformConfig: Codable, Equatable, Sendable {
    public var claudeBackend: Bool
    public var codexBackend: Bool
    public var isOwner: Bool

    private enum CodingKeys: String, CodingKey {
        case claudeBackend, codexBackend, isOwner
    }

    public init(claudeBackend: Bool = true, codexBackend: Bool = true, isOwner: Bool = false) {
        self.claudeBackend = claudeBackend
        self.codexBackend = codexBackend
        self.isOwner = isOwner
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        claudeBackend = try c.decodeIfPresent(Bool.self, forKey: .claudeBackend) ?? true
        codexBackend = try c.decodeIfPresent(Bool.self, forKey: .codexBackend) ?? true
        isOwner = try c.decodeIfPresent(Bool.self, forKey: .isOwner) ?? false
    }
}

public struct CodexDeviceCode: Codable, Equatable, Sendable {
    public var deviceAuthId: String
    public var userCode: String
    public var verificationUrl: String
    public var intervalSeconds: Int
    public var expiresAt: String?
}

public struct CodexDevicePollResponse: Codable, Equatable, Sendable {
    public var status: String
    public var provider: ProviderSummary?
}

public struct BotAttention: Codable, Equatable, Sendable {
    public var reason: String
    public var since: String
}

public struct Bot: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var handle: String
    public var instruction: String
    public var description: String
    public var avatar: String
    public var providerId: String?
    public var modelId: String?
    public var reasoningEffort: String?
    public var compactAfterTokens: Int?
    public var hasComputer: Bool
    public var runtimeId: String?
    public var isMain: Bool
    public var attention: BotAttention?
    public var createdAt: String
    public var updatedAt: String

    private enum CodingKeys: String, CodingKey {
        case id, name, handle, instruction, description, avatar
        case providerId, modelId, reasoningEffort, compactAfterTokens
        case hasComputer, runtimeId, isMain, attention, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? ""
        instruction = try c.decodeIfPresent(String.self, forKey: .instruction) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        avatar = try c.decodeIfPresent(String.self, forKey: .avatar) ?? ""
        providerId = try c.decodeIfPresent(String.self, forKey: .providerId)
        modelId = try c.decodeIfPresent(String.self, forKey: .modelId)
        reasoningEffort = try c.decodeIfPresent(String.self, forKey: .reasoningEffort)
        compactAfterTokens = try c.decodeIfPresent(Int.self, forKey: .compactAfterTokens)
        hasComputer = try c.decodeIfPresent(Bool.self, forKey: .hasComputer) ?? false
        runtimeId = try c.decodeIfPresent(String.self, forKey: .runtimeId)
        isMain = try c.decodeIfPresent(Bool.self, forKey: .isMain) ?? false
        attention = try c.decodeIfPresent(BotAttention.self, forKey: .attention)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
    }
}

public enum PatchValue<T: Equatable & Sendable>: Equatable, Sendable {
    case omit
    case null
    case value(T)
}

public struct BotPatch: Encodable, Equatable, Sendable {
    public var name: String?
    public var description: String?
    public var instruction: String?
    public var avatar: String?
    public var hasComputer: Bool?
    public var runtimeId: PatchValue<String>
    public var providerId: PatchValue<String>
    public var modelId: PatchValue<String>
    public var reasoningEffort: PatchValue<String>
    public var compactAfterTokens: PatchValue<Int>

    private enum CodingKeys: String, CodingKey {
        case name, description, instruction, avatar
        case hasComputer, runtimeId, providerId, modelId, reasoningEffort, compactAfterTokens
    }

    public init(
        name: String? = nil,
        description: String? = nil,
        instruction: String? = nil,
        avatar: String? = nil,
        hasComputer: Bool? = nil,
        runtimeId: PatchValue<String> = .omit,
        providerId: PatchValue<String> = .omit,
        modelId: PatchValue<String> = .omit,
        reasoningEffort: PatchValue<String> = .omit,
        compactAfterTokens: PatchValue<Int> = .omit
    ) {
        self.name = name
        self.description = description
        self.instruction = instruction
        self.avatar = avatar
        self.hasComputer = hasComputer
        self.runtimeId = runtimeId
        self.providerId = providerId
        self.modelId = modelId
        self.reasoningEffort = reasoningEffort
        self.compactAfterTokens = compactAfterTokens
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let name { try c.encode(name, forKey: .name) }
        if let description { try c.encode(description, forKey: .description) }
        if let instruction { try c.encode(instruction, forKey: .instruction) }
        if let avatar { try c.encode(avatar, forKey: .avatar) }
        if let hasComputer { try c.encode(hasComputer, forKey: .hasComputer) }
        try Self.encodePatch(runtimeId, forKey: .runtimeId, in: &c)
        try Self.encodePatch(providerId, forKey: .providerId, in: &c)
        try Self.encodePatch(modelId, forKey: .modelId, in: &c)
        try Self.encodePatch(reasoningEffort, forKey: .reasoningEffort, in: &c)
        try Self.encodePatch(compactAfterTokens, forKey: .compactAfterTokens, in: &c)
    }

    private static func encodePatch<T: Encodable>(
        _ patch: PatchValue<T>,
        forKey key: CodingKeys,
        in container: inout KeyedEncodingContainer<CodingKeys>
    ) throws {
        switch patch {
        case .omit:
            break
        case .null:
            try container.encodeNil(forKey: key)
        case .value(let value):
            try container.encode(value, forKey: key)
        }
    }
}

public struct BotChatPeer: Codable, Equatable, Sendable {
    public var name: String
    public var handle: String
    public var id: String?
    public var direction: String

    public init(name: String, handle: String, id: String? = nil, direction: String) {
        self.name = name
        self.handle = handle
        self.id = id
        self.direction = direction
    }
}

public struct BotChatQuote: Codable, Equatable, Sendable {
    public var id: String
    public var role: String
    public var text: String
    public var peer: BotChatPeer?

    public init(id: String, role: String, text: String, peer: BotChatPeer? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.peer = peer
    }
}

public struct BotChatMessage: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var role: String
    public var text: String
    public var artifacts: [ToolArtifact]?
    public var peer: BotChatPeer?
    public var questions: [Question]?
    public var quote: BotChatQuote?
    public var reactions: [String]?

    public init(
        id: String,
        role: String,
        text: String,
        artifacts: [ToolArtifact]? = nil,
        peer: BotChatPeer? = nil,
        questions: [Question]? = nil,
        quote: BotChatQuote? = nil,
        reactions: [String]? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.artifacts = artifacts
        self.peer = peer
        self.questions = questions
        self.quote = quote
        self.reactions = reactions
    }
}

public enum BotEvent: Equatable, Sendable, Decodable {
    case snapshot(messages: [BotChatMessage], typing: Bool, activity: String?)
    case message(BotChatMessage)
    case reaction(messageId: String, emoji: String)
    case typing(Bool)
    case activity(String?)
    case error(String)
    case unknown

    private enum CodingKeys: String, CodingKey {
        case type, messages, typing, activity, message, messageId, emoji, label
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "snapshot":
            self = .snapshot(
                messages: try c.decodeIfPresent([BotChatMessage].self, forKey: .messages) ?? [],
                typing: try c.decodeIfPresent(Bool.self, forKey: .typing) ?? false,
                activity: try c.decodeIfPresent(String.self, forKey: .activity))
        case "message":
            self = .message(try c.decode(BotChatMessage.self, forKey: .message))
        case "reaction":
            self = .reaction(
                messageId: try c.decode(String.self, forKey: .messageId),
                emoji: try c.decode(String.self, forKey: .emoji))
        case "typing":
            self = .typing(try c.decode(Bool.self, forKey: .typing))
        case "activity":
            self = .activity(try c.decodeIfPresent(String.self, forKey: .label))
        case "error":
            self = .error(try c.decode(String.self, forKey: .message))
        default:
            self = .unknown
        }
    }
}

public enum AutomationTriggerKind: String, Codable, Equatable, Sendable, CaseIterable {
    case webhook
    case schedule
}

public enum AutomationStatus: String, Codable, Equatable, Sendable {
    case running
    case done
    case failed
}

public struct Automation: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var projectId: String
    public var projectName: String
    public var runtimeId: String
    public var name: String
    public var triggerKind: AutomationTriggerKind
    public var cron: String?
    public var timezone: String?
    public var webhookPath: String?
    public var webhookHint: String?
    public var prompt: String
    public var enabled: Bool
    public var nextRunAt: String?
    public var lastRunAt: String?
    public var lastStatus: AutomationStatus?
    public var lastThreadId: String?
    public var createdAt: String
    public var updatedAt: String
}

public struct AutomationCreated: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var projectId: String
    public var projectName: String
    public var runtimeId: String
    public var name: String
    public var triggerKind: AutomationTriggerKind
    public var cron: String?
    public var timezone: String?
    public var webhookPath: String?
    public var webhookHint: String?
    public var prompt: String
    public var enabled: Bool
    public var nextRunAt: String?
    public var lastRunAt: String?
    public var lastStatus: AutomationStatus?
    public var lastThreadId: String?
    public var createdAt: String
    public var updatedAt: String
    public var webhookToken: String?
    public var webhookUrlPath: String?
}

public struct AutomationRun: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var automationId: String
    public var threadId: String?
    public var triggerSummary: String
    public var status: AutomationStatus
    public var error: String?
    public var createdAt: String
    public var finishedAt: String?
}

public struct CreateAutomationInput: Encodable, Sendable {
    public var name: String
    public var projectId: String
    public var runtimeId: String
    public var triggerKind: AutomationTriggerKind
    public var cron: String?
    public var prompt: String

    public init(
        name: String,
        projectId: String,
        runtimeId: String,
        triggerKind: AutomationTriggerKind,
        cron: String? = nil,
        prompt: String
    ) {
        self.name = name
        self.projectId = projectId
        self.runtimeId = runtimeId
        self.triggerKind = triggerKind
        self.cron = cron
        self.prompt = prompt
    }
}

public enum MemoryScope: String, Codable, Equatable, Hashable, Sendable {
    case personal
    case project
    case bot
}

public struct MemoryNote: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var scope: MemoryScope
    public var projectId: String?
    public var botId: String?
    public var name: String
    public var description: String
    public var body: String
    public var updatedAt: String

    public init(
        id: String,
        scope: MemoryScope,
        projectId: String? = nil,
        botId: String? = nil,
        name: String,
        description: String,
        body: String,
        updatedAt: String
    ) {
        self.id = id
        self.scope = scope
        self.projectId = projectId
        self.botId = botId
        self.name = name
        self.description = description
        self.body = body
        self.updatedAt = updatedAt
    }
}

public enum MemoryEventAction: String, Codable, Equatable, Sendable {
    case created
    case updated
    case removed
    case renamed
}

public enum MemoryEventSource: String, Codable, Equatable, Sendable {
    case person
    case thread
    case bot
    case app
}

public struct MemoryEvent: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var scope: MemoryScope
    public var projectId: String?
    public var botId: String?
    public var name: String
    public var action: MemoryEventAction
    public var from: String?
    public var source: MemoryEventSource
    public var threadId: String?
    public var at: String

    public init(
        id: String,
        scope: MemoryScope,
        projectId: String? = nil,
        botId: String? = nil,
        name: String,
        action: MemoryEventAction,
        from: String? = nil,
        source: MemoryEventSource,
        threadId: String? = nil,
        at: String
    ) {
        self.id = id
        self.scope = scope
        self.projectId = projectId
        self.botId = botId
        self.name = name
        self.action = action
        self.from = from
        self.source = source
        self.threadId = threadId
        self.at = at
    }
}

public struct CreateMemoryNoteInput: Encodable, Sendable {
    public var scope: MemoryScope
    public var projectId: String?
    public var botId: String?
    public var name: String
    public var body: String

    public init(
        scope: MemoryScope,
        projectId: String? = nil,
        botId: String? = nil,
        name: String,
        body: String
    ) {
        self.scope = scope
        self.projectId = projectId
        self.botId = botId
        self.name = name
        self.body = body
    }
}

public struct UpdateMemoryNoteInput: Encodable, Sendable {
    public var name: String?
    public var body: String?

    public init(name: String? = nil, body: String? = nil) {
        self.name = name
        self.body = body
    }
}

public struct BuiltinSkill: Codable, Hashable, Sendable {
    public var name: String
    public var description: String

    public init(name: String, description: String) {
        self.name = name
        self.description = description
    }
}

public struct Skill: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var description: String
    public var enabled: Bool
    public var digest: String
    public var size: Int
    public var fileCount: Int
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String,
        name: String,
        description: String,
        enabled: Bool,
        digest: String,
        size: Int,
        fileCount: Int,
        createdAt: String,
        updatedAt: String
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.enabled = enabled
        self.digest = digest
        self.size = size
        self.fileCount = fileCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct SkillUploadFile: Codable, Hashable, Sendable {
    public var path: String
    public var data: String

    public init(path: String, data: String) {
        self.path = path
        self.data = data
    }
}

public struct SkillChoice: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var folder: String

    public var id: String { folder }

    public init(name: String, folder: String) {
        self.name = name
        self.folder = folder
    }
}

public enum SkillInstallResult: Decodable, Hashable, Sendable {
    case installed(Skill)
    case choose([SkillChoice])

    private enum CodingKeys: String, CodingKey {
        case status
        case skill
        case choices
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let status = try container.decode(String.self, forKey: .status)
        switch status {
        case "installed":
            self = .installed(try container.decode(Skill.self, forKey: .skill))
        case "choose":
            self = .choose(try container.decode([SkillChoice].self, forKey: .choices))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .status,
                in: container,
                debugDescription: "Unknown skill install status: \(status)"
            )
        }
    }
}

public struct UploadSkillInput: Encodable, Sendable {
    public var files: [SkillUploadFile]

    public init(files: [SkillUploadFile]) {
        self.files = files
    }
}

public struct InstallSkillInput: Encodable, Sendable {
    public var source: String
    public var folder: String?

    public init(source: String, folder: String? = nil) {
        self.source = source
        self.folder = folder
    }
}

public struct UpdateSkillInput: Encodable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) {
        self.enabled = enabled
    }
}

public enum McpTarget: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case all
    case bots
    case threads

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "Bots and threads"
        case .bots: return "Bots only"
        case .threads: return "Threads only"
        }
    }
}

public struct McpServer: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var slug: String
    public var url: String
    public var headerNames: [String]
    public var target: McpTarget
    public var enabled: Bool
    public var allowLocal: Bool
    public var lastError: String?
    public var lastUsedAt: String?
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String,
        name: String,
        slug: String,
        url: String,
        headerNames: [String],
        target: McpTarget,
        enabled: Bool,
        allowLocal: Bool,
        lastError: String? = nil,
        lastUsedAt: String? = nil,
        createdAt: String,
        updatedAt: String
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.url = url
        self.headerNames = headerNames
        self.target = target
        self.enabled = enabled
        self.allowLocal = allowLocal
        self.lastError = lastError
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct McpHeaderInput: Encodable, Hashable, Sendable {
    public var name: String
    public var value: String?

    public init(name: String, value: String?) {
        self.name = name
        self.value = value
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(value, forKey: .value)
    }
}

public struct McpServerInput: Encodable, Sendable {
    public var name: String
    public var url: String
    public var target: McpTarget
    public var allowLocal: Bool
    public var headers: [McpHeaderInput]

    public init(
        name: String,
        url: String,
        target: McpTarget,
        allowLocal: Bool,
        headers: [McpHeaderInput]
    ) {
        self.name = name
        self.url = url
        self.target = target
        self.allowLocal = allowLocal
        self.headers = headers
    }
}

public struct McpServerEnabledInput: Encodable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) {
        self.enabled = enabled
    }
}

public enum AccessPermission: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case read
    case change
    case destructive

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .read: return "Read"
        case .change: return "Change"
        case .destructive: return "Destructive"
        }
    }

    public var description: String {
        switch self {
        case .read: return "See threads, projects, runners, bots, memory and the rest."
        case .change: return "Create and change things, and send agents their tasks."
        case .destructive: return "Delete things and ship pull requests. Hard to undo."
        }
    }
}

public struct AccessToken: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var hint: String
    public var permissions: [AccessPermission]
    public var lastUsedAt: String?
    public var createdAt: String

    public init(
        id: String,
        name: String,
        hint: String,
        permissions: [AccessPermission],
        lastUsedAt: String? = nil,
        createdAt: String
    ) {
        self.id = id
        self.name = name
        self.hint = hint
        self.permissions = permissions
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
    }
}

public struct AccessTokenCreated: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var hint: String
    public var token: String
    public var permissions: [AccessPermission]
    public var lastUsedAt: String?
    public var createdAt: String

    public init(
        id: String,
        name: String,
        hint: String,
        token: String,
        permissions: [AccessPermission],
        lastUsedAt: String? = nil,
        createdAt: String
    ) {
        self.id = id
        self.name = name
        self.hint = hint
        self.token = token
        self.permissions = permissions
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
    }
}

public struct AccessTokenInput: Encodable, Sendable {
    public var name: String
    public var permissions: [AccessPermission]

    public init(name: String, permissions: [AccessPermission]) {
        self.name = name
        self.permissions = permissions
    }
}

public enum WebhookStatus: String, Codable, Hashable, Sendable {
    case delivered
    case busy
    case failed
}

public struct Webhook: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var hint: String
    public var path: String
    public var enabled: Bool
    public var lastDeliveryAt: String?
    public var lastStatus: WebhookStatus?
    public var createdAt: String

    public init(
        id: String,
        name: String,
        hint: String,
        path: String,
        enabled: Bool,
        lastDeliveryAt: String? = nil,
        lastStatus: WebhookStatus? = nil,
        createdAt: String
    ) {
        self.id = id
        self.name = name
        self.hint = hint
        self.path = path
        self.enabled = enabled
        self.lastDeliveryAt = lastDeliveryAt
        self.lastStatus = lastStatus
        self.createdAt = createdAt
    }
}

public struct WebhookCreated: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var hint: String
    public var path: String
    public var enabled: Bool
    public var lastDeliveryAt: String?
    public var lastStatus: WebhookStatus?
    public var createdAt: String
    public var token: String
    public var urlPath: String

    public init(
        id: String,
        name: String,
        hint: String,
        path: String,
        enabled: Bool,
        lastDeliveryAt: String? = nil,
        lastStatus: WebhookStatus? = nil,
        createdAt: String,
        token: String,
        urlPath: String
    ) {
        self.id = id
        self.name = name
        self.hint = hint
        self.path = path
        self.enabled = enabled
        self.lastDeliveryAt = lastDeliveryAt
        self.lastStatus = lastStatus
        self.createdAt = createdAt
        self.token = token
        self.urlPath = urlPath
    }
}

public struct CreateWebhookInput: Encodable, Sendable {
    public var name: String

    public init(name: String) {
        self.name = name
    }
}

public struct UpdateWebhookInput: Encodable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) {
        self.enabled = enabled
    }
}
