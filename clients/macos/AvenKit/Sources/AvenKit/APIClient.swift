import Foundation

public enum APIError: Error, LocalizedError, Equatable {
    case http(status: Int, message: String)
    case invalidServer
    case missingToken

    public var errorDescription: String? {
        switch self {
        case .http(_, let message): return message
        case .invalidServer: return "That doesn't look like a server address"
        case .missingToken: return "The server did not return a session"
        }
    }

    public var isUnauthorized: Bool {
        if case .http(401, _) = self { return true }
        return false
    }
}

/// Talks to the control plane. Paths have no `/api` prefix (that exists only in the web app's dev
/// proxy). A token authenticates every call once the user has signed in.
public final class APIClient: @unchecked Sendable {
    public let baseURL: URL
    public var token: String?
    private let session: URLSession

    /// No cookies: the app authenticates with its bearer token alone. The shared session would
    /// keep a cookie from sign-in, and the server then (rightly) wants an `Origin` header that a
    /// native client has no honest value for.
    public static func cookielessSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }

    public init(baseURL: URL, token: String? = nil, session: URLSession = APIClient.cookielessSession()) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    /// Accepts what a person types: `localhost:8000`, `https://aven.example.com/`. A server that is not
    /// local and has no port or path is the platform's address, whose API is under `/api`.
    public static func normalize(server: String) throws -> URL {
        var text = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw APIError.invalidServer }
        if !text.contains("://") {
            let local = text.hasPrefix("localhost") || text.hasPrefix("127.0.0.1")
            text = (local ? "http://" : "https://") + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let host = url.host else { throw APIError.invalidServer }
        let local = host == "localhost" || host == "127.0.0.1"
        if !local && url.port == nil && url.path.isEmpty {
            return url.appendingPathComponent("api")
        }
        return url
    }

    // MARK: Sign in

    /// Signs in (or up) and returns the bearer token the server hands back in `set-auth-token`.
    public func signIn(email: String, password: String, name: String? = nil) async throws -> String {
        let path = name == nil ? "/auth/sign-in/email" : "/auth/sign-up/email"
        var body: [String: String] = ["email": email, "password": password]
        if let name { body["name"] = name }
        let (_, response) = try await send(path, method: "POST", body: body, authenticated: false)
        guard let token = response.value(forHTTPHeaderField: "set-auth-token"), !token.isEmpty else {
            throw APIError.missingToken
        }
        self.token = token
        return token
    }

    /// Exchanges a one-time QR pairing code for a bearer session token.
    public func exchangePairingCode(_ code: String) async throws -> String {
        let (data, response) = try await send(
            "/mobile-pair/exchange", method: "POST", body: ["code": code], authenticated: false)
        let headerToken = response.value(forHTTPHeaderField: "set-auth-token")
        let bodyToken = try? JSONDecoder().decode(PairingExchangeResponse.self, from: data).token
        guard let token = headerToken ?? bodyToken, !token.isEmpty else {
            throw APIError.missingToken
        }
        self.token = token
        return token
    }

    public func signOut() async {
        _ = try? await send("/auth/sign-out", method: "POST", body: [String: String]())
        self.token = nil
    }

    // MARK: Resources

    public func session() async throws -> SessionInfo { try await get("/auth/get-session") }
    public func activeMember() async throws -> ActiveMember? {
        try await get("/auth/organization/get-active-member")
    }
    public func fullOrganization() async throws -> FullOrganization {
        try await get("/auth/organization/get-full-organization")
    }
    public func inviteMember(email: String, role: String) async throws -> CreatedInvitation {
        struct Body: Encodable { var email: String; var role: String }
        return try await post("/auth/organization/invite-member", body: Body(email: email, role: role))
    }
    public func cancelInvitation(id: String) async throws {
        struct Body: Encodable { var invitationId: String }
        _ = try await send("/auth/organization/cancel-invitation", method: "POST", body: Body(invitationId: id))
    }
    public func removeMember(id: String) async throws {
        struct Body: Encodable { var memberIdOrEmail: String }
        _ = try await send("/auth/organization/remove-member", method: "POST", body: Body(memberIdOrEmail: id))
    }
    public func projects() async throws -> [Project] { try await get("/projects") }
    public func bots() async throws -> [Bot] { try await get("/bots") }
    public func runtimes() async throws -> [Runtime] { try await get("/runtimes") }
    public func createRuntime(name: String) async throws -> CreatedRuntime {
        struct Body: Encodable { var name: String }
        return try await post("/runtimes", body: Body(name: name))
    }
    public func renameRuntime(id: String, name: String) async throws -> Runtime {
        struct Body: Encodable { var name: String }
        return try await patch("/runtimes/\(id)", body: Body(name: name))
    }
    public func setRuntimeGithubMode(id: String, githubMode: String) async throws -> Runtime {
        struct Body: Encodable { var githubMode: String }
        return try await patch("/runtimes/\(id)/github", body: Body(githubMode: githubMode))
    }
    public func rotateRuntime(id: String) async throws -> CreatedRuntime {
        struct Empty: Encodable {}
        return try await post("/runtimes/\(id)/rotate", body: Empty())
    }
    public func updateRuntime(id: String, release: String? = nil) async throws -> RuntimeUpdateResponse {
        struct Body: Encodable { var release: String? }
        return try await post("/runtimes/\(id)/update", body: Body(release: release))
    }
    public func revokeRuntime(id: String) async throws {
        _ = try await send("/runtimes/\(id)", method: "DELETE")
    }
    public func threads() async throws -> [ThreadSummary] { try await get("/threads") }
    public func personalVariables() async throws -> [Variable] { try await get("/variables/personal") }
    public func personalVariableHistory() async throws -> [VariableEvent] {
        try await get("/variables/personal/history")
    }
    public func setPersonalVariable(name: String, value: String, secret: Bool) async throws {
        struct Body: Encodable { var value: String; var secret: Bool }
        _ = try await send("/variables/personal/\(name)", method: "PUT", body: Body(value: value, secret: secret))
    }
    public func removePersonalVariable(name: String) async throws {
        _ = try await send("/variables/personal/\(name)", method: "DELETE")
    }
    public func profileStats() async throws -> ProfileStats { try await get("/profile/stats") }
    public func automations() async throws -> [Automation] { try await get("/automations") }
    public func createAutomation(_ input: CreateAutomationInput) async throws -> AutomationCreated {
        try await post("/automations", body: input)
    }
    public func setAutomationEnabled(id: String, enabled: Bool) async throws -> Automation {
        struct Patch: Encodable { var enabled: Bool }
        let (data, _) = try await send("/automations/\(id)", method: "PATCH", body: Patch(enabled: enabled))
        return try JSONDecoder().decode(Automation.self, from: data)
    }
    public func deleteAutomation(id: String) async throws {
        _ = try await send("/automations/\(id)", method: "DELETE")
    }
    public func triggerAutomation(id: String) async throws -> AutomationRun {
        struct Empty: Encodable {}
        return try await post("/automations/\(id)/trigger", body: Empty())
    }
    public func automationRuns(id: String) async throws -> [AutomationRun] {
        try await get("/automations/\(id)/runs")
    }
    public func thread(id: String) async throws -> ThreadDetail { try await get("/threads/\(id)") }
    public func platformConfig() async throws -> PlatformConfig {
        try await get("/platform/config")
    }

    public func providers() async throws -> [ProviderSummary] { try await get("/providers") }

    public func models(providerId: String) async throws -> ProviderModels {
        try await get("/providers/\(providerId)/models")
    }

    public func listProviderModels(
        kind: String,
        apiKey: String? = nil,
        baseUrl: String? = nil
    ) async throws -> ListedModels {
        struct Body: Encodable {
            var kind: String
            var apiKey: String?
            var baseUrl: String?
        }
        return try await post("/providers/models", body: Body(kind: kind, apiKey: apiKey, baseUrl: baseUrl))
    }

    public func createProvider(
        kind: String,
        name: String,
        apiKey: String? = nil,
        baseUrl: String? = nil,
        modelId: String? = nil
    ) async throws -> ProviderSummary {
        struct Body: Encodable {
            var kind: String
            var name: String
            var apiKey: String?
            var baseUrl: String?
            var modelId: String?
        }
        return try await post(
            "/providers",
            body: Body(kind: kind, name: name, apiKey: apiKey, baseUrl: baseUrl, modelId: modelId)
        )
    }

    public func updateProvider(
        id: String,
        name: String? = nil,
        apiKey: String? = nil,
        baseUrl: String? = nil,
        modelId: String? = nil,
        isDefault: Bool? = nil
    ) async throws -> ProviderSummary {
        struct Body: Encodable {
            var name: String?
            var apiKey: String?
            var baseUrl: String?
            var modelId: String?
            var isDefault: Bool?
        }
        return try await patch(
            "/providers/\(id)",
            body: Body(
                name: name,
                apiKey: apiKey,
                baseUrl: baseUrl,
                modelId: modelId,
                isDefault: isDefault
            )
        )
    }

    public func deleteProvider(id: String) async throws {
        _ = try await send("/providers/\(id)", method: "DELETE")
    }

    public func startCodexDevice() async throws -> CodexDeviceCode {
        struct Empty: Encodable {}
        return try await post("/providers/codex-device", body: Empty())
    }

    public func pollCodexDevice(
        deviceAuthId: String,
        userCode: String,
        providerId: String? = nil,
        modelId: String? = nil
    ) async throws -> CodexDevicePollResponse {
        struct Body: Encodable {
            var deviceAuthId: String
            var userCode: String
            var providerId: String?
            var modelId: String?
        }
        return try await post(
            "/providers/codex-device/poll",
            body: Body(
                deviceAuthId: deviceAuthId,
                userCode: userCode,
                providerId: providerId,
                modelId: modelId
            )
        )
    }

    public func earlierMessages(threadId: String, before: Int) async throws -> ThreadMessagesPage {
        try await get("/threads/\(threadId)/messages?before=\(before)")
    }

    public func createThread(
        projectId: String,
        title: String? = nil,
        runtimeId: String? = nil,
        providerId: String? = nil
    ) async throws -> ThreadSummary {
        var body: [String: String] = ["projectId": projectId]
        if let title { body["title"] = title }
        if let runtimeId { body["runtimeId"] = runtimeId }
        if let providerId { body["providerId"] = providerId }
        return try await post("/threads", body: body)
    }

    /// Starts a run. The run's progress arrives on `events(threadId:)`.
    public func send(
        prompt: String,
        threadId: String,
        providerId: String? = nil,
        modelId: String? = nil,
        reasoningEffort: String? = nil,
        attachments: [AttachmentUpload]? = nil
    ) async throws {
        let body = SendMessageBody(
            prompt: prompt,
            providerId: providerId,
            modelId: modelId,
            reasoningEffort: reasoningEffort,
            attachments: attachments?.isEmpty == true ? nil : attachments
        )
        _ = try await send("/threads/\(threadId)/messages", method: "POST", body: body)
    }

    public func answer(
        threadId: String,
        answers: [QuestionAnswer],
        providerId: String? = nil,
        modelId: String? = nil,
        reasoningEffort: String? = nil
    ) async throws {
        let body = AnswerQuestionBody(
            answers: answers,
            providerId: providerId,
            modelId: modelId,
            reasoningEffort: reasoningEffort)
        _ = try await send("/threads/\(threadId)/answer", method: "POST", body: body)
    }

    public func updateThread(
        threadId: String,
        title: String? = nil,
        state: String? = nil,
        visibility: String? = nil
    ) async throws {
        var body: [String: String] = [:]
        if let title { body["title"] = title }
        if let state { body["state"] = state }
        if let visibility { body["visibility"] = visibility }
        _ = try await send("/threads/\(threadId)", method: "PATCH", body: body)
    }

    public func pinThread(threadId: String, pinned: Bool) async throws {
        _ = try await send("/threads/\(threadId)/pin", method: pinned ? "PUT" : "DELETE")
    }

    public func cancel(threadId: String) async throws {
        _ = try await send("/threads/\(threadId)/cancel", method: "POST", body: [String: String]())
    }

    // MARK: Bots

    public func updateBot(id: String, patch: BotPatch) async throws -> Bot {
        let (data, _) = try await send("/bots/\(id)", method: "PATCH", body: patch)
        return try JSONDecoder().decode(Bot.self, from: data)
    }

    public func deleteBot(id: String) async throws {
        _ = try await send("/bots/\(id)", method: "DELETE")
    }

    public func markBotRead(id: String) async throws {
        _ = try await send("/bots/\(id)/read", method: "POST", body: [String: String]())
    }

    public func sendBotMessage(botId: String, text: String, quoteId: String? = nil) async throws {
        var body: [String: String] = ["text": text]
        if let quoteId { body["quote"] = quoteId }
        _ = try await send("/bots/\(botId)/messages", method: "POST", body: body)
    }

    public func botEvents(botId: String) -> AsyncThrowingStream<BotEvent, Error> {
        sseStream(path: "/bots/\(botId)/events")
    }

    public func workingBots() -> AsyncThrowingStream<Set<String>, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await ids in sseStream(path: "/bots/working") as AsyncThrowingStream<[String], Error> {
                        continuation.yield(Set(ids))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Memory

    public func memoryNotes() async throws -> [MemoryNote] {
        try await get("/memory")
    }

    public func memoryHistory() async throws -> [MemoryEvent] {
        try await get("/memory/history")
    }

    @discardableResult
    public func createMemoryNote(_ input: CreateMemoryNoteInput) async throws -> MemoryNote {
        try await post("/memory", body: input)
    }

    @discardableResult
    public func updateMemoryNote(id: String, _ input: UpdateMemoryNoteInput) async throws -> MemoryNote {
        try await patch("/memory/\(id)", body: input)
    }

    public func deleteMemoryNote(id: String) async throws {
        _ = try await send("/memory/\(id)", method: "DELETE")
    }

    // MARK: Skills

    public func skills() async throws -> [Skill] {
        try await get("/skills")
    }

    public func builtinSkills() async throws -> [BuiltinSkill] {
        try await get("/skills/built-in")
    }

    @discardableResult
    public func uploadSkill(_ input: UploadSkillInput) async throws -> Skill {
        try await post("/skills", body: input)
    }

    public func installSkill(_ input: InstallSkillInput) async throws -> SkillInstallResult {
        try await post("/skills/install", body: input)
    }

    @discardableResult
    public func updateSkill(id: String, enabled: Bool) async throws -> Skill {
        try await patch("/skills/\(id)", body: UpdateSkillInput(enabled: enabled))
    }

    public func deleteSkill(id: String) async throws {
        _ = try await send("/skills/\(id)", method: "DELETE")
    }

    // MARK: MCP

    public var mcpEndpointURL: String {
        baseURL.appendingPathComponent("mcp").absoluteString
    }

    public func mcpServers() async throws -> [McpServer] {
        try await get("/mcp-servers")
    }

    @discardableResult
    public func createMcpServer(_ input: McpServerInput) async throws -> McpServer {
        try await post("/mcp-servers", body: input)
    }

    @discardableResult
    public func updateMcpServer(id: String, _ input: McpServerInput) async throws -> McpServer {
        try await patch("/mcp-servers/\(id)", body: input)
    }

    @discardableResult
    public func setMcpServerEnabled(id: String, enabled: Bool) async throws -> McpServer {
        try await patch("/mcp-servers/\(id)", body: McpServerEnabledInput(enabled: enabled))
    }

    public func deleteMcpServer(id: String) async throws {
        _ = try await send("/mcp-servers/\(id)", method: "DELETE")
    }

    public func accessTokens() async throws -> [AccessToken] {
        try await get("/mcp-access")
    }

    @discardableResult
    public func createAccessToken(_ input: AccessTokenInput) async throws -> AccessTokenCreated {
        try await post("/mcp-access", body: input)
    }

    public func deleteAccessToken(id: String) async throws {
        _ = try await send("/mcp-access/\(id)", method: "DELETE")
    }

    // MARK: Webhooks

    public func webhookAddress(for pathOrURLPath: String) -> String {
        let trimmed = pathOrURLPath.hasPrefix("/") ? String(pathOrURLPath.dropFirst()) : pathOrURLPath
        return baseURL.appendingPathComponent(trimmed).absoluteString
    }

    public func webhooks() async throws -> [Webhook] {
        try await get("/webhooks")
    }

    @discardableResult
    public func createWebhook(name: String) async throws -> WebhookCreated {
        try await post("/webhooks", body: CreateWebhookInput(name: name))
    }

    @discardableResult
    public func setWebhookEnabled(id: String, enabled: Bool) async throws -> Webhook {
        try await patch("/webhooks/\(id)", body: UpdateWebhookInput(enabled: enabled))
    }

    public func deleteWebhook(id: String) async throws {
        _ = try await send("/webhooks/\(id)", method: "DELETE")
    }

    // MARK: Run stream

    /// A snapshot first, then live events, until the connection ends or the task is cancelled.
    /// Dropping it never stops the agent. Reattach to see a run in progress.
    public func events(threadId: String) -> AsyncThrowingStream<RunEvent, Error> {
        sseStream(path: "/threads/\(threadId)/events")
    }

    private func sseStream<T: Decodable & Sendable>(path: String) -> AsyncThrowingStream<T, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = try makeRequest(path)
                    request.setValue("text/event-stream", forHTTPHeaderField: "accept")
                    request.timeoutInterval = 60  // the server pings every 5 seconds
                    let (bytes, response) = try await session.bytes(for: request)
                    try Self.check(response, data: nil)
                    var parser = ServerSentEventParser()
                    var splitter = LineSplitter()
                    let decoder = JSONDecoder()
                    for try await byte in bytes {
                        guard let line = splitter.feed(byte: byte),
                            let payload = parser.feed(line: line)
                        else { continue }
                        if let event = try? decoder.decode(T.self, from: Data(payload.utf8)) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Plumbing

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let (data, _) = try await send(path, method: "GET")
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func post<T: Decodable>(_ path: String, body: some Encodable) async throws -> T {
        let (data, _) = try await send(path, method: "POST", body: body)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func patch<T: Decodable>(_ path: String, body: some Encodable) async throws -> T {
        let (data, _) = try await send(path, method: "PATCH", body: body)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func makeRequest(_ path: String, authenticated: Bool = true) throws -> URLRequest {
        let url: URL
        if let queryStart = path.firstIndex(of: "?") {
            let route = String(path[..<queryStart])
            let query = String(path[path.index(after: queryStart)...])
            var components = URLComponents(
                url: baseURL.appendingPathComponent(route), resolvingAgainstBaseURL: false)
            components?.percentEncodedQuery = query
            url = components?.url ?? baseURL.appendingPathComponent(route)
        } else {
            url = baseURL.appendingPathComponent(path)
        }
        var request = URLRequest(url: url)
        if authenticated, let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization") }
        return request
    }

    @discardableResult
    private func send(
        _ path: String, method: String, body: (any Encodable)? = nil, authenticated: Bool = true
    ) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest(path, authenticated: authenticated)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.httpBody = try JSONEncoder().encode(AnyEncodable(body))
        }
        let (data, response) = try await session.data(for: request)
        return (data, try Self.check(response, data: data))
    }

    @discardableResult
    private static func check(_ response: URLResponse, data: Data?) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidServer }
        guard (200..<300).contains(http.statusCode) else {
            // The server answers expected errors with a short plain-text message.
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let message = (!text.isEmpty && text.count < 300) ? text : "Request failed (\(http.statusCode))"
            throw APIError.http(status: http.statusCode, message: message)
        }
        return http
    }
}

private struct PairingExchangeResponse: Decodable {
    var token: String
}

private struct SendMessageBody: Encodable {
    var prompt: String
    var providerId: String?
    var modelId: String?
    var reasoningEffort: String?
    var attachments: [AttachmentUpload]?
}

private struct AnswerQuestionBody: Encodable {
    var answers: [QuestionAnswer]
    var providerId: String?
    var modelId: String?
    var reasoningEffort: String?
}

private struct AnyEncodable: Encodable {
    let value: any Encodable
    init(_ value: any Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}
