import Foundation

extension RemoteAvenService {
    func mentionsInbox() async throws -> MentionsInbox {
        try await withMentionClient { client in
            async let entries = client.mentions()
            async let unreadIDs = client.mentionedThreadIDs()
            let unread = try await Set(unreadIDs)
            let mentions = try await entries.map { $0.mention(isRead: !unread.contains($0.threadId)) }
            return MentionsInbox(mentions: mentions, unreadThreadIDs: unread)
        }
    }

    func markMentionsRead(threadId: String?) async throws {
        try await withMentionClient { client in
            try await client.markMentionsRead(threadId: threadId)
        }
    }

    func mentionedThread(id: String) async throws -> SessionSummary {
        let viewer = viewerId
        return try await withMentionClient { client in
            async let projects = client.projects()
            let detail = try await client.thread(id: id)
            let name = try await projects.first { $0.id == detail.thread.projectId }?.name
            return RemoteMapping.summary(
                thread: detail.thread, projectName: name, transcript: Self.transcript(of: detail), viewerId: viewer)
        }
    }

    private func withMentionClient<Result: Sendable>(
        _ operation: (AvenAPIClient) async throws -> Result
    ) async throws -> Result {
        guard let (client, account) = currentClient() else {
            throw AvenError.signedOut
        }
        do {
            let result = try await operation(client)
            try Task.checkCancellation()
            guard isCurrent(account) else { throw CancellationError() }
            return result
        } catch {
            guard isCurrent(account) else { throw CancellationError() }
            throw mapped(error)
        }
    }
}
