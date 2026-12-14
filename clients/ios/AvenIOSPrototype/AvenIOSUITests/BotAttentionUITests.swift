import XCTest

final class BotAttentionUITests: AvenUITestCase {
    @MainActor func testUnreadMessageClearsWhenTheChatIsRead() {
        let app = launchAttention("message")
        let entry = openActivity(app)
        waitForLabel("New message", on: entry)
        XCTAssertFalse(element(app, "activity.botWeb").exists)
        capture(app, "01-new-message")

        visitChat(app, entry: entry)
        waitForLabel("Bot chat", on: entry, exact: true)
        XCTAssertTrue(element(app, "activity.s-auth-refresh").exists)
        capture(app, "02-message-read")
    }

    @MainActor func testRejectedMarkReadKeepsTheMessageUntilAnotherVisit() {
        let app = launchAttention("message", rejectsFirstRead: true)
        let entry = openActivity(app)
        waitForLabel("New message", on: entry)
        visitChat(app, entry: entry)
        waitForLabel("New message", on: entry)
        capture(app, "03-mark-read-rejected")

        visitChat(app, entry: entry)
        waitForLabel("Bot chat", on: entry, exact: true)
    }

    @MainActor func testQuestionPersistsAndVoiceOverAnnouncesItsReason() throws {
        let app = launchAttention("question", ax3: true)
        let entry = openActivity(app)
        waitForLabel("Needs your answer", on: entry)
        visitChat(app, entry: entry, expectedQuestion: "Which threads should I summarize?")
        waitForLabel("Needs your answer", on: entry)
        XCTAssertFalse(element(app, "activity.botWeb").exists)
        capture(app, "04-question-remains-ax3")

        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            let voiceOver = XCUIDevice.shared.voiceOverService
            if !voiceOver.isEnabled {
                try voiceOver.enable()
                addTeardownBlock { @MainActor in try voiceOver.disable() }
            }
            var spoken = (try? voiceOver.currentSpeech().utterance) ?? ""
            for _ in 0..<18 where !spoken.localizedCaseInsensitiveContains("Needs your answer") {
                spoken = try voiceOver.moveForward().utterance
            }
            XCTAssertTrue(spoken.localizedCaseInsensitiveContains("Bot chat"), spoken)
            XCTAssertTrue(spoken.localizedCaseInsensitiveContains("Needs your answer"), spoken)
            print("VoiceOver Bot attention: \(spoken)")
            capture(app, "05-voiceover-question")
        }
        #endif
    }

    @MainActor func testWebOnlyReasonsShowTheirDestinationAndPersistAfterOpeningChat() {
        for (reason, label, proof) in [
            ("goal", "Goal blocked", "06-blocked-goal"),
            ("schedule", "Schedule failed", "07-failed-schedule"),
        ] {
            let app = launchAttention(reason)
            let entry = openActivity(app)
            waitForLabel(label, on: entry)
            let web = element(app, "activity.botWeb")
            XCTAssertTrue(web.waitForExistence(timeout: timeout))
            XCTAssertTrue(web.isHittable)
            XCTAssertTrue(app.staticTexts["https://aven.example.com/bot"].exists || web.label.contains("aven.example.com/bot"))
            capture(app, proof)

            visitChat(app, entry: entry)
            waitForLabel(label, on: entry)
            XCTAssertTrue(web.exists)
        }
    }

    @MainActor private func launchAttention(_ reason: String, rejectsFirstRead: Bool = false, ax3: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockBotAttention", reason]
        if rejectsFirstRead { app.launchArguments += ["-mockBotReadFailure", "YES"] }
        if ax3 { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launch()
        return app
    }

    @MainActor private func openActivity(_ app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons["Activity"].tap()
        return app.buttons["activity.botChat"]
    }

    @MainActor private func visitChat(_ app: XCUIApplication, entry: XCUIElement, expectedQuestion: String? = nil) {
        waitUntilHittable(entry)
        entry.tap()
        XCTAssertTrue(element(app, "botChat.message.b-0").waitForExistence(timeout: timeout))
        if let expectedQuestion {
            XCTAssertTrue(app.staticTexts[expectedQuestion].waitForExistence(timeout: timeout))
        }
        app.navigationBars.buttons.firstMatch.tap()
    }

    @MainActor private func waitForLabel(_ text: String, on element: XCUIElement, exact: Bool = false) {
        let appears = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: exact ? "isHittable == true AND label == %@" : "isHittable == true AND label CONTAINS %@", text),
            object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [appears], timeout: 12), .completed, element.debugDescription)
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U57_PROOF"] == "YES" else { return }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "u57-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
