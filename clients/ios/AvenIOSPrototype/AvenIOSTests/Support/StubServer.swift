import Foundation

// MARK: - Stub server

/// Routes `URLSession` requests for one test's host to canned responses.
final class StubServer: @unchecked Sendable {
    struct Response {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        var error: Error?
    }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }()

    let host = "stub-\(UUID().uuidString.lowercased()).test"
    var url: URL { URL(string: "https://\(host)/api")! }
    var address: String { url.absoluteString }

    private let lock = NSLock()
    private var routes: [String: Response] = [:]
    private var recorded: [URLRequest] = []

    init() { StubURLProtocol.register(self, for: host) }
    deinit { StubURLProtocol.unregister(host) }

    var requests: [URLRequest] { lock.withLock { recorded } }

    func respond(_ route: String, status: Int = 200, headers: [String: String] = [:], json: Any) {
        let body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        set(route, Response(status: status, headers: headers.merging(["content-type": "application/json"]) { a, _ in a }, body: body))
    }

    func respond(_ route: String, status: Int, text: String) {
        set(route, Response(status: status, body: Data(text.utf8)))
    }

    func respondStream(_ route: String, events: [String]) {
        let body = events.map { "data: \($0)\n\n" }.joined()
        set(route, Response(headers: ["content-type": "text/event-stream"], body: Data(body.utf8)))
    }

    func fail(_ route: String, with error: Error) {
        set(route, Response(error: error))
    }

    private func set(_ route: String, _ response: Response) {
        lock.withLock { routes[route] = response }
    }

    fileprivate func handle(_ request: URLRequest) -> Response {
        var request = request
        if request.httpBody == nil, let stream = request.httpBodyStream {
            request.httpBody = Data(reading: stream)
        }
        let path = request.url?.path().replacingOccurrences(of: "/api", with: "", options: .anchored) ?? ""
        let route = "\(request.httpMethod ?? "GET") \(path)"
        return lock.withLock {
            recorded.append(request)
            return routes[route] ?? Response(status: 404, body: Data("No stub for \(route)".utf8))
        }
    }
}

extension URLRequest {
    var bodyData: Data? { httpBody }
}

private extension Data {
    init(reading stream: InputStream) {
        self.init()
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            append(buffer, count: count)
        }
    }
}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: StubServer] = [:]

    static func register(_ server: StubServer, for host: String) {
        lock.withLock { servers[host] = server }
    }

    static func unregister(_ host: String) {
        lock.withLock { _ = servers.removeValue(forKey: host) }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let server = Self.lock.withLock { request.url?.host().flatMap { Self.servers[$0] } }
        guard let server, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let response = server.handle(request)
        if let error = response.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
