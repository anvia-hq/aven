import Foundation

/// Server identity for the profile-picker fixture. Each profile has its own mock service and store.
struct MockServerIdentity: Sendable {
    let apiURL: URL
    let name: String
    let email: String

    func sessions(now: Date) -> [SessionSummary] {
        MockFixtures.sessions(now: now)
            .filter { $0.id == MockFixtures.SessionID.landingCopy }
            .map { session in
                var session = session
                session.title = "Review \(name) launch copy"
                session.lastEventSummary = "The launch headline is ready for review."
                session.projectName = "\(name) website"
                session.branch = "docs/launch-copy"
                session.pullRequest = nil
                return session
            }
    }
}

@MainActor
enum MockServerProfiles {
    static func make(
        primary: DependencyContainer,
        latency: Duration,
        includesSecondary: Bool = true,
        includesUnavailable: Bool = true,
        failsFirstSignOut: Bool = false,
        githubSignIn: MockGitHubSignIn? = nil
    ) -> ServerProfilesViewModel {
        let primaryProfile = ServerProfile(
            url: URL(string: "https://aven.example.com/api")!, name: "Aven Personal", status: .online)
        var others: [ServerProfilesViewModel.Entry] = []
        if includesSecondary {
            others.append(
                entry(
                    "Aven Studio", url: URL(string: "https://studio.example.com/api")!, status: .online,
                    latency: latency, githubSignIn: githubSignIn))
        }
        if includesUnavailable {
            others.append(entry("Aven Archive", url: URL(string: "https://archive.example.com/api")!, status: .offline, latency: latency))
            others.append(
                entry(
                    "Aven Lab", url: URL(string: "https://lab.example.com/api")!, status: .authExpired,
                    latency: latency, githubSignIn: githubSignIn))
        }
        var shouldFailSignOut = failsFirstSignOut
        return ServerProfilesViewModel(
            active: .init(profile: primaryProfile, container: primary),
            others: others,
            signInService: MockSignInService(scenario: .signedOut, latency: latency, githubSignIn: githubSignIn),
            makeAddedEntry: { options, email in
                makeEntry(
                    ServerProfile(url: options.server, name: options.displayName, status: .online),
                    email: email, latency: latency, githubSignIn: githubSignIn
                )
            },
            manageSession: { action, profile in
                try await Task.sleep(for: latency)
                if action == .signOut, shouldFailSignOut || profile.status == .offline {
                    shouldFailSignOut = false
                    throw AvenError.hostUnreachable
                }
            }
        )
    }

    private static func entry(
        _ name: String, url: URL, status: HostConnectionState, latency: Duration, githubSignIn: MockGitHubSignIn? = nil
    ) -> ServerProfilesViewModel.Entry {
        let profile = ServerProfile(url: url, name: name, status: status)
        return makeEntry(profile, email: "demo@\(url.host() ?? "example.com")", latency: latency, githubSignIn: githubSignIn)
    }

    private static func makeEntry(
        _ profile: ServerProfile, email: String, latency: Duration, githubSignIn: MockGitHubSignIn?
    ) -> ServerProfilesViewModel.Entry {
        let scenario: MockScenario =
            switch profile.status {
            case .offline: .offline
            case .authExpired: .signedOut
            default: .happy
            }
        let identity = MockServerIdentity(apiURL: profile.url, name: profile.name, email: email)
        let service = MockAvenService(
            scenario: scenario, latency: latency, keepsStreamOpen: true, serverIdentity: identity)
        let container = DependencyContainer(
            avenService: service,
            signInService: MockSignInService(scenario: scenario, latency: latency, service: service, githubSignIn: githubSignIn),
            botChatService: MockBotChat(profileName: profile.name)
        )
        return .init(profile: profile, container: container)
    }
}

extension MockAvenService {
    func makeHost(state: HostConnectionState) -> Host {
        let fixture = MockFixtures.host(state: state, now: now)
        guard let identity = serverIdentity else { return fixture }
        let options = ServerSignInOptions.legacy(server: identity.apiURL)
        return Host(
            id: identity.apiURL.absoluteString, name: options.webURL.absoluteString,
            connectionState: state, lastSeenAt: fixture.lastSeenAt, metrics: fixture.metrics, version: fixture.version,
            onlineRunnerCount: fixture.onlineRunnerCount, runnerCount: fixture.runnerCount, webURL: options.webURL)
    }

    func account() async throws -> Account? {
        try await simulateLatency()
        switch current {
        case .signedOut, .registrationEnabled, .githubOnly: throw AvenError.signedOut
        case .offline, .offlineLaunch, .offlineLaunchNoCache: throw AvenError.hostUnreachable
        case .incompatible: throw AvenError.incompatibleServer
        case .happy, .empty, .error, .liveUpdates, .sessionExpired:
            if let identity = serverIdentity { return Account(name: identity.name, email: identity.email) }
            return MockFixtures.account
        }
    }
}
