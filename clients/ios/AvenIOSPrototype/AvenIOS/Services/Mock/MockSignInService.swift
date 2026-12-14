import Foundation

enum MockGitHubSignIn: String {
    case available
    case githubOnly
    case failsOnce
    case cancelThenFail
}

/// Sign-in for mock scenarios, previews and UI tests. Any address works, with a few words that
/// trigger the screen's other states:
/// - an address containing `unreachable` can't be reached,
/// - an address containing `outdated` answers in a way the app doesn't understand,
/// - the password `wrong` is rejected.
/// The `githubOnly` scenario reports a server that only allows GitHub sign-in. A successful
/// sign-in marks the mock service as signed in, so the thread list loads.
actor MockSignInService: SignInService {
    private let scenario: MockScenario
    private let latency: Duration
    private let service: MockAvenService?
    private var githubSignIn: MockGitHubSignIn?

    init(
        scenario: MockScenario, latency: Duration = .milliseconds(600), service: MockAvenService? = nil,
        githubSignIn: MockGitHubSignIn? = nil
    ) {
        self.scenario = scenario
        self.latency = latency
        self.service = service
        self.githubSignIn = githubSignIn
    }

    func signInOptions(for server: String) async throws -> ServerSignInOptions {
        try await Task.sleep(for: latency)
        let url: URL
        do {
            url = try AvenAPIClient.normalize(server: server)
        } catch {
            throw AvenError.invalidServerAddress
        }
        let address = url.absoluteString.lowercased()
        if address.contains("unreachable") { throw AvenError.serverUnreachable }
        if address.contains("outdated") { throw AvenError.incompatibleServer }
        let githubOnly = scenario == .githubOnly || githubSignIn == .githubOnly
        return ServerSignInOptions(
            server: url,
            emailLogin: !githubOnly,
            githubLogin: true,
            registrationEnabled: scenario == .registrationEnabled,
            version: "0.42.0",
            nativeGitHubLogin: githubSignIn != nil
        )
    }

    func signIn(server: String, email: String, password: String) async throws {
        try await Task.sleep(for: latency)
        if password == "wrong" { throw AvenError.wrongCredentials }
        await service?.markSignedIn()
    }

    func signInWithGitHub(server: URL) async throws -> String {
        guard githubSignIn != nil else {
            throw AvenError.githubSignInUnavailable
        }
        if githubSignIn == .cancelThenFail {
            // Keep the first request pending while the UI exercises Cancel.
            githubSignIn = .failsOnce
            try await Task.sleep(for: .seconds(60))
            throw AvenError.githubSignInFailed
        }
        try await Task.sleep(for: max(latency, .seconds(2)))
        if githubSignIn == .failsOnce {
            githubSignIn = .available
            throw AvenError.githubSignInFailed
        }
        try Task.checkCancellation()
        await service?.markSignedIn()
        return "demo@\(server.host() ?? "example.com")"
    }

    func signUp(server: URL, name: String, email: String, password: String) async throws -> SignUpOutcome {
        try await Task.sleep(for: latency)
        guard scenario == .registrationEnabled else { throw AvenError.registrationFailed("Registration is closed.") }
        if email.lowercased() == "used@example.com" {
            throw AvenError.registrationFailed("An account already uses this email.")
        }
        if password.count < 8 {
            throw AvenError.registrationFailed("Password must be at least 8 characters.")
        }
        await service?.markSignedIn()
        return .signedIn
    }
}
