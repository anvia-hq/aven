import XCTest

final class ComposerSkillSuggestionUITests: AvenUITestCase {
    @MainActor func testEditsTheQueryAndInsertsAUniqueSkill() {
        let app = launch()
        let field = openComposer(app, in: "s-landing-copy", filter: "idle")
        field.typeText("Try /")

        let review = app.buttons["skillSuggestion.review-changes"]
        let releaseNotes = app.buttons["skillSuggestion.release-notes"]
        let summarize = app.buttons["skillSuggestion.summarize"]
        waitUntilHittable(review)
        XCTAssertEqual(review.label, "review-changes, Repository. Review this repository’s changes.")
        XCTAssertTrue(releaseNotes.label.contains("Personal"))
        XCTAssertTrue(summarize.label.contains("Built-in"))
        XCTAssertEqual(app.buttons.matching(identifier: "skillSuggestion.review-changes").count, 1)
        captureProof(app, "01-skill-catalog")

        field.typeText("zzz")
        XCTAssertTrue(element(app, "skillSuggestionsEmpty").waitForExistence(timeout: timeout))
        XCTAssertEqual(field.value as? String, "Try /zzz")
        captureProof(app, "02-no-matching-skills")

        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "rev")
        waitUntilHittable(review)
        XCTAssertFalse(releaseNotes.exists)
        review.tap()

        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
        app.typeText("next")
        XCTAssertEqual(field.value as? String, "Try /review-changes next")
        XCTAssertFalse(app.buttons["closeSkillSuggestions"].exists)
        captureProof(app, "03-inserted-skill")
    }

    @MainActor func testPersonalAndBuiltInSkillsCanBeUsedWithoutAWorkspace() {
        let app = launch()
        let field = openComposer(app, in: "s-settings-sqlite", filter: "running")
        field.typeText("@")
        XCTAssertTrue(element(app, "fileSuggestionsUnavailable").waitForExistence(timeout: timeout))
        app.typeText(XCUIKeyboardKey.delete.rawValue + "/")

        let summarize = app.buttons["skillSuggestion.summarize"]
        let review = app.buttons["skillSuggestion.review-changes"]
        waitUntilHittable(summarize)
        XCTAssertTrue(review.label.contains("Personal"))
        XCTAssertFalse(review.label.contains("Repository"))
        XCTAssertTrue(app.buttons["skillSuggestion.release-notes"].exists)
        captureProof(app, "04-skills-without-workspace")
        summarize.tap()
        app.typeText("now")
        XCTAssertEqual(field.value as? String, "/summarize now")
    }

    @MainActor func testRejectedSubmitKeepsTheSkillDraftForRetry() {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockFollowUpFailure", "YES"]
        app.launch()
        let field = openComposer(app, in: "s-landing-copy", filter: "idle")
        field.typeText("/sum")
        let skill = app.buttons["skillSuggestion.summarize"]
        waitUntilHittable(skill)
        skill.tap()
        app.typeText("this thread")
        let draft = "/summarize this thread"
        let send = app.buttons["composerSend"]
        waitUntilHittable(send)
        send.tap()

        let retry = app.buttons["composerRetry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "composerError").exists)
        XCTAssertEqual(field.value as? String, draft)
        captureProof(app, "05-skill-draft-after-rejection")

        waitUntilHittable(retry)
        retry.tap()
        let message = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "You: \(draft)"))
        XCTAssertTrue(message.firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor private func openComposer(_ app: XCUIApplication, in session: String, filter: String) -> XCUIElement {
        let chip = app.buttons["filter.\(filter)"]
        waitUntilHittable(chip)
        chip.tap()
        openThread(app, session)
        let field = app.textViews["composerField"]
        waitUntilHittable(field)
        field.tap()
        return field
    }

    @MainActor private func captureProof(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U46_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u46-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
