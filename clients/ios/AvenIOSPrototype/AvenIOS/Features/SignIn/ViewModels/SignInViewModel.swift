import Foundation
import Observation

/// Screen state for signing in to an Aven server (PRD F-01, F-01a, F-02): first the address,
/// checked against `/platform/config`, then email and password. The token goes to the Keychain.
@MainActor
@Observable
final class SignInViewModel {
    enum Phase: Equatable {
        /// Typing the server address.
        case server
        case checkingServer
        /// The server offers at least one sign-in method the app can complete.
        case account(ServerSignInOptions)
        case signingIn(ServerSignInOptions)
        case signingInWithGitHub(ServerSignInOptions)
        case registration(ServerSignInOptions)
        case creatingAccount(ServerSignInOptions)
        /// The server turned email sign-in off (usually GitHub only).
        case emailSignInOff(ServerSignInOptions)
    }

    var server: String
    var email: String
    var name = ""
    var password = ""
    private(set) var phase: Phase
    /// The last failure, shown in the current phase.
    private(set) var error: AvenError?
    private(set) var accountCreated = false

    private let service: any SignInService

    init(
        service: any SignInService,
        server: String = "",
        email: String = "",
        phase: Phase = .server,
        error: AvenError? = nil
    ) {
        self.service = service
        self.server = server
        self.email = email
        self.phase = phase
        self.error = error
    }

    /// The server being signed in to, once checked.
    var options: ServerSignInOptions? {
        switch phase {
        case .server, .checkingServer: nil
        case .account(let options), .signingIn(let options), .signingInWithGitHub(let options), .registration(let options),
            .creatingAccount(let options), .emailSignInOff(let options):
            options
        }
    }

    // MARK: - Server step

    var canContinue: Bool {
        phase == .server && !server.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Why Continue is disabled, for VoiceOver.
    var continueHint: String? {
        phase == .server && !canContinue ? "Enter your server's address first" : nil
    }

    /// Checks the address and moves to the account step, or explains why it can't.
    func checkServer() async {
        guard canContinue else { return }
        phase = .checkingServer
        error = nil
        do {
            let options = try await service.signInOptions(for: server)
            phase = options.emailLogin || options.nativeGitHubLogin ? .account(options) : .emailSignInOff(options)
        } catch let failure as AvenError {
            error = failure
            phase = .server
        } catch is CancellationError {
            phase = .server
        } catch {
            self.error = .unknown
            phase = .server
        }
    }

    /// Back to the address step, keeping the email.
    func changeServer() {
        guard !isSigningInWithGitHub else { return }
        phase = .server
        error = nil
        password = ""
        name = ""
        accountCreated = false
    }

    // MARK: - Account step

    var isSigningIn: Bool {
        if case .signingIn = phase { return true }
        return false
    }

    var canSignIn: Bool {
        guard case .account(let options) = phase, options.emailLogin else { return false }
        return !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    /// Why Sign in is disabled, for VoiceOver.
    var signInHint: String? {
        guard case .account = phase, !canSignIn else { return nil }
        return "Enter your email and password first"
    }

    /// Signs in; `true` when the session is saved, after which the password is cleared.
    func signIn() async -> Bool {
        guard canSignIn, case .account(let options) = phase else { return false }
        phase = .signingIn(options)
        error = nil
        do {
            try await service.signIn(server: server, email: email, password: password)
            password = ""
            phase = .account(options)
            return true
        } catch let failure as AvenError {
            error = failure
        } catch {
            self.error = .unknown
        }
        phase = .account(options)
        return false
    }

    var isSigningInWithGitHub: Bool {
        if case .signingInWithGitHub = phase { return true }
        return false
    }

    func signInWithGitHub() async -> Bool {
        guard case .account(let options) = phase, options.nativeGitHubLogin else { return false }
        phase = .signingInWithGitHub(options)
        error = nil
        defer { phase = .account(options) }
        do {
            email = try await service.signInWithGitHub(server: options.server)
            password = ""
            return true
        } catch is CancellationError {
            return false
        } catch {
            self.error = (error as? AvenError) ?? .unknown
            return false
        }
    }

    // MARK: - Registration

    var canOpenSignUp: Bool {
        guard case .account(let options) = phase else { return false }
        return options.emailLogin && options.registrationEnabled && !accountCreated
    }

    var showsSignUp: Bool {
        switch phase {
        case .registration, .creatingAccount: true
        default: false
        }
    }

    var isCreatingAccount: Bool {
        if case .creatingAccount = phase { return true }
        return false
    }

    var canSignUp: Bool {
        guard case .registration(let options) = phase, options.registrationEnabled, options.emailLogin else { return false }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    func openSignUp() {
        guard canOpenSignUp, let options else { return }
        clearRegistrationDraft()
        phase = .registration(options)
    }

    func returnToSignIn() {
        guard case .registration(let options) = phase else { return }
        clearRegistrationDraft()
        phase = .account(options)
    }

    /// Returns true once the new account has an authenticated session on this device.
    func signUp() async -> Bool {
        guard canSignUp, case .registration(let options) = phase else { return false }
        phase = .creatingAccount(options)
        error = nil
        do {
            let outcome = try await service.signUp(
                server: options.server,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            clearRegistrationDraft()
            phase = .account(options)
            accountCreated = outcome == .signInRequired
            return outcome == .signedIn
        } catch is CancellationError {
            phase = .registration(options)
        } catch {
            self.error = (error as? AvenError) ?? .unknown
            phase = .registration(options)
        }
        return false
    }

    private func clearRegistrationDraft() {
        error = nil
        name = ""
        password = ""
    }
}
