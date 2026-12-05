import XCTest

final class BotChatUITests: AvenUITestCase {
    private let botTimeout: TimeInterval = 12
    @MainActor func testOpensMainBotAndReturnsToActivity() {
        let app = launchBot()
        let entry = openActivity(app)
        assertMinimumTapHeight(entry)
        capture(app, "01-activity-entry")
        entry.tap()
        let greeting = element(app, "botChat.message.b-0")
        XCTAssertTrue(greeting.waitForExistence(timeout: botTimeout))
        XCTAssertTrue(greeting.label.contains("Aven Guide"))
        XCTAssertTrue(greeting.label.contains("help you find threads"))
        XCTAssertFalse(app.staticTexts["Draft Helper"].exists)
        capture(app, "03-greeting")

        app.navigationBars.buttons.firstMatch.tap()
        waitForControl(entry)
        XCTAssertFalse(greeting.exists)
    }

    @MainActor func testCanReturnToActivityWhileConversationLoads() {
        let app = launchBot("loading")
        let entry = openActivity(app)
        entry.tap()
        XCTAssertTrue(app.staticTexts["Loading conversation…"].waitForExistence(timeout: botTimeout))
        capture(app, "02-loading")
        app.navigationBars.buttons.firstMatch.tap()
        waitForControl(entry)
    }

    @MainActor func testSwitchingProfilesClosesChatAndUsesDestinationBot() {
        let app = launchBot()
        openActivity(app).tap()
        XCTAssertTrue(element(app, "botChat.message.b-0").waitForExistence(timeout: botTimeout))

        app.tabBars.buttons["Settings"].tap()
        let serverPicker = app.buttons["settings.serverPicker"]
        waitForControl(serverPicker)
        serverPicker.tap()
        let studio = app.buttons["serverProfile.https://studio.example.com/api"]
        waitForControl(studio)
        studio.tap()
        XCTAssertTrue(element(app, "sessionCard.s-landing-copy").waitForExistence(timeout: botTimeout))

        let entry = openActivity(app)
        XCTAssertFalse(app.navigationBars["Bot chat"].exists)
        entry.tap()
        let greeting = element(app, "botChat.message.b-0")
        XCTAssertTrue(greeting.waitForExistence(timeout: botTimeout))
        XCTAssertTrue(greeting.label.contains("Studio Guide"))
        XCTAssertTrue(greeting.label.contains("Welcome to Aven Studio"))
        XCTAssertFalse(app.staticTexts["Aven Guide"].exists)
        capture(app, "04-profile-avatar-fallback")
    }

    @MainActor func testEmptyConversationAndRetry() {
        let empty = launchBot("empty")
        openActivity(empty).tap()
        XCTAssertTrue(empty.staticTexts["No messages yet"].waitForExistence(timeout: botTimeout))
        XCTAssertFalse(element(empty, "botChat.message.b-0").exists)
        capture(empty, "05-empty")

        let failed = launchBot("error")
        openActivity(failed).tap()
        let retry = failed.buttons["Retry"]
        waitForControl(retry)
        capture(failed, "06-error")
        retry.tap()
        XCTAssertTrue(element(failed, "botChat.message.b-0").waitForExistence(timeout: botTimeout))
        XCTAssertFalse(retry.exists)
    }

    @MainActor func testTypingResolvesToAMessage() {
        let app = launchBot("typing")
        openActivity(app).tap()
        let typing = element(app, "botChat.typing")
        XCTAssertTrue(typing.waitForExistence(timeout: botTimeout))
        capture(app, "07-typing")
        XCTAssertTrue(element(app, "botChat.message.b-1").waitForExistence(timeout: botTimeout))
        XCTAssertFalse(typing.exists)
    }

    @MainActor func testReconnectKeepsGreetingAndAppliesSnapshot() {
        let app = launchBot("reconnecting")
        openActivity(app).tap()
        let reconnecting = element(app, "botChat.reconnecting")
        XCTAssertTrue(reconnecting.waitForExistence(timeout: botTimeout))
        XCTAssertTrue(element(app, "botChat.message.b-0").exists)
        capture(app, "08-reconnecting")

        let resumed = element(app, "botChat.message.b-1")
        XCTAssertTrue(resumed.waitForExistence(timeout: botTimeout))
        XCTAssertTrue(resumed.label.contains("back online"))
        XCTAssertFalse(reconnecting.exists)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "botChat.message.b-0").count, 1)
        capture(app, "09-reconnected")
    }

    @MainActor private func launchBot(_ fixture: String = "greeting", ax3: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockBotChat", fixture]
        if ax3 { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launch()
        return app
    }

    @MainActor private func openActivity(_ app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons["Activity"].tap()
        let entry = app.buttons["activity.botChat"]
        waitForControl(entry)
        return entry
    }

    @MainActor private func waitForControl(_ element: XCUIElement) {
        let available = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isHittable == true AND isEnabled == true"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: botTimeout), .completed, "\(element)")
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U55_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u55-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}

extension BotChatUITests {
    @MainActor func testSendAtAX3AndReopenAcceptedConversation() {
        let app = launchBot(ax3: true)
        let field = openComposer(app)
        let sendButton = app.buttons["botChat.send"]
        XCTAssertFalse(sendButton.isEnabled)

        let draft = "Show my waiting threads"
        field.tap()
        waitForVisibleKeyboard(in: app)
        app.typeText(draft)
        waitForControl(sendButton)
        assertMinimumTapHeight(sendButton)
        captureReply(app, "01-composer-ax3")

        sendButton.tap()
        XCTAssertTrue(element(app, "botChat.sending").exists)
        XCTAssertFalse(sendButton.isEnabled)
        captureReply(app, "02-sending-ax3")
        assertReplyPair(app, draft: draft)
        XCTAssertFalse(element(app, "botChat.sending").exists)
        captureReply(app, "03-confirmed-ax3")

        app.navigationBars.buttons.firstMatch.tap()
        let entry = app.buttons["activity.botChat"]
        waitForControl(entry)
        entry.tap()
        assertReplyPair(app, draft: draft)
        XCTAssertFalse(sendButton.isEnabled)
    }

    @MainActor func testRejectedReplyKeepsDraftAndRetrySendsOnce() {
        let app = launchBot("sendFailure")
        let field = openComposer(app)
        let draft = "Summarize the waiting threads."
        field.tap()
        app.typeText(draft)
        let sendButton = app.buttons["botChat.send"]
        waitForControl(sendButton)
        sendButton.tap()

        let retry = app.buttons["botChat.sendRetry"]
        waitForControl(retry)
        XCTAssertEqual(field.value as? String, draft)
        XCTAssertFalse(element(app, "botChat.message.m-1").exists)
        captureReply(app, "04-rejected-draft")
        retry.tap()
        assertReplyPair(app, draft: draft)
        XCTAssertFalse(retry.exists)
        XCTAssertFalse(sendButton.isEnabled)
        captureReply(app, "05-retry-confirmed")
    }

    @MainActor func testChoiceFillsReplyAndMovesVoiceOverFocus() throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchBot("question", ax3: true)
        let field = openComposer(app)
        let choice = app.buttons["botChat.choice.Waiting threads"]
        waitForControl(choice)
        captureReply(app, "06-choice-ax3")
        let voiceOver = XCUIDevice.shared.voiceOverService
        if !voiceOver.isEnabled {
            try voiceOver.enable()
            addTeardownBlock { @MainActor in try voiceOver.disable() }
        }

        var spoken = (try? voiceOver.currentSpeech().utterance) ?? ""
        for _ in 0..<22 where !spoken.contains("Waiting threads") {
            spoken = try voiceOver.moveForward().utterance
        }
        XCTAssertTrue(spoken.contains("Waiting threads"), spoken)
        captureReply(app, "07-voiceover-choice")
        choice.doubleTap()

        let draft = "Summarize the waiting threads."
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", draft), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: botTimeout), .completed)
        let focused = try voiceOver.currentSpeech().utterance
        XCTAssertTrue(focused.localizedCaseInsensitiveContains("Reply to Aven Guide"), focused)
        XCTAssertFalse(element(app, "botChat.message.m-1").exists)
        print("VoiceOver after filling a Bot reply: \(focused)")
        captureReply(app, "08-voiceover-reply-focus")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor private func openComposer(_ app: XCUIApplication) -> XCUIElement {
        openActivity(app).tap()
        let field = element(app, "botChat.replyField")
        waitForControl(field)
        return field
    }

    @MainActor private func assertReplyPair(_ app: XCUIApplication, draft: String) {
        let bot = element(app, "botChat.message.b-2")
        XCTAssertTrue(bot.waitForExistence(timeout: botTimeout))
        XCTAssertTrue(bot.label.contains("I got your reply"), bot.label)
        let user = element(app, "botChat.message.m-1")
        XCTAssertTrue(user.label.contains(draft), user.label)
        for id in ["botChat.message.m-1", "botChat.message.b-2"] {
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: id).count, 1)
        }
    }

    @MainActor private func captureReply(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U56_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u56-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
