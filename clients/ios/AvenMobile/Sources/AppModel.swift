import AvenKit
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    private static let serverKey = "aven.server"

    var server: String
    var session: SessionInfo?
    var threads: [ThreadSummary] = []
    var projects: [Project] = []
    var bots: [Bot] = []
    var workingBotIds: Set<String> = []
    var botLastMessages: [String: String] = [:]
    var runtimes: [Runtime] = []
    var runtimesLoaded = false
    var activeMember: ActiveMember?
    var members: [WorkspaceMember] = []
    var membersLoaded = false
    var providers: [ProviderSummary] = []
    var providersLoaded = false
    var providerModels: [String: ProviderModels] = [:]
    var platformConfig: PlatformConfig?
    var automations: [Automation] = []
    var automationsLoaded = false
    var memoryNotes: [MemoryNote] = []
    var memoryLoaded = false
    var skills: [Skill] = []
    var builtinSkills: [BuiltinSkill] = []
    var skillsLoaded = false
    var mcpServers: [McpServer] = []
    var mcpServersLoaded = false
    var mcpAccessTokens: [AccessToken] = []
    var mcpAccessTokensLoaded = false
    var webhooks: [Webhook] = []
    var webhooksLoaded = false
    var isPairing = false
    var pairingError: String?
    private(set) var client: APIClient?
    private let tokens = TokenStore()

    var isSignedIn: Bool { client != nil }

    var serverHost: String {
        URL(string: server)?.host ?? server
    }

    init() {
        server = UserDefaults.standard.string(forKey: Self.serverKey) ?? ""
        if let url = try? APIClient.normalize(server: server),
            let token = tokens.token(for: url.absoluteString)
        {
            client = APIClient(baseURL: url, token: token)
        }
    }

    func signIn(with rawPairingCode: String) async throws {
        guard !isPairing else { return }
        isPairing = true
        pairingError = nil
        defer { isPairing = false }

        let payload = try PairingPayload.parse(rawPairingCode)
        let candidate = APIClient(baseURL: payload.server)
        let token = try await candidate.exchangePairingCode(payload.code)
        try tokens.save(token, for: payload.server.absoluteString)
        UserDefaults.standard.set(payload.server.absoluteString, forKey: Self.serverKey)
        self.server = payload.server.absoluteString
        client = candidate
    }

    func handleIncomingURL(_ url: URL) async {
        guard !isSignedIn, !isPairing else { return }
        do {
            try await signIn(with: url.absoluteString)
        } catch {
            pairingError = error.localizedDescription
        }
    }

    func signOut() {
        let previous = client
        tokens.removeAll()
        client = nil
        session = nil
        threads = []
        projects = []
        bots = []
        workingBotIds = []
        botLastMessages = [:]
        runtimes = []
        runtimesLoaded = false
        activeMember = nil
        members = []
        membersLoaded = false
        providers = []
        providersLoaded = false
        providerModels = [:]
        platformConfig = nil
        memoryNotes = []
        memoryLoaded = false
        skills = []
        builtinSkills = []
        skillsLoaded = false
        mcpServers = []
        mcpServersLoaded = false
        mcpAccessTokens = []
        mcpAccessTokensLoaded = false
        webhooks = []
        webhooksLoaded = false
        pairingError = nil
        if let previous {
            Task { await previous.signOut() }
        }
    }

    func projectName(_ id: String) -> String {
        projects.first { $0.id == id }?.name ?? ""
    }

    func runtime(for id: String?) -> Runtime? {
        guard let id else { return nil }
        return runtimes.first { $0.id == id }
    }

    func thread(for id: String) -> ThreadSummary? {
        threads.first { $0.id == id }
    }

    var mainBot: Bot? {
        bots.first(where: \.isMain) ?? bots.first
    }

    func bot(for id: String?) -> Bot? {
        guard let id else { return mainBot }
        return bots.first { $0.id == id } ?? mainBot
    }

    func refresh() async {
        guard let client else { return }
        do {
            async let threadsTask = client.threads()
            async let projectsTask = client.projects()
            self.threads = try await threadsTask
            self.projects = try await projectsTask
        } catch let error as APIError where error.isUnauthorized {
            signOut()
            return
        } catch {
        }

        async let botsTask = try? client.bots()
        async let runtimesTask = try? client.runtimes()
        async let providersTask = try? client.providers()
        async let platformConfigTask = try? client.platformConfig()
        async let automationsTask = try? client.automations()
        async let sessionTask = try? client.session()
        async let activeMemberTask = try? client.activeMember()
        if let loadedBots = await botsTask { bots = loadedBots }
        if let loadedRuntimes = await runtimesTask {
            runtimes = loadedRuntimes
            runtimesLoaded = true
        }
        if let loadedConfig = await platformConfigTask { platformConfig = loadedConfig }
        if let loadedProviders = await providersTask {
            providers = loadedProviders
            providersLoaded = true
            Task { await loadProviderCatalogs(for: loadedProviders, using: client) }
        }
        if let loadedAutomations = await automationsTask {
            automations = loadedAutomations
            automationsLoaded = true
        }
        if let loadedSession = await sessionTask { session = loadedSession }
        if let loadedMember = await activeMemberTask { activeMember = loadedMember }
    }

    func startThread(
        projectId: String,
        runtimeId: String?,
        prompt: String,
        providerId: String? = nil,
        modelId: String? = nil,
        reasoningEffort: String? = nil
    ) async throws -> ThreadSummary {
        guard let client else { throw APIError.missingToken }
        let created = try await client.createThread(
            projectId: projectId, runtimeId: runtimeId, providerId: providerId)
        try await client.send(
            prompt: prompt,
            threadId: created.id,
            providerId: providerId,
            modelId: modelId,
            reasoningEffort: reasoningEffort)
        await refresh()
        return threads.first { $0.id == created.id } ?? created
    }

    func togglePin(_ thread: ThreadSummary) async {
        guard let client else { return }
        let nextPinned = !thread.isPinned
        if let idx = threads.firstIndex(where: { $0.id == thread.id }) {
            threads[idx].pinnedAt = nextPinned ? ISO8601DateFormatter().string(from: Date()) : nil
        }
        try? await client.pinThread(threadId: thread.id, pinned: nextPinned)
        await refresh()
    }

    func setArchived(_ thread: ThreadSummary, archived: Bool) async {
        guard let client else { return }
        if let idx = threads.firstIndex(where: { $0.id == thread.id }) {
            threads[idx].state = archived ? "archived" : "open"
        }
        try? await client.updateThread(threadId: thread.id, state: archived ? "archived" : "open")
        await refresh()
    }

    func renameThread(_ thread: ThreadSummary, title: String) async {
        guard let client else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? await client.updateThread(threadId: thread.id, title: trimmed)
        await refresh()
    }

    func updateBot(id: String, patch: BotPatch) async throws -> Bot {
        guard let client else { throw APIError.missingToken }
        let updated = try await client.updateBot(id: id, patch: patch)
        if let idx = bots.firstIndex(where: { $0.id == id }) {
            bots[idx] = updated
        }
        return updated
    }

    func deleteBot(id: String) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.deleteBot(id: id)
        bots.removeAll { $0.id == id }
    }

    func createAutomation(_ input: CreateAutomationInput) async throws -> AutomationCreated {
        guard let client else { throw APIError.missingToken }
        let created = try await client.createAutomation(input)
        await refresh()
        return created
    }

    func setAutomationEnabled(_ automation: Automation, enabled: Bool) async {
        guard let client else { return }
        if let updated = try? await client.setAutomationEnabled(id: automation.id, enabled: enabled),
           let idx = automations.firstIndex(where: { $0.id == updated.id }) {
            automations[idx] = updated
        }
        await refresh()
    }

    func deleteAutomation(_ automation: Automation) async {
        guard let client else { return }
        try? await client.deleteAutomation(id: automation.id)
        automations.removeAll { $0.id == automation.id }
        await refresh()
    }

    func triggerAutomation(_ automation: Automation) async throws -> AutomationRun {
        guard let client else { throw APIError.missingToken }
        let run = try await client.triggerAutomation(id: automation.id)
        await refresh()
        return run
    }

    func fetchAutomationRuns(id: String) async -> [AutomationRun] {
        guard let client else { return [] }
        return (try? await client.automationRuns(id: id)) ?? []
    }

    func observeWorkingBots() async {
        guard let client else { return }
        while !Task.isCancelled {
            do {
                for try await ids in client.workingBots() {
                    if Task.isCancelled { break }
                    workingBotIds = ids
                }
            } catch {
                if Task.isCancelled { break }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func modelLabel(for provider: ProviderSummary) -> String? {
        guard let modelId = provider.modelId else { return nil }
        return providerModels[provider.id]?.labels?[modelId] ?? modelId
    }

    func modelLabel(providerId: String, modelId: String) -> String {
        providerModels[providerId]?.labels?[modelId] ?? modelId
    }

    func makeDefaultProvider(_ provider: ProviderSummary) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.updateProvider(id: provider.id, isDefault: true)
        await refresh()
    }

    func removeProvider(_ provider: ProviderSummary) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.deleteProvider(id: provider.id)
        providerModels.removeValue(forKey: provider.id)
        await refresh()
    }

    @discardableResult
    func refetchProviderModels(_ provider: ProviderSummary) async throws -> ProviderModels {
        guard let client else { throw APIError.missingToken }
        let result = try await client.models(providerId: provider.id)
        providerModels[provider.id] = result
        return result
    }

    @discardableResult
    func updateBot(_ bot: Bot, patch: BotPatch) async throws -> Bot {
        try await updateBot(id: bot.id, patch: patch)
    }

    var memorySections: [MemoryFolderSection] {
        MemoryCatalog.sections(notes: memoryNotes, projects: projects, bots: bots)
    }

    func loadMemory() async throws {
        guard let client else { throw APIError.missingToken }
        let notes = try await client.memoryNotes()
        guard self.client != nil else { return }
        memoryNotes = notes
        memoryLoaded = true
    }

    func createMemoryNote(folder: MemoryFolderTarget, name: String, body: String) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.createMemoryNote(
            CreateMemoryNoteInput(
                scope: folder.scope,
                projectId: folder.projectId,
                botId: folder.botId,
                name: name,
                body: body
            )
        )
        try await loadMemory()
    }

    func updateMemoryNote(_ note: MemoryNote, name: String, body: String) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.updateMemoryNote(id: note.id, UpdateMemoryNoteInput(name: name, body: body))
        try await loadMemory()
    }

    func deleteMemoryNote(_ note: MemoryNote) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.deleteMemoryNote(id: note.id)
        try await loadMemory()
    }

    func loadMemoryHistory() async throws -> [MemoryEvent] {
        guard let client else { throw APIError.missingToken }
        return try await client.memoryHistory()
    }

    func loadSkills() async throws {
        guard let client else { throw APIError.missingToken }
        async let personal = client.skills()
        async let builtin = client.builtinSkills()
        let (loadedPersonal, loadedBuiltin) = try await (personal, builtin)
        guard self.client != nil else { return }
        skills = loadedPersonal
        builtinSkills = loadedBuiltin
        skillsLoaded = true
    }

    @discardableResult
    func uploadSkill(files: [SkillUploadFile]) async throws -> Skill {
        guard let client else { throw APIError.missingToken }
        let saved = try await client.uploadSkill(UploadSkillInput(files: files))
        try await loadSkills()
        return saved
    }

    func installSkill(source: String, folder: String? = nil) async throws -> SkillInstallResult {
        guard let client else { throw APIError.missingToken }
        let result = try await client.installSkill(InstallSkillInput(source: source, folder: folder))
        if case .installed = result {
            try await loadSkills()
        }
        return result
    }

    func setSkillEnabled(_ skill: Skill, enabled: Bool) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.updateSkill(id: skill.id, enabled: enabled)
        try await loadSkills()
    }

    func deleteSkill(_ skill: Skill) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.deleteSkill(id: skill.id)
        try await loadSkills()
    }

    var mcpEndpointURL: String {
        if let client {
            return client.mcpEndpointURL
        }
        return "\(server.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/mcp"
    }

    func loadMcpServers() async throws {
        guard let client else { throw APIError.missingToken }
        let loaded = try await client.mcpServers()
        guard self.client != nil else { return }
        mcpServers = loaded
        mcpServersLoaded = true
    }

    func createMcpServer(_ input: McpServerInput) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.createMcpServer(input)
        try await loadMcpServers()
    }

    func updateMcpServer(_ server: McpServer, input: McpServerInput) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.updateMcpServer(id: server.id, input)
        try await loadMcpServers()
    }

    func setMcpServerEnabled(_ server: McpServer, enabled: Bool) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.setMcpServerEnabled(id: server.id, enabled: enabled)
        try await loadMcpServers()
    }

    func deleteMcpServer(_ server: McpServer) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.deleteMcpServer(id: server.id)
        try await loadMcpServers()
    }

    func loadMcpAccessTokens() async throws {
        guard let client else { throw APIError.missingToken }
        let loaded = try await client.accessTokens()
        guard self.client != nil else { return }
        mcpAccessTokens = loaded
        mcpAccessTokensLoaded = true
    }

    func createMcpAccessToken(_ input: AccessTokenInput) async throws -> AccessTokenCreated {
        guard let client else { throw APIError.missingToken }
        let created = try await client.createAccessToken(input)
        try await loadMcpAccessTokens()
        return created
    }

    func deleteMcpAccessToken(_ token: AccessToken) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.deleteAccessToken(id: token.id)
        try await loadMcpAccessTokens()
    }

    func webhookAddress(for pathOrURLPath: String) -> String {
        if let client {
            return client.webhookAddress(for: pathOrURLPath)
        }
        let base = server.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let suffix = pathOrURLPath.hasPrefix("/") ? pathOrURLPath : "/\(pathOrURLPath)"
        return "\(base)\(suffix)"
    }

    func loadWebhooks() async throws {
        guard let client else { throw APIError.missingToken }
        let loaded = try await client.webhooks()
        guard self.client != nil else { return }
        webhooks = loaded
        webhooksLoaded = true
    }

    func createWebhook(name: String) async throws -> WebhookCreated {
        guard let client else { throw APIError.missingToken }
        let created = try await client.createWebhook(name: name)
        try await loadWebhooks()
        return created
    }

    func setWebhookEnabled(_ webhook: Webhook, enabled: Bool) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.setWebhookEnabled(id: webhook.id, enabled: enabled)
        try await loadWebhooks()
    }

    func loadRuntimes() async throws {
        guard let client else { throw APIError.missingToken }
        let loaded = try await client.runtimes()
        guard self.client != nil else { return }
        runtimes = loaded
        runtimesLoaded = true
    }

    func createRuntime(name: String) async throws -> CreatedRuntime {
        guard let client else { throw APIError.missingToken }
        let created = try await client.createRuntime(name: name)
        try await loadRuntimes()
        return created
    }

    func renameRuntime(_ runtime: Runtime, name: String) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.renameRuntime(id: runtime.id, name: name)
        try await loadRuntimes()
    }

    func setRuntimeGithubMode(_ runtime: Runtime, mode: String) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.setRuntimeGithubMode(id: runtime.id, githubMode: mode)
        try await loadRuntimes()
    }

    func rotateRuntime(_ runtime: Runtime) async throws -> CreatedRuntime {
        guard let client else { throw APIError.missingToken }
        let rotated = try await client.rotateRuntime(id: runtime.id)
        try await loadRuntimes()
        return rotated
    }

    func updateRuntime(_ runtime: Runtime) async throws {
        guard let client else { throw APIError.missingToken }
        _ = try await client.updateRuntime(id: runtime.id, release: runtime.updateTo)
        try await loadRuntimes()
    }

    func revokeRuntime(_ runtime: Runtime) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.revokeRuntime(id: runtime.id)
        try await loadRuntimes()
    }

    func isRuntimeOwnedByMe(_ runtime: Runtime) -> Bool {
        guard let userId = session?.user.id else { return false }
        return runtime.ownerId == userId
    }

    func canRenameRuntime(_ runtime: Runtime) -> Bool {
        if runtime.isControlPlane {
            return platformConfig?.isOwner == true
        }
        return isRuntimeOwnedByMe(runtime) || (activeMember?.isOwnerOrAdmin == true)
    }

    var canUpdateRuntimes: Bool {
        activeMember?.isOwnerOrAdmin == true
    }

    func loadMembers() async throws {
        guard let client else { throw APIError.missingToken }
        let org = try await client.fullOrganization()
        guard self.client != nil else { return }
        members = org.members
        membersLoaded = true
    }

    func inviteMember(email: String, role: String) async throws -> String {
        guard let client else { throw APIError.missingToken }
        let created = try await client.inviteMember(email: email, role: role)
        try? await loadMembers()
        return MembersFormatting.inviteLink(baseURL: client.baseURL, invitationId: created.id)
    }

    func removeMember(_ member: WorkspaceMember) async throws {
        guard let client else { throw APIError.missingToken }
        switch member.status {
        case .pending:
            try await client.cancelInvitation(id: member.id)
        case .active:
            try await client.removeMember(id: member.id)
        }
        try? await loadMembers()
    }

    func inviteLink(for invitationId: String) -> String {
        if let client {
            return MembersFormatting.inviteLink(baseURL: client.baseURL, invitationId: invitationId)
        }
        if let url = URL(string: server) {
            return MembersFormatting.inviteLink(baseURL: url, invitationId: invitationId)
        }
        return "\(server.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/accept-invitation/\(invitationId)"
    }

    func deleteWebhook(_ webhook: Webhook) async throws {
        guard let client else { throw APIError.missingToken }
        try await client.deleteWebhook(id: webhook.id)
        try await loadWebhooks()
    }

    private func loadProviderCatalogs(for list: [ProviderSummary], using client: APIClient) async {
        await withTaskGroup(of: (String, ProviderModels?).self) { group in
            for provider in list where providerModels[provider.id] == nil {
                group.addTask {
                    let result = try? await client.models(providerId: provider.id)
                    return (provider.id, result)
                }
            }
            for await (id, catalog) in group {
                guard self.client != nil else { return }
                if let catalog {
                    providerModels[id] = catalog
                }
            }
        }
    }
}
