import Foundation

/// Result of a sessions fetch. `isFromCache` is true when the host could not be reached and
/// the list comes from the local read-only cache (PRD F-09).
struct SessionsSnapshot: Sendable, Hashable {
    var sessions: [SessionSummary]
    var isFromCache: Bool
    /// When the cached list was last fetched, if reported by the service.
    var updatedAt: Date? = nil
    var scope: ThreadListScope? = nil
}

/// Identifies the account and workspace whose threads are in a snapshot.
struct ThreadListScope: Sendable, Hashable {
    let server: String
    let viewerID: String
    let organizationID: String?
}

/// Everything the app needs from an Aven server (PRD v0.2 §5).
///
/// `RemoteAvenService` talks to a real control plane; `MockAvenService` provides deterministic
/// data for UI work and tests.
protocol AvenService: Sendable {
    /// The server this device is signed in to, or `nil` when it is not signed in.
    func currentHost() async throws -> Host?

    /// The organization's runners (Aven "runtimes"), newest first.
    func runners() async throws -> [Runner]

    /// Recent threads across the organization's projects.
    func sessions() async throws -> SessionsSnapshot

    /// Live changes to the session list and its connection. Finishes when the connection ends; the caller
    /// re-subscribes and re-fetches a snapshot on foreground / reconnect.
    func events() -> AsyncStream<AgentEvent>

    /// Live events of one session, for its thread screen. Finishes like `events()`.
    func threadEvents(for sessionId: String) -> AsyncStream<AgentEvent>

    /// The full thread of one session: messages, activity, environment, usage and what the
    /// agent waits on.
    func thread(for sessionId: String) async throws -> SessionThread

    /// Answers, declines or skips what the agent waits on. The server confirms through
    /// events; the client never marks it resolved itself.
    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws

    /// The signed-in person, for Settings; `nil` when the server does not say.
    func account() async throws -> Account?

    func workspaces() async throws -> WorkspaceSnapshot

    func setActiveOrganization(_ organizationID: String) async throws

    /// Pins or unpins a thread for the signed-in person. Returns when it is pinned, `nil` once
    /// unpinned, as the server reports it.
    func setPinned(_ pinned: Bool, sessionId: String) async throws -> Date?

    /// Renames, snoozes, archives or restores a thread. Returns once the server took it.
    func update(_ change: ThreadChange, sessionId: String) async throws

    /// Sends a message to the thread (`POST /threads/:id/messages`). While the agent works it
    /// steers the run and the answer is `true`; the stream then says when the agent took it.
    func send(_ text: String, steerId: String, sessionId: String) async throws -> Bool

    /// Stops the run and its background commands. The stream confirms it ended.
    func stopRun(sessionId: String) async throws

    /// The organization's projects, for New thread.
    func projects() async throws -> [ProjectRef]

    /// The signed-in person's models grouped by provider. An empty catalog leaves the server default available.
    func modelCatalog() async throws -> [ThreadModelProvider]

    /// Sends the first message of a run with its draft model choice, if any. Returns whether it steered a run already underway.
    func sendRunMessage(_ text: String, steerId: String, sessionId: String, model: ThreadModelSelection?) async throws -> Bool

    var supportsPhotoMessages: Bool { get }

    /// Threads can be continued or steered with photos. The same stream confirms delivery.
    func sendPhotoMessage(
        _ text: String, photos: [ThreadPhoto], steerId: String, sessionId: String, model: ThreadModelSelection?
    ) async throws -> Bool

    /// Creates a thread in a project (`POST /threads`), on a chosen runner or the project's own.
    /// It starts with the first message, sent with `send`.
    func createThread(projectId: String, runnerId: String?, title: String) async throws -> SessionSummary

    /// The thread's changes in a scope (`GET /threads/:id/diff`). `nil` when the runner that
    /// holds the workspace cannot be reached.
    func diff(sessionId: String, scope: DiffScope) async throws -> ThreadDiff?

    var supportsShipReadiness: Bool { get }
    func shipReadiness(sessionId: String) async throws -> ShipReadiness
    func requestShip(sessionId: String, destination: ShipDestination, mode: ShipDestination.Mode) async throws -> ShipSubmissionOutcome

    /// Supplies workspace paths and skills for the ordinary composer.
    var supportsComposerSuggestions: Bool { get }
    func composerSkills(sessionId: String?) async throws -> [ComposerSkill]
    func searchThreadFiles(sessionId: String, query: String) async throws -> ThreadFolderContents

    /// Lists a folder relative to the thread's workspace. An empty path means the workspace root.
    func threadFiles(sessionId: String, path: String) async throws -> ThreadFolderContents

    /// Reads a file relative to the thread's workspace.
    func threadFile(sessionId: String, path: String) async throws -> ThreadFileContents

    /// The thread's pull requests with their CI, as GitHub reports it to the server.
    func pullRequestChecks(sessionId: String) async throws -> [PullRequestChecks]

    /// An image or video the agent showed (`GET /threads/:id/artifacts/:name`).
    func artifact(_ name: String, sessionId: String) async throws -> Data

    /// Up to 100 messages before the first `before` ones are hidden (`GET /threads/:id/messages`).
    func earlierMessages(sessionId: String, before hidden: Int) async throws -> EarlierPage

    func mentionsInbox() async throws -> MentionsInbox

    func activeAnnouncement() async throws -> ActivityAnnouncement?

    /// Marks the mention for a thread read, or all mentions in the active workspace.
    func markMentionsRead(threadId: String?) async throws

    /// Resolves a mention whose thread is outside the main list (for example, an archived thread).
    func mentionedThread(id: String) async throws -> SessionSummary
}

extension AvenService {
    func account() async throws -> Account? { nil }

    func workspaces() async throws -> WorkspaceSnapshot { throw AvenError.unsupported }

    func setActiveOrganization(_ organizationID: String) async throws { throw AvenError.unsupported }

    func setPinned(_ pinned: Bool, sessionId: String) async throws -> Date? { throw AvenError.unsupported }

    func update(_ change: ThreadChange, sessionId: String) async throws { throw AvenError.unsupported }

    func send(_ text: String, steerId: String, sessionId: String) async throws -> Bool { throw AvenError.unsupported }

    func stopRun(sessionId: String) async throws { throw AvenError.unsupported }

    func projects() async throws -> [ProjectRef] { throw AvenError.unsupported }

    func modelCatalog() async throws -> [ThreadModelProvider] { [] }

    func sendRunMessage(_ text: String, steerId: String, sessionId: String, model: ThreadModelSelection?) async throws -> Bool {
        guard model == nil else { throw AvenError.unsupported }
        return try await send(text, steerId: steerId, sessionId: sessionId)
    }

    var supportsPhotoMessages: Bool { false }

    func sendPhotoMessage(
        _ text: String, photos: [ThreadPhoto], steerId: String, sessionId: String, model: ThreadModelSelection?
    ) async throws -> Bool { throw AvenError.unsupported }

    func diff(sessionId: String, scope: DiffScope) async throws -> ThreadDiff? { throw AvenError.unsupported }

    var supportsShipReadiness: Bool { false }
    func shipReadiness(sessionId: String) async throws -> ShipReadiness { throw AvenError.unsupported }
    func requestShip(sessionId: String, destination: ShipDestination, mode: ShipDestination.Mode) async throws -> ShipSubmissionOutcome {
        throw AvenError.unsupported
    }

    var supportsComposerSuggestions: Bool { false }
    func composerSkills(sessionId: String?) async throws -> [ComposerSkill] { throw AvenError.unsupported }
    func searchThreadFiles(sessionId: String, query: String) async throws -> ThreadFolderContents { .runnerUnavailable }

    func threadFiles(sessionId: String, path: String) async throws -> ThreadFolderContents { throw AvenError.unsupported }

    func threadFile(sessionId: String, path: String) async throws -> ThreadFileContents { throw AvenError.unsupported }

    func pullRequestChecks(sessionId: String) async throws -> [PullRequestChecks] { throw AvenError.unsupported }

    func artifact(_ name: String, sessionId: String) async throws -> Data { throw AvenError.unsupported }

    func earlierMessages(sessionId: String, before hidden: Int) async throws -> EarlierPage { throw AvenError.unsupported }

    func mentionsInbox() async throws -> MentionsInbox { throw AvenError.unsupported }

    func activeAnnouncement() async throws -> ActivityAnnouncement? { nil }

    func markMentionsRead(threadId: String?) async throws { throw AvenError.unsupported }

    func mentionedThread(id: String) async throws -> SessionSummary { throw AvenError.unsupported }

    func createThread(projectId: String, runnerId: String?, title: String) async throws -> SessionSummary {
        throw AvenError.unsupported
    }

    /// Default: this session's share of `events()`. A host with a per-session stream overrides it.
    func threadEvents(for sessionId: String) -> AsyncStream<AgentEvent> {
        let source = events()
        return AsyncStream { continuation in
            let task = Task {
                for await event in source where event.sessionId == sessionId {
                    continuation.yield(event)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
