import XCTest

/// Opt-in simulator checks for the U6 notification and sign-in review.
final class U6CheckpointUITests: AvenUITestCase {
    override var timeout: TimeInterval { 18 }

    @MainActor func testGitHubWebFallbackAnnouncesTheBrowserActionAtAX3() throws {
        try requireCheckpointRun()
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchAtAX3("githubOnly")
        enterServer(app, "aven.example.com")
        XCTAssertTrue(element(app, "signIn.emailSignInOff").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["signIn.github"].exists)
        let voiceOver = try enableVoiceOver()
        try focus("in the browser", with: voiceOver, capture: "01-github-web-fallback")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor func testNativeGitHubActionIsSpokenAtAX3() throws {
        try requireCheckpointRun()
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchAtAX3("signedOut", ["-mockGitHubSignIn", "githubOnly"])
        enterServer(app, "aven.example.com")
        let action = app.buttons["signIn.github"]
        waitUntilHittable(action)
        assertMinimumTapHeight(action)
        let voiceOver = try enableVoiceOver()
        try focus("Continue with GitHub", with: voiceOver, capture: "02-native-github")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor func testDeniedNotificationPermissionAnnouncesItsRecoveryAtAX3() throws {
        try requireCheckpointRun()
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchAtAX3("happy", ["-mockNotifications", "denied"])
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        app.tabBars.buttons["Settings"].tap()
        let openSettings = reveal(app, "notifications.openSettings", swipes: 9)
        if !openSettings.isHittable { app.swipeUp() }
        waitUntilHittable(openSettings)
        assertMinimumTapHeight(openSettings)
        let voiceOver = try enableVoiceOver()
        try focus("Allow notifications for Aven", with: voiceOver, capture: "03-permission-denied")
        try focus("Open Settings", with: voiceOver, capture: "04-notification-settings-action")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor func testRevokedNotificationAnnouncesOnlyGenericRecoveryAtAX3() throws {
        try requireCheckpointRun()
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchAtAX3("happy", ["-mockNotificationRoute", "denied", "-mockNotificationColdStart", "YES"])
        XCTAssertTrue(app.staticTexts["Thread unavailable"].waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "sessionDetail").exists)
        XCTAssertFalse(app.navigationBars["Fix auth refresh"].exists)
        let voiceOver = try enableVoiceOver()
        try focus("Thread unavailable", with: voiceOver, capture: "05-revoked-thread")
        try focus("Back to Threads", with: voiceOver, capture: "06-recovery-action")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    private func requireCheckpointRun() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AVEN_U6_CHECKPOINT"] == "YES", "Run on the checkpoint simulator.")
    }

    @MainActor private func launchAtAX3(_ scenario: String, _ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-mockScenario", scenario, "-uiTesting", "YES",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
            ] + arguments
        app.launch()
        return app
    }

    #if compiler(>=6.4)
    @available(iOS 27.0, *)
    @MainActor private func enableVoiceOver() throws -> XCUIVoiceOverService {
        let voiceOver = XCUIDevice.shared.voiceOverService
        if !voiceOver.isEnabled {
            try voiceOver.enable()
            addTeardownBlock { @MainActor in try voiceOver.disable() }
        }
        return voiceOver
    }

    @available(iOS 27.0, *)
    @MainActor private func focus(_ phrase: String, with voiceOver: XCUIVoiceOverService, capture name: String) throws {
        var speech = (try? voiceOver.currentSpeech().utterance) ?? ""
        for _ in 0..<45 where !speech.localizedCaseInsensitiveContains(phrase) {
            speech = try voiceOver.moveForward().utterance
        }
        XCTAssertTrue(speech.localizedCaseInsensitiveContains(phrase), speech)
        print("U6 VoiceOver: \(speech)")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "u6-checkpoint-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    #endif
}
