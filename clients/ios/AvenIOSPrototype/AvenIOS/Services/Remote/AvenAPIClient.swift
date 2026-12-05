import Foundation

// Adapted from Aven's `clients/macos/AvenKit` (Apache-2.0, © Anvia).

enum AvenAPIError: Error, LocalizedError, Equatable {
    case http(status: Int, message: String)
    case invalidServer
    case missingToken

    var errorDescription: String? {
        switch self {
        case .http(_, let message): message
        case .invalidServer: "That doesn't look like a server address."
        case .missingToken: "The server did not return a session."
        }
    }

    var status: Int? {
        if case .http(let status, _) = self { return status }
        return nil
    }
}

/// Talks to an Aven control plane (`docs/products/0004-native-client-contract.md`). Paths have no
/// `/api` prefix; that exists only in the web app's dev proxy. Immutable, so it is `Sendable`:
/// signing in returns the token and the caller makes a new client with it.
struct AvenAPIClient: Sendable {
    let baseURL: URL
    let token: String?
    private let session: URLSession

    /// No cookies: the app authenticates with its bearer token alone. A cookie kept from sign-in
    /// would make the server ask for an `Origin` header a native client has no honest value for.
    static func cookielessSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }

    init(baseURL: URL, token: String? = nil, session: URLSession = AvenAPIClient.cookielessSession()) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    func with(token: String?) -> AvenAPIClient {
        AvenAPIClient(baseURL: baseURL, token: token, session: session)
    }

    /// Accepts what a person types: `localhost:8000`, `https://aven.example.com/`. A server that is not
    /// local and has no port or path is the platform's address, whose API is under `/api`.
    static func normalize(server: String) throws -> URL {
        var text = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AvenAPIError.invalidServer }
        if !text.contains("://") {
            let local = text.hasPrefix("localhost") || text.hasPrefix("127.0.0.1")
            text = (local ? "http://" : "https://") + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let host = url.host, !host.isEmpty else { throw AvenAPIError.invalidServer }
        let local = host == "localhost" || host == "127.0.0.1"
        if !local && url.port == nil && url.path.isEmpty {
            return url.appendingPathComponent("api")
        }
        return url
    }

    // MARK: Sign in

    /// Signs in and returns the bearer token the server hands back in `set-auth-token`.
    func signIn(email: String, password: String) async throws -> String {
        try await emailSession("/auth/sign-in/email", body: ["email": email, "password": password])
    }

    func signUp(name: String, email: String, password: String) async throws -> String {
        try await emailSession("/auth/sign-up/email", body: ["name": name, "email": email, "password": password])
    }

    private func emailSession(_ path: String, body: [String: String]) async throws -> String {
        let (_, response) = try await send(path, method: "POST", body: body, authenticated: false)
        guard let token = response.value(forHTTPHeaderField: "set-auth-token"), !token.isEmpty else {
            throw AvenAPIError.missingToken
        }
        return token
    }

    /// The signed-in user, from `GET /auth/get-session` (`{ session, user }`).
    func currentUser() async throws -> WireUser? {
        try await authSession()?.user
    }

    func authSession() async throws -> WireAuthSession? { try await get("/auth/get-session") }

    func organizations() async throws -> [Organization] { try await get("/auth/organization/list") }

    func setActiveOrganization(_ id: String) async throws {
        try await send("/auth/organization/set-active", method: "POST", body: ["organizationId": id])
    }

    /// Ends this token's session on the server.
    func signOut() async throws {
        try await send("/auth/sign-out", method: "POST", body: [String: String]())
    }

    // MARK: Resources

    func projects() async throws -> [WireProject] { try await get("/projects") }
    func runtimes() async throws -> [WireRuntime] { try await get("/runtimes") }
    func threads() async throws -> [WireThread] { try await get("/threads") }
    func thread(id: String) async throws -> WireThreadDetail { try await get("/threads/\(id)") }

    func mentions() async throws -> [WireThreadMention] { try await get("/threads/mentions") }

    func mentionedThreadIDs() async throws -> [String] { try await get("/threads/mentioned") }

    func markMentionsRead(threadId: String?) async throws {
        let path = threadId.map { "/threads/\($0)/mentions/seen" } ?? "/threads/mentions/read"
        try await send(path, method: "POST", body: [String: String]())
    }

    /// Public server facts, read before sign-in: which sign-in methods are on, and the version.
    func platformConfig() async throws -> WirePlatformConfig {
        let (data, _) = try await send("/platform/config", method: "GET", authenticated: false)
        return try JSONDecoder().decode(WirePlatformConfig.self, from: data)
    }

    /// Answers the agent's question or secret request and continues the run. The run stream confirms it.
    func answer(threadId: String, body: WireAnswerBody) async throws {
        try await send("/threads/\(threadId)/answer", method: "POST", body: body)
    }

    /// Background commands on the thread's runner. Only the thread's creator may read them.
    func processes(threadId: String) async throws -> [WireProcess] {
        let result: WireProcesses = try await get("/threads/\(threadId)/processes")
        return result.processes
    }

    /// Pins (`PUT`) or unpins (`DELETE`) a thread for this user; the server answers `{ pinnedAt }`.
    func setPinned(_ pinned: Bool, threadId: String) async throws -> String? {
        struct Pin: Decodable { var pinnedAt: String? }
        let (data, _) = try await send("/threads/\(threadId)/pin", method: pinned ? "PUT" : "DELETE")
        return try JSONDecoder().decode(Pin.self, from: data).pinnedAt
    }

    /// Renames, snoozes, archives or restores a thread (`PATCH /threads/:id`).
    func updateThread(threadId: String, body: WireThreadUpdate) async throws {
        try await send("/threads/\(threadId)", method: "PATCH", body: body)
    }

    /// Sends a message; while a run is live it steers it. Answers whether it steered.
    func sendMessage(threadId: String, prompt: String, steerId: String) async throws -> Bool {
        struct Sent: Decodable { var steered: Bool? }
        let body = ["prompt": prompt, "steerId": steerId]
        let (data, _) = try await send("/threads/\(threadId)/messages", method: "POST", body: body)
        return (try? JSONDecoder().decode(Sent.self, from: data).steered) == true
    }

    /// Creates a thread; the server answers with its row.
    func createThread(projectId: String, runtimeId: String?, title: String) async throws -> WireThread {
        var body = ["projectId": projectId, "title": title]
        if let runtimeId { body["runtimeId"] = runtimeId }
        let (data, _) = try await send("/threads", method: "POST", body: body)
        return try JSONDecoder().decode(WireThread.self, from: data)
    }

    /// The thread's changes in a scope, as a unified patch; `nil` when the runner is away.
    func diff(threadId: String, scope: String) async throws -> WireThreadDiff? {
        let diff: WireThreadDiff = try await get("/threads/\(threadId)/diff?scope=\(scope)")
        return diff.available ? diff : nil
    }

    func earlierMessages(threadId: String, before hidden: Int) async throws -> WireMessagesPage {
        try await get("/threads/\(threadId)/messages?before=\(hidden)")
    }

    func pullRequestChecks(threadId: String) async throws -> [WirePullRequestCheck] {
        try await get("/threads/\(threadId)/pull-requests/checks")
    }

    /// The raw bytes of an artifact.
    func artifact(threadId: String, name: String) async throws -> Data {
        // The path is percent-encoded when it is joined to the server's address.
        let (data, _) = try await send("/threads/\(threadId)/artifacts/\(name)", method: "GET")
        return data
    }

    /// Stops the run and its background commands.
    func cancelRun(threadId: String) async throws {
        try await send("/threads/\(threadId)/cancel", method: "POST", body: [String: String]())
    }

    /// Declines the agent's question and stops the run.
    func decline(threadId: String) async throws {
        try await send("/threads/\(threadId)/decline", method: "POST", body: [String: String]())
    }

    // MARK: Run stream

    /// A snapshot first, then live events, until the connection ends or the task is cancelled.
    /// Dropping it never stops the agent; reattach to see a run in progress.
    func events(threadId: String) -> AsyncThrowingStream<WireRunEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = makeRequest("/threads/\(threadId)/events")
                    request.setValue("text/event-stream", forHTTPHeaderField: "accept")
                    request.timeoutInterval = 60 // the server pings every 5 seconds
                    let (bytes, response) = try await session.bytes(for: request)
                    try Self.check(response, data: nil)
                    var parser = ServerSentEventParser()
                    var splitter = LineSplitter()
                    let decoder = JSONDecoder()
                    for try await byte in bytes {
                        guard let line = splitter.feed(byte: byte),
                            let payload = parser.feed(line: line)
                        else { continue }
                        if let event = try? decoder.decode(WireRunEvent.self, from: Data(payload.utf8)) {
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

    /// `path` may end in a query (`/threads/x/diff?scope=all`); the path part is appended to the
    /// server's address as is, the query kept as a query.
    private func makeRequest(_ path: String, authenticated: Bool = true) -> URLRequest {
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init)
        var url = baseURL.appendingPathComponent(parts[0])
        if parts.count == 2, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.percentEncodedQuery = parts[1]
            url = components.url ?? url
        }
        var request = URLRequest(url: url)
        if authenticated, let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization") }
        return request
    }

    @discardableResult
    private func send(
        _ path: String, method: String, body: (any Encodable & Sendable)? = nil, authenticated: Bool = true
    ) async throws -> (Data, HTTPURLResponse) {
        var request = makeRequest(path, authenticated: authenticated)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        return (data, try Self.check(response, data: data))
    }

    @discardableResult
    private static func check(_ response: URLResponse, data: Data?) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw AvenAPIError.invalidServer }
        guard (200..<300).contains(http.statusCode) else {
            // Better Auth uses JSON. The control plane can also send a plain-text message.
            struct Failure: Decodable { let message: String }
            let decoded = data.flatMap { try? JSONDecoder().decode(Failure.self, from: $0) }?.message
            let plain = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = decoded ?? (plain?.hasPrefix("{") == false ? plain : nil) ?? ""
            let message = (!text.isEmpty && text.count < 300) ? text : "Request failed (\(http.statusCode))."
            throw AvenAPIError.http(status: http.statusCode, message: message)
        }
        return http
    }
}
