import Foundation

/// The client's error type. Aven answers with plain text and an HTTP status (PRD §8); the client
/// maps those to a `code`, a message to show, and whether retrying can help.
struct AvenError: Error, Sendable, Hashable {
    let code: String
    let message: String
    let recoverable: Bool
    let requestId: String?

    init(code: String, message: String, recoverable: Bool, requestId: String? = nil) {
        self.code = code
        self.message = message
        self.recoverable = recoverable
        self.requestId = requestId
    }

    static let unknown = AvenError(
        code: "unknown",
        message: "Something went wrong. Try again.",
        recoverable: true
    )

    static let hostUnreachable = AvenError(
        code: "host_unreachable",
        message: "Can't reach your Aven server. Check the address and your network connection.",
        recoverable: true
    )

    static let signedOut = AvenError(
        code: "signed_out",
        message: "You're not signed in to an Aven server.",
        recoverable: false
    )

    /// The server ended the session (`401`): the token is gone, sign in again (PRD F-02).
    static let sessionExpired = AvenError(
        code: "session_expired",
        message: "Your session on this server ended. Sign in again to keep following your threads.",
        recoverable: false
    )

    /// This server or service cannot do that.
    static let unsupported = AvenError(
        code: "unsupported",
        message: "This server can't do that yet.",
        recoverable: false
    )

    /// The server refused to change a thread someone else created (`404` on an "own" route).
    static let notThreadCreator = AvenError(
        code: "not_thread_creator",
        message: "Only the thread's creator can change it.",
        recoverable: false
    )

    static let notWaitingForInput = AvenError(
        code: "not_waiting_for_input",
        message: "The agent isn't waiting for an answer anymore.",
        recoverable: false
    )
}
