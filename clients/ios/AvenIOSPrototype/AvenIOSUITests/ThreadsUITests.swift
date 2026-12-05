import XCTest

/// The thread list, its states and filters, Activity and Settings (PRD v0.2 F-09 to F-12).
final class ThreadsUITests: AvenUITestCase {
    @MainActor func testHappyPathOpensAThreadAndComesBack() {
        let app = launch("happy")
        let card = element(app, "sessionCard.s-auth-refresh")
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "hostStatusHeader").exists)
        XCTAssertTrue(app.buttons["newSessionButton"].isEnabled)

        openThread(app, "s-auth-refresh")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
    }

    @MainActor func testEmptyScenarioShowsEmptyState() {
        let app = launch("empty")
        XCTAssertTrue(element(app, "emptyState").waitForExistence(timeout: timeout))
    }

    @MainActor func testOfflineScenarioShowsRefreshAgeAndBlocksThreadChanges() {
        let app = launch("offline")
        let banner = element(app, "offlineBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        XCTAssertTrue(banner.label.contains("updated 5 min"), banner.debugDescription)
        XCTAssertFalse(app.buttons["newSessionButton"].isEnabled)
        captureU2(app, "11-offline")

        let question = reveal(app, "sessionCard.s-auth-refresh")
        XCTAssertEqual(question.value as? String, "Read only")
        openThread(app, "s-auth-refresh")
        XCTAssertTrue(element(app, "questionCard").exists)
        XCTAssertFalse(app.buttons["choice.Near expiry"].isEnabled)
        XCTAssertFalse(app.buttons["composerDecline"].isEnabled)
        XCTAssertFalse(app.textFields["composerField"].isEnabled)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        openThread(app, "s-staging-deploy")
        XCTAssertTrue(app.buttons["composerOpenForm"].exists)
        XCTAssertFalse(app.buttons["composerOpenForm"].isEnabled)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        openThread(app, "s-rate-limiter")
        XCTAssertTrue(app.buttons["stopButton"].exists)
        XCTAssertFalse(app.buttons["stopButton"].isEnabled)
        XCTAssertFalse(app.buttons["composerSend"].isEnabled)
        XCTAssertFalse(element(app, "workingIndicator").exists)
    }

    @MainActor func testErrorScenarioRecoversOnRetry() {
        let app = launch("error")
        let retry = app.buttons["retryButton"]
        XCTAssertTrue(retry.waitForExistence(timeout: timeout))
        retry.tap()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
    }

    @MainActor func testOfflineLaunchShowsSavedThreadsAndRetryReplacesThem() {
        let app = launch("offlineLaunch")
        let banner = element(app, "offlineBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        XCTAssertTrue(banner.label.contains("updated"), banner.debugDescription)
        XCTAssertFalse(app.buttons["newSessionButton"].isEnabled)

        let question = reveal(app, "sessionCard.s-auth-refresh")
        XCTAssertTrue(question.label.contains("Last known"))
        XCTAssertEqual(question.value as? String, "Read only")
        let running = reveal(app, "sessionCard.s-rate-limiter")
        XCTAssertEqual(running.value as? String, "Last known status, read only")
        running.tap()
        XCTAssertTrue(app.staticTexts["Thread unavailable offline"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["stopButton"].isEnabled)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        reveal(app, "offlineRetryButton", up: true).tap()
        XCTAssertTrue(element(app, "sessionCard.s-staging-deploy").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["newSessionButton"].isEnabled)
        XCTAssertFalse(banner.exists)
    }

    @MainActor func testOfflineLaunchWithoutCacheExplainsAndOffersRetry() {
        let app = launch("offlineLaunchNoCache")
        XCTAssertTrue(app.staticTexts["No cached threads"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["newSessionButton"].isEnabled)
        XCTAssertFalse(element(app, "sessionsList").exists)

        app.buttons["retryButton"].tap()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["newSessionButton"].isEnabled)
        XCTAssertFalse(app.staticTexts["No cached threads"].exists)
    }

    @MainActor func testStatusFilterShowsOnlyFailedSessions() {
        let app = launch("happy")
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))

        element(app, "filter.failed").tap()
        XCTAssertTrue(element(app, "sessionCard.s-web-fetch").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "sessionCard.s-auth-refresh").exists)

        element(app, "filter.all").tap()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
    }

    /// PRD F-10: snoozed and archived threads stay out of the list until the Archived filter.
    @MainActor func testArchivedFilterShowsOnlySnoozedAndArchivedThreads() {
        let app = launch("happy")
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "sessionCard.s-onboarding-copy").exists)

        element(app, "filter.archived").tap()
        let archived = element(app, "sessionCard.s-onboarding-copy")
        XCTAssertTrue(archived.waitForExistence(timeout: timeout))
        XCTAssertTrue(archived.label.contains("Archived"), archived.label)
        XCTAssertTrue(element(app, "sessionCard.s-bun-upgrade").exists)
        XCTAssertFalse(element(app, "sessionCard.s-auth-refresh").exists)

        element(app, "filter.all").tap()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "sessionCard.s-onboarding-copy").exists)
    }

    @MainActor func testSearchByProjectName() {
        let app = launch("happy")
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))

        // The search field appears once the list is pulled down slightly.
        app.swipeDown()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: timeout))
        search.tap()
        search.typeText("landing")

        XCTAssertTrue(element(app, "sessionCard.s-landing-copy").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "sessionCard.s-auth-refresh").exists)
    }

    /// PRD §4 flow 1: follow a run as it happens; the server, not the app, says it ended.
    @MainActor func testLiveUpdatesCompleteTheRateLimiterSession() {
        let app = launch("liveUpdates")
        let card = element(app, "sessionCard.s-rate-limiter")
        XCTAssertTrue(card.waitForExistence(timeout: timeout))

        // When the run ends the thread leaves the Running cards for the Recent rows, which can
        // sit below the fold of the lazy list. Filter to idle threads to bring it to the top.
        let leftRunning = NSPredicate(format: "exists == false OR label CONTAINS[c] %@", "Idle")
        expectation(for: leftRunning, evaluatedWith: card)
        waitForExpectations(timeout: 10)

        app.buttons["filter.idle"].tap()
        let row = element(app, "sessionCard.s-rate-limiter")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        XCTAssertTrue(row.label.localizedCaseInsensitiveContains("Idle"), row.label)
    }

    @MainActor func testActivityListsThreadsWaitingOnYou() {
        let app = launch("happy")
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        let activity = app.tabBars.buttons["Activity"]
        activity.tap()
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "activity.s-staging-deploy").exists)
        XCTAssertTrue(reveal(app, "activity.s-web-fetch").exists)

        let mention = reveal(app, "activity.mention.s-landing-copy")
        if !mention.isHittable { app.swipeUp() }
        waitUntilHittable(mention)
        XCTAssertEqual(mention.value as? String, "Unread")
        captureU2(app, "10-activity-mentions")
        mention.swipeLeft()
        let markRead = element(app, "activity.markRead.s-landing-copy")
        waitUntilHittable(markRead)
        markRead.tap()
        expectMentionRead(mention)

        let markAll = reveal(app, "activity.markAllRead", up: true)
        if !markAll.isHittable { app.swipeDown() }
        waitUntilHittable(markAll)
        markAll.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: markAll)
        waitForExpectations(timeout: timeout)
        expectMentionRead(reveal(app, "activity.mention.s-terminal-highlight"))

        let readMention = reveal(app, "activity.mention.s-landing-copy", up: true)
        if !readMention.isHittable { app.swipeDown() }
        waitUntilHittable(readMention)
        readMention.tap()
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: timeout))
    }

    @MainActor func testEmptyActivityHasNoReadActions() {
        let app = launch("empty")
        XCTAssertTrue(element(app, "emptyState").waitForExistence(timeout: timeout))
        let activity = app.tabBars.buttons["Activity"]
        activity.tap()
        XCTAssertTrue(element(app, "activityEmpty").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "activity.markAllRead").exists)
    }

    @MainActor private func expectMentionRead(_ mention: XCUIElement) {
        expectation(for: NSPredicate(format: "value == %@", "Read"), evaluatedWith: mention)
        waitForExpectations(timeout: timeout)
    }

    @MainActor func testSettingsShowsServerAndRunners() {
        let app = launch("happy")
        XCTAssertTrue(element(app, "hostStatusHeader").waitForExistence(timeout: timeout))
        element(app, "hostStatusHeader").tap()
        XCTAssertTrue(element(app, "settingsList").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "runner.r-macbook").waitForExistence(timeout: timeout))
        // The server's address and the runners' names are fixture data, not copy.
        let server = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "aven.example.com")).firstMatch
        XCTAssertTrue(server.exists)
        XCTAssertTrue(element(app, "accountEmail").exists)
        // build-box last reported five minutes ago.
        XCTAssertTrue(element(app, "runner.r-build").label.contains("stale"))
    }
}

/// Starting a thread from the phone (PRD F-40).
final class NewThreadUITests: AvenUITestCase {
    override var timeout: TimeInterval { 12 }
    @MainActor func testStartAThreadAndOpenIt() {
        let app = launch()
        let new = app.buttons["newSessionButton"]
        XCTAssertTrue(new.waitForExistence(timeout: timeout))
        waitUntilHittable(new)
        new.tap()

        let prompt = element(app, "newThreadPrompt")
        XCTAssertTrue(prompt.waitForExistence(timeout: timeout))
        let start = app.buttons["newThreadStart"]
        XCTAssertTrue(start.waitForExistence(timeout: timeout))
        captureU2(app, "07-new-thread")
        let project = element(app, "newThreadProject.p-agents")
        waitUntilHittable(project)
        project.tap()

        // With only a project selected, tapping Start cannot submit the empty prompt.
        // The toolbar button's reported enabled state varies across simulator runtimes.
        start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(prompt.isHittable)
        XCTAssertFalse(element(app, "sessionDetail").exists)
        prompt.tap()
        prompt.typeText("Cache fetch results for an hour")
        waitUntilHittable(start)
        start.tap()

        // The thread opens with the agent at work on the prompt.
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "workingIndicator").waitForExistence(timeout: timeout))
        let message = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "You: Cache fetch results for an hour"))
            .firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: timeout))
    }

    @MainActor func testSelectsALongModelAtAX3AndRestoresServerDefault() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", "happy", "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        openNewThread(app)
        openModelPicker(app)
        let name = "GPT-5 Codex with extended context for repository analysis"
        let model = modelOption(app, "openai.codex")
        XCTAssertEqual(model.label, "\(name), OpenAI")
        model.tap()
        XCTAssertTrue(model.isSelected)
        captureModel(app, "01-long-model-ax3")

        closeModelPicker(app)
        let choice = modelRow(app)
        XCTAssertEqual(choice.value as? String, "\(name), OpenAI")
        captureModel(app, "02-new-thread-model-ax3")

        openModelPicker(app)
        XCTAssertTrue(modelOption(app, "openai.codex").isSelected)
        let serverDefault = modelOption(app, "default", up: true)
        serverDefault.tap()
        XCTAssertTrue(serverDefault.isSelected)
        closeModelPicker(app)
        XCTAssertEqual(modelRow(app).value as? String, "Server default")
    }

    @MainActor func testKeepsModelAndPromptWhenTheFirstMessageFails() {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockFirstMessageFailure", "YES"]
        app.launch()
        openNewThread(app)
        openModelPicker(app)
        modelOption(app, "anthropic.haiku").tap()
        let medium = reveal(app, "modelEffort.medium")
        if !medium.isHittable { app.swipeUp() }
        waitUntilHittable(medium)
        medium.tap()
        XCTAssertTrue(medium.isSelected)
        closeModelPicker(app)
        let project = reveal(app, "newThreadProject.p-agents")
        waitUntilHittable(project)
        project.tap()

        let draft = "Review the cache tests"
        let prompt = reveal(app, "newThreadPrompt", up: true)
        waitUntilHittable(prompt)
        prompt.tap()
        prompt.typeText(draft)
        let start = app.buttons["newThreadStart"]
        waitUntilHittable(start)
        start.tap()
        XCTAssertTrue(element(app, "newThreadError").waitForExistence(timeout: timeout))
        XCTAssertEqual(prompt.value as? String, draft)
        XCTAssertEqual(modelRow(app).value as? String, "Haiku 4.5 · Medium effort, Anthropic")
        captureModel(app, "03-first-message-retry")
        captureU43(app, "07-new-thread-retry")

        waitUntilHittable(start)
        start.tap()
        XCTAssertTrue(element(app, "workingIndicator").waitForExistence(timeout: timeout))
        element(app, "threadInfoButton").tap()
        let confirmed = element(app, "infoModel")
        XCTAssertTrue(confirmed.waitForExistence(timeout: timeout))
        XCTAssertTrue(confirmed.label.contains("Haiku 4.5"))
        XCTAssertTrue(confirmed.label.contains("Medium effort"))
    }

    @MainActor func testEmptyCatalogExplainsTheDefault() {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockModelCatalog", "empty"]
        app.launch()
        openNewThread(app)
        openModelPicker(app)
        XCTAssertTrue(element(app, "modelCatalogEmpty").waitForExistence(timeout: timeout))
        XCTAssertTrue(modelOption(app, "default").isSelected)
        captureModel(app, "04-empty-catalog")
        closeModelPicker(app)
        XCTAssertEqual(modelRow(app).value as? String, "Server default")
    }

    @MainActor func testCatalogRetryLoadsProviderModels() {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockModelCatalog", "failOnce"]
        app.launch()
        openNewThread(app)
        openModelPicker(app)
        let retry = app.buttons["modelCatalogRetry"]
        waitUntilHittable(retry)
        XCTAssertTrue(modelOption(app, "default").isSelected)
        captureModel(app, "05-catalog-error")
        retry.tap()
        XCTAssertTrue(modelOption(app, "anthropic.sonnet").exists)
        XCTAssertTrue(modelOption(app, "openai.codex").exists)
        XCTAssertFalse(retry.exists)
        captureModel(app, "06-provider-models-after-retry")
    }

    @MainActor func testVoiceOverAnnouncesTheSelectedModel() throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launch()
        openNewThread(app)
        openModelPicker(app)
        let selected = modelOption(app, "anthropic.haiku")
        selected.tap()
        XCTAssertTrue(selected.isSelected)

        let voiceOver = XCUIDevice.shared.voiceOverService
        if !voiceOver.isEnabled {
            try voiceOver.enable()
            addTeardownBlock { @MainActor in try voiceOver.disable() }
        }
        var spoken = (try? voiceOver.currentSpeech().utterance) ?? ""
        for _ in 0..<12 where !spoken.contains("Haiku 4.5") {
            spoken = try voiceOver.moveForward().utterance
        }
        XCTAssertTrue(spoken.contains("Haiku 4.5"), spoken)
        XCTAssertTrue(spoken.contains("Anthropic"), spoken)
        XCTAssertTrue(spoken.localizedCaseInsensitiveContains("selected"), spoken)
        print("VoiceOver model selection: \(spoken)")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor private func openNewThread(_ app: XCUIApplication) {
        let new = app.buttons["newSessionButton"]
        waitUntilHittable(new)
        new.tap()
        XCTAssertTrue(app.navigationBars["New thread"].waitForExistence(timeout: timeout))
    }

    @MainActor private func modelRow(_ app: XCUIApplication) -> XCUIElement {
        let row = reveal(app, "newThreadModel")
        if !row.isHittable { app.swipeUp() }
        waitUntilHittable(row)
        return row
    }

    @MainActor private func openModelPicker(_ app: XCUIApplication) {
        modelRow(app).tap()
        XCTAssertTrue(app.navigationBars["Model"].waitForExistence(timeout: timeout))
    }

    @MainActor private func closeModelPicker(_ app: XCUIApplication) {
        let done = app.buttons["modelPickerDone"]
        waitUntilHittable(done)
        done.tap()
        XCTAssertTrue(app.navigationBars["New thread"].waitForExistence(timeout: timeout))
    }

    @MainActor private func modelOption(_ app: XCUIApplication, _ key: String, up: Bool = false) -> XCUIElement {
        let row = reveal(app, "modelOption.\(key)", up: up)
        let modelList = app.collectionViews.firstMatch
        for _ in 0..<3 where !row.isHittable && modelList.exists {
            if up { modelList.swipeDown() } else { modelList.swipeUp() }
        }
        waitUntilHittable(row)
        return row
    }

    @MainActor private func captureModel(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U42_PROOF"] == "YES" else { return }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "u42-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
