import Foundation

/// Signing in to an Aven server. `RemoteAvenService` talks to a real one; `MockSignInService`
/// stands in for previews, UI tests and mock scenarios, so the sign-in screen is the same in both.
protocol SignInService: Sendable {
    /// Checks the address and reads what the server allows. Throws `AvenError` when the address
    /// is invalid, the server can't be reached, or it answers in a way the app doesn't understand.
    func signInOptions(for server: String) async throws -> ServerSignInOptions

    /// Signs in with email and password and keeps the session. Throws `AvenError` on failure.
    func signIn(server: String, email: String, password: String) async throws

    /// Completes GitHub sign-in and returns the confirmed account email.
    func signInWithGitHub(server: URL) async throws -> String

    func signUp(server: URL, name: String, email: String, password: String) async throws -> SignUpOutcome
}

extension SignInService {
    func signInWithGitHub(server: URL) async throws -> String {
        throw AvenError.githubSignInUnavailable
    }
}

enum SignUpOutcome: Sendable, Equatable {
    case signedIn
    case signInRequired
}

extension AvenError {
    static let githubSignInUnavailable = AvenError(
        code: "github_sign_in_unavailable", message: "GitHub sign-in is unavailable on this server.", recoverable: false)

    static let githubSignInFailed = AvenError(
        code: "github_sign_in_failed", message: "GitHub sign-in couldn’t finish. Try again.", recoverable: true)

    static func registrationFailed(_ message: String) -> AvenError {
        AvenError(code: "sign_up_failed", message: message, recoverable: true)
    }

    static let invalidServerAddress = AvenError(
        code: "invalid_server",
        message: "That doesn't look like a server address.",
        recoverable: true
    )

    static let wrongCredentials = AvenError(
        code: "sign_in_failed",
        message: "That email and password didn't work on this server.",
        recoverable: true
    )
}
