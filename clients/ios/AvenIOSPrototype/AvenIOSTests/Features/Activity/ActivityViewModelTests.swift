import Testing

@testable import AvenIOS

@MainActor
struct ActivityViewModelTests {
    @Test func dismissedAnnouncementStaysHiddenUntilItsIDChanges() async {
        let service = MockAvenService(scenario: .happy, latency: .zero, announcementScenario: .rotating)
        let home = ThreadListViewModel(service: service)
        let activity = ActivityViewModel(home: home, service: service)
        await home.load()
        await activity.refreshAnnouncement()
        #expect(activity.announcement == MockAnnouncements.long)

        activity.dismissAnnouncement(MockAnnouncements.long.id)
        #expect(activity.announcement == nil)
        await activity.refreshAnnouncement()
        #expect(activity.announcement == nil)

        await activity.refreshAnnouncement()
        #expect(activity.announcement == MockAnnouncements.replacement)
    }

    @Test(arguments: [MockAnnouncementScenario.none, .unavailable])
    func missingAnnouncementDoesNotAffectActivityOrBadge(_ scenario: MockAnnouncementScenario) async {
        let service = MockAvenService(scenario: .happy, latency: .zero, announcementScenario: scenario)
        let home = ThreadListViewModel(service: service)
        let activity = ActivityViewModel(home: home, service: service)
        await home.load()
        await activity.refresh()
        await activity.refreshAnnouncement()

        #expect(activity.announcement == nil)
        #expect(activity.badgeCount == 6)
        #expect(!activity.waiting.isEmpty)
        #expect(!activity.mentions.isEmpty)
        #expect(activity.loadError == nil)
    }

    @Test(arguments: BotAttentionReason.allCases)
    func botReadClearsOnlyConfirmedMessages(_ reason: BotAttentionReason) async {
        let service = makeMock(.happy)
        let home = ThreadListViewModel(service: service)
        let bots = MockBotChat(latency: .zero, attention: reason)
        let activity = ActivityViewModel(home: home, service: service, botChatService: bots)
        await home.load()
        await activity.refresh()
        await activity.refreshBotAttention()

        #expect(activity.botAttention == reason)
        #expect(activity.botWebURL?.absoluteString == (reason.requiresWeb ? "https://aven.example.com/bot" : nil))
        #expect(activity.badgeCount == 6)

        await activity.markBotRead(botID: "main-bot")

        #expect(activity.botAttention == (reason == .message ? nil : reason))
        #expect(activity.badgeCount == 6)
        #expect(activity.mentions.filter { !$0.isRead }.count == 3)
    }

    @Test func aRejectedBotReadPreservesAttentionUntilTheNextConfirmedRead() async {
        let service = makeMock(.happy)
        let home = ThreadListViewModel(service: service)
        let bots = MockBotChat(latency: .zero, attention: .message, rejectsNextRead: true)
        let activity = ActivityViewModel(home: home, service: service, botChatService: bots)
        await home.load()
        await activity.refreshBotAttention()

        await activity.markBotRead(botID: "main-bot")
        #expect(activity.botAttention == .message)

        await activity.markBotRead(botID: "main-bot")
        #expect(activity.botAttention == nil)
    }

    @Test func badgeCountsWaitingAndUnreadMentionsOnOpenThreads() async throws {
        let service = makeMock(.happy)
        let home = ThreadListViewModel(service: service)
        let activity = ActivityViewModel(home: home, service: service)
        await home.load()
        await activity.refresh()

        #expect(activity.badgeCount == 6)
        #expect(activity.mentions.filter { !$0.isRead }.count == 3)

        await activity.markRead(threadId: MockFixtures.SessionID.landingCopy)
        #expect(activity.badgeCount == 5)

        await activity.markRead()
        #expect(activity.badgeCount == 4)
        await activity.refresh()
        #expect(activity.badgeCount == 4)
        #expect(activity.mentions.allSatisfy { $0.isRead })

        let auth = try #require(activity.waiting.first { $0.id == MockFixtures.SessionID.authRefresh })
        await home.apply(.state(.snoozed), to: auth)
        #expect(activity.badgeCount == 3)
        #expect(activity.waiting.allSatisfy { $0.id != auth.id })

        for var thread in activity.waiting {
            thread.state = .snoozed
            home.apply(
                AgentEvent(
                    eventId: "snoozed-\(thread.id)", sequence: thread.lastSequence + 1,
                    sessionId: thread.id, timestamp: referenceDate, kind: .sessionSynced(thread)
                ))
        }
        #expect(activity.badgeCount == 0)
    }
}
