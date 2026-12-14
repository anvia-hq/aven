import Foundation

/// An image or video the agent showed (Aven `Artifact`, decisions 0033 and 0136), served by
/// `GET /threads/:id/artifacts/:name`.
struct Artifact: Identifiable, Sendable, Hashable {
    var name: String
    var mediaType: String
    var caption: String?

    var id: String { name }
    var isVideo: Bool { mediaType.hasPrefix("video/") }
}

/// A pull request and its CI as the server summarises it (`GET /threads/:id/pull-requests/checks`).
struct PullRequestChecks: Identifiable, Sendable, Hashable {
    enum ChecksState: String, Sendable, Hashable {
        case passing, failing, pending, none
    }

    var number: Int
    var url: URL
    var title: String
    var state: PullRequestRef.State
    var checksState: ChecksState
    /// Names of failing checks, at most five.
    var failing: [String]

    var id: Int { number }
}
