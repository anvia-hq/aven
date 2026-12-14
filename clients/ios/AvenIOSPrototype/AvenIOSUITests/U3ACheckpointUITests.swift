import XCTest

final class U3ACheckpointUITests: AvenUITestCase {
    @MainActor func testOfflineSnapshotAgeAndRetryAreReachableAtAX3() {
        let app = launchAtAX3("offlineLaunch")
        let banner = element(app, "offlineBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        XCTAssertTrue(banner.label.contains("updated"), banner.label)
        XCTAssertFalse(app.buttons["newSessionButton"].isEnabled)
        let retry = app.buttons["offlineRetryButton"]
        waitUntilHittable(retry)
        capture("01-offline-ax3")

        retry.tap()
        waitUntilHittable(app.buttons["newSessionButton"])
        XCTAssertFalse(banner.exists)
    }

    @MainActor func testProjectsOpensAndReturnsToTheListAtAX3() {
        let app = launchAtAX3("happy")
        let projects = app.buttons["projectsButton"]
        waitUntilHittable(projects)
        projects.tap()
        let thread = app.buttons["projectThread.s-rate-limiter"]
        waitUntilHittable(thread)
        capture("02-projects-ax3")

        thread.tap()
        XCTAssertTrue(app.navigationBars["Add rate limiter to web fetch tool"].waitForExistence(timeout: timeout))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        waitUntilHittable(thread)
        XCTAssertTrue(app.navigationBars["Projects"].exists)
    }

    @MainActor func testVoiceOverAnnouncementFocus() throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchAtAX3("happy", announcement: "long")
        app.tabBars.buttons["Activity"].tap()
        let banner = app.buttons["announcement.open"]
        waitUntilHittable(banner)
        let voiceOver = XCUIDevice.shared.voiceOverService
        let wasEnabled = voiceOver.isEnabled
        if !wasEnabled {
            try voiceOver.enable()
            addTeardownBlock { @MainActor in try voiceOver.disable() }
        }
        XCTAssertTrue(voiceOver.isEnabled)

        let open = try focus("Announcement:", with: voiceOver)
        XCTAssertTrue(open.contains("Scheduled maintenance"), open)
        print("VoiceOver announcement: \(open)")
        capture("03-voiceover-announcement")
        let dismiss = try voiceOver.moveForward().utterance
        XCTAssertTrue(dismiss.contains("Dismiss announcement"), dismiss)
        print("VoiceOver next control: \(dismiss)")
        capture("04-voiceover-dismiss")
        XCTAssertTrue(try voiceOver.moveBackward().utterance.contains("Scheduled maintenance"))

        banner.doubleTap()
        let done = app.buttons["announcement.done"]
        XCTAssertTrue(done.waitForExistence(timeout: timeout))
        _ = try focus("Done", with: voiceOver)
        done.doubleTap()
        waitUntilHittable(banner)
        let returned = try voiceOver.currentSpeech().utterance
        XCTAssertTrue(returned.contains("Scheduled maintenance"), returned)
        print("VoiceOver after Done: \(returned)")
        capture("05-voiceover-restored")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    #if compiler(>=6.4)
    @available(iOS 27.0, *)
    @MainActor private func focus(_ phrase: String, with voiceOver: XCUIVoiceOverService) throws -> String {
        var spoken = (try? voiceOver.currentSpeech().utterance) ?? ""
        for _ in 0..<16 {
            if spoken.localizedCaseInsensitiveContains(phrase) { return spoken }
            spoken = try voiceOver.moveForward().utterance
        }
        throw FocusNotFound(phrase: phrase, lastSpoken: spoken)
    }

    private struct FocusNotFound: Error {
        let phrase: String
        let lastSpoken: String
    }
    #endif

    @MainActor private func launchAtAX3(_ scenario: String, announcement: String = "none") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", scenario, "-mockAnnouncement", announcement, "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        return app
    }

    @MainActor private func capture(_ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U3A_PROOF"] == "YES" else { return }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "u3a-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
