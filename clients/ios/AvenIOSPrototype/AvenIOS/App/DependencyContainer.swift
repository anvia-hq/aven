import Foundation

/// Builds the app's services: the mock host for UI work and tests, or a real Aven server.
@MainActor
final class DependencyContainer {
    let avenService: any AvenService
    /// Set when the app talks to a real Aven server.
    let remoteService: RemoteAvenService?
    /// The sign-in screen's service: the real server, or the mock that signs `avenService` in.
    let signInService: any SignInService
    let unreadStore: UnreadThreadStore?
    let botChatService: (any BotChatService)?
    let notificationSettings: NotificationSettingsModel

    init(
        avenService: any AvenService,
        remoteService: RemoteAvenService? = nil,
        signInService: (any SignInService)? = nil,
        unreadStore: UnreadThreadStore? = nil,
        botChatService: (any BotChatService)? = nil,
        notificationSettings: NotificationSettingsModel = NotificationSettingsModel()
    ) {
        self.avenService = avenService
        self.remoteService = remoteService
        self.signInService = signInService ?? remoteService ?? MockSignInService(scenario: .signedOut)
        self.unreadStore = unreadStore
        self.botChatService = botChatService
        self.notificationSettings = notificationSettings
    }

    func makeServerProfiles(defaults: UserDefaults = .standard) -> ServerProfilesViewModel? {
        guard defaults.string(forKey: "mockScenario") == MockScenario.happy.rawValue else { return nil }
        return MockServerProfiles.make(
            primary: self, latency: .milliseconds(1200),
            includesSecondary: !defaults.bool(forKey: "mockSingleProfile"),
            includesUnavailable: !defaults.bool(forKey: "mockSingleProfile"),
            failsFirstSignOut: defaults.bool(forKey: "mockProfileSignOutFailure"),
            githubSignIn: defaults.string(forKey: "mockGitHubSignIn").flatMap(MockGitHubSignIn.init(rawValue:)))
    }

    /// Reads launch arguments (they land in `UserDefaults`' argument domain):
    /// - `-mockScenario <happy|empty|offline|error|signedOut|githubOnly|liveUpdates>` runs on mock data.
    ///   Without it the app talks to the Aven server it signed in to.
    /// - `-uiTesting YES` shortens latency so UI tests run fast.
    static func makeDefault(defaults: UserDefaults = .standard) -> DependencyContainer {
        guard let scenarioName = defaults.string(forKey: "mockScenario") else {
            let remote = RemoteAvenService()
            return DependencyContainer(avenService: remote, remoteService: remote, unreadStore: UnreadThreadStore(defaults: defaults))
        }

        let scenario = MockScenario(rawValue: scenarioName) ?? .happy
        let announcement = defaults.string(forKey: "mockAnnouncement").flatMap(MockAnnouncementScenario.init(rawValue:)) ?? .none
        let catalog = defaults.string(forKey: "mockModelCatalog").flatMap(MockModelCatalog.Scenario.init(rawValue:)) ?? .standard
        let isUITesting = defaults.bool(forKey: "uiTesting")
        let latency: Duration = isUITesting ? .milliseconds(100) : .milliseconds(600)
        let service = MockAvenService(
            scenario: scenario,
            latency: latency,
            eventInterval: isUITesting ? .milliseconds(400) : .seconds(2),
            keepsStreamOpen: true,
            announcementScenario: announcement,
            failsNextFollowUp: defaults.bool(forKey: "mockFollowUpFailure"),
            modelFixtures: MockModelCatalog(scenario: catalog, failsNextFirstMessage: defaults.bool(forKey: "mockFirstMessageFailure")),
            shipFixture: defaults.string(forKey: "mockShipFixture").flatMap(MockShip.Fixture.init(rawValue:)) ?? .standard
        )
        let githubSignIn = defaults.string(forKey: "mockGitHubSignIn").flatMap(MockGitHubSignIn.init(rawValue:))
        let signIn = MockSignInService(scenario: scenario, latency: latency, service: service, githubSignIn: githubSignIn)
        let botFixture = defaults.string(forKey: "mockBotChat").flatMap(MockBotChat.Fixture.init(rawValue:)) ?? .greeting
        let attention = defaults.string(forKey: "mockBotAttention").flatMap(BotAttentionReason.init(rawValue:))
        let botChat = MockBotChat(
            fixture: botFixture, latency: latency, attention: attention, rejectsNextRead: defaults.bool(forKey: "mockBotReadFailure")
        )
        let notificationFixture = defaults.string(forKey: "mockNotifications").flatMap(MockNotificationSettings.init(rawValue:))
        return DependencyContainer(
            avenService: service, signInService: signIn, unreadStore: isUITesting ? nil : UnreadThreadStore(defaults: defaults),
            botChatService: scenario == .happy ? botChat : nil,
            notificationSettings: (notificationFixture ?? .unsupported).makeModel()
        )
    }
}
