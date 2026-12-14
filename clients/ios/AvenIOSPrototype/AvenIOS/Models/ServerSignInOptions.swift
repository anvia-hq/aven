import Foundation

/// What an Aven server allows before anyone signs in (`GET /platform/config`, PRD F-01/F-01a).
struct ServerSignInOptions: Sendable, Equatable {
    /// The normalised API address the app will talk to.
    let server: URL
    let emailLogin: Bool
    let githubLogin: Bool
    let registrationEnabled: Bool
    /// The server's version, when it reports one.
    let version: String?
    /// The sign-in service can complete GitHub sign-in inside the app.
    var nativeGitHubLogin = false

    /// Host name to show, for example `aven.example.com`.
    var displayName: String { server.host() ?? server.absoluteString }

    /// The server's web app, for "Open in browser": the API address without its `/api` suffix.
    var webURL: URL {
        server.lastPathComponent == "api" ? server.deletingLastPathComponent() : server
    }

    /// Defaults for a server too old to have `/platform/config`: email sign-in was all it had.
    static func legacy(server: URL) -> ServerSignInOptions {
        ServerSignInOptions(server: server, emailLogin: true, githubLogin: false, registrationEnabled: false, version: nil)
    }
}
