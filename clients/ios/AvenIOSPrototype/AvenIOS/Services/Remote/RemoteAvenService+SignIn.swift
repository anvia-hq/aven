import Foundation

extension RemoteAvenService {
    func signUp(server: URL, name: String, email: String, password: String) async throws -> SignUpOutcome {
        let anonymous = AvenAPIClient(baseURL: server, session: session)
        let token: String
        do {
            token = try await anonymous.signUp(name: name, email: email, password: password)
        } catch AvenAPIError.missingToken {
            return .signInRequired
        } catch AvenAPIError.http(_, let message) {
            // This is an anonymous request. A rejection must not expire an existing session.
            throw AvenError.registrationFailed(message)
        } catch {
            throw mapped(error)
        }
        do {
            try storeSession(token, for: anonymous)
            return .signedIn
        } catch {
            // The account already exists on the server. Offer sign-in instead of submitting again.
            return .signInRequired
        }
    }

    /// Reads `GET /platform/config` before sign-in, so the screen can explain a server that
    /// only allows GitHub sign-in before anyone types a password (F-01a).
    func signInOptions(for server: String) async throws -> ServerSignInOptions {
        let url: URL
        do {
            url = try AvenAPIClient.normalize(server: server)
        } catch {
            throw AvenError.invalidServerAddress
        }
        do {
            let config = try await AvenAPIClient(baseURL: url, session: session).platformConfig()
            return ServerSignInOptions(
                server: url,
                emailLogin: config.emailLogin,
                githubLogin: config.githubLogin,
                registrationEnabled: config.registrationEnabled,
                version: config.version
            )
        } catch AvenAPIError.http(status: 404, _) {
            // Older servers have no /platform/config; email sign-in was all they had.
            return .legacy(server: url)
        } catch let error as URLError where error.code != .cancelled {
            throw AvenError.serverUnreachable
        } catch is DecodingError {
            throw AvenError.incompatibleServer
        } catch {
            throw mapped(error)
        }
    }
}

extension AvenError {
    static let serverUnreachable = AvenError(
        code: "server_unreachable",
        message: "Can't reach your Aven server. Check the address and your connection.",
        recoverable: true
    )

    static let incompatibleServer = AvenError(
        code: "incompatible",
        message: "This Aven server answered in a way this app doesn't understand. Update the app or the server.",
        recoverable: false
    )
}
