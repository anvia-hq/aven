import Foundation
import Observation

@MainActor
@Observable
final class ActivityViewModel {
    private let home: ThreadListViewModel
    private let service: any AvenService
    private let botChatService: (any BotChatService)?
    private var inbox: MentionsInbox?
    private var revision = 0
    private var announcementRequest = 0
    private var botRequest = 0
    private var isMarkingBotRead = false
    private var loadedBotAttention: (context: AnnouncementContext, reason: BotAttentionReason?)?
    private var loadedAnnouncement: (context: AnnouncementContext, announcement: ActivityAnnouncement)?
    private var dismissedAnnouncements: Set<Dismissal> = []
    private(set) var isMarkingRead = false
    private(set) var loadError: String?
    var actionError: String?

    init(home: ThreadListViewModel, service: any AvenService, botChatService: (any BotChatService)? = nil) {
        self.home = home
        self.service = service
        self.botChatService = botChatService
    }

    var canOpenBot: Bool { home.canCreateSession && botChatService != nil }

    func makeBotChat() -> BotChatViewModel? {
        guard canOpenBot, let botChatService else { return nil }
        return BotChatViewModel(service: botChatService) { [weak self] botID in
            await self?.markBotRead(botID: botID)
        }
    }

    var botAttention: BotAttentionReason? {
        guard let loadedBotAttention, loadedBotAttention.context == announcementContext else { return nil }
        return loadedBotAttention.reason
    }

    var botWebURL: URL? {
        guard botAttention?.requiresWeb == true, let url = home.host?.webURL,
            url.scheme == "https" || url.scheme == "http"
        else { return nil }
        return url.appendingPathComponent("bot")
    }

    func refreshBotAttention() async {
        guard canOpenBot, !isMarkingBotRead, let botChatService else { return }
        let context = announcementContext
        botRequest += 1
        let request = botRequest
        await loadBotAttention(using: botChatService, context: context, request: request)
    }

    func markBotRead(botID: String) async {
        guard canOpenBot, !isMarkingBotRead, let botChatService else { return }
        let context = announcementContext
        botRequest += 1
        let request = botRequest
        isMarkingBotRead = true
        defer { if botRequest == request { isMarkingBotRead = false } }
        do {
            try await botChatService.markRead(botID: botID)
            guard botRequest == request, context == announcementContext, !Task.isCancelled else { return }
            await loadBotAttention(using: botChatService, context: context, request: request)
        } catch {
            // Keep the last confirmed reason. Opening the chat again retries the write.
        }
    }

    private func loadBotAttention(using service: any BotChatService, context: AnnouncementContext, request: Int) async {
        do {
            let reason = try await service.attention()
            guard botRequest == request, context == announcementContext, !Task.isCancelled else { return }
            loadedBotAttention = (context, reason)
        } catch {
            // A failed refresh leaves the last confirmed reason in place.
        }
    }

    var waiting: [SessionSummary] { sessions(with: .needsInput) }
    var failed: [SessionSummary] { sessions(with: .failed) }
    var mentions: [ThreadMention] { inbox?.mentions ?? [] }
    var hasUnreadMentions: Bool { inbox?.unreadThreadIDs.isEmpty == false }
    var isLoading: Bool { home.canCreateSession && inbox == nil && loadError == nil }
    var canMarkRead: Bool { home.canCreateSession && !isMarkingRead }
    var readOnlyReason: ThreadReadOnlyReason? { home.readOnlyReason }

    struct AnnouncementContext: Equatable {
        let scope: ThreadListScope?
        let attempt: Int
        let isOnline: Bool
    }

    private struct Dismissal: Hashable {
        let server: String?
        let viewer: String?
        let announcementID: String
    }

    var announcementContext: AnnouncementContext {
        AnnouncementContext(scope: home.snapshotScope, attempt: home.connectionAttempt, isOnline: home.canCreateSession)
    }

    var announcement: ActivityAnnouncement? {
        guard let loadedAnnouncement, loadedAnnouncement.context == announcementContext,
            !dismissedAnnouncements.contains(dismissal(for: loadedAnnouncement.announcement.id))
        else { return nil }
        return loadedAnnouncement.announcement
    }

    var badgeCount: Int {
        let unreadIDs = inbox?.unreadThreadIDs ?? []
        return home.sessions.count { !$0.isShelved && $0.status == .needsInput }
            + home.sessions.count { !$0.isShelved && unreadIDs.contains($0.id) }
    }

    private func sessions(with status: SessionStatus) -> [SessionSummary] {
        home.sessions.filter { !$0.isShelved && $0.status == status }.sorted(by: ThreadGrouping.isMoreRecent)
    }

    /// The tab badge stays current even when the person is on a different tab.
    func observeMentions() async {
        while !Task.isCancelled {
            await refresh()
            do {
                try await Task.sleep(for: .seconds(15))
            } catch {
                return
            }
        }
    }

    func refresh() async {
        guard canMarkRead else { return }
        revision += 1
        let request = revision
        do {
            let snapshot = try await service.mentionsInbox()
            guard request == revision, !Task.isCancelled, home.canCreateSession else { return }
            inbox = snapshot
            loadError = nil
        } catch is CancellationError {
            return
        } catch {
            guard request == revision, !Task.isCancelled, home.canCreateSession else { return }
            loadError = "Couldn’t load mentions."
        }
    }

    func refreshAnnouncement() async {
        let context = announcementContext
        guard context.isOnline else { return }
        announcementRequest += 1
        let request = announcementRequest
        let latest = try? await service.activeAnnouncement()
        guard request == announcementRequest, context == announcementContext, !Task.isCancelled else { return }
        loadedAnnouncement = latest.map { (context, $0) }
    }

    func dismissAnnouncement(_ id: String) {
        guard announcement?.id == id else { return }
        dismissedAnnouncements.insert(dismissal(for: id))
    }

    private func dismissal(for id: String) -> Dismissal {
        let scope = home.snapshotScope
        return Dismissal(server: scope?.server, viewer: scope?.viewerID, announcementID: id)
    }

    func markRead(threadId: String? = nil) async {
        guard canMarkRead, hasUnreadMentions else { return }
        // Discard any poll that started before the write. Polling resumes once it finishes.
        revision += 1
        let request = revision
        isMarkingRead = true
        defer {
            if request == revision { isMarkingRead = false }
        }

        do {
            try await service.markMentionsRead(threadId: threadId)
            guard request == revision, home.canCreateSession else { return }
            inbox?.markRead(threadId: threadId)
            actionError = nil
        } catch is CancellationError {
            return
        } catch {
            guard request == revision, home.canCreateSession else { return }
            actionError = "Couldn’t mark mentions as read. Try again."
        }
    }

    func thread(for mention: ThreadMention) async -> SessionSummary? {
        if let session = home.sessions.first(where: { $0.id == mention.threadId }) { return session }
        do {
            return try await service.mentionedThread(id: mention.threadId)
        } catch is CancellationError {
            return nil
        } catch {
            actionError = "Couldn’t open the mentioned thread."
            return nil
        }
    }

    func reset() {
        revision += 1
        announcementRequest += 1
        loadedAnnouncement = nil
        botRequest += 1
        loadedBotAttention = nil
        isMarkingBotRead = false
        inbox = nil
        loadError = nil
        actionError = nil
        isMarkingRead = false
    }
}
