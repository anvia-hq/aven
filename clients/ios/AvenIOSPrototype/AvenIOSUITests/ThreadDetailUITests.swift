import XCTest

/// Answering, declining and providing secrets from a thread (PRD v0.2 §4 flows 2 and 3,
/// F-20 to F-22). The mock server confirms each answer with events, as a real one does.
final class ThreadDetailUITests: AvenUITestCase {
    /// PRD §4 flow 2: the agent is blocked on a question; answer it and the run carries on.
    @MainActor func testAnswerAQuestionAndTheRunContinues() {
        let app = launch("happy")
        openThread(app, "s-auth-refresh")

        XCTAssertTrue(element(app, "questionCard").waitForExistence(timeout: timeout))
        let field = element(app, "composerField")
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("Only near expiry")
        // The composer moves up with the keyboard; tap Send once both have settled.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
        let send = element(app, "composerSend")
        waitUntilHittable(send)
        send.tap()

        // The server confirms: the composer locks again and the agent is working.
        XCTAssertTrue(element(app, "composerNote").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "workingIndicator").waitForExistence(timeout: timeout))
        // The answer is fixture data the person typed, not copy.
        let bubble = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "You: Only near expiry")).firstMatch
        XCTAssertTrue(bubble.exists)

        element(app, "threadInfoButton").tap()
        XCTAssertTrue(element(app, "threadInfoSheet").waitForExistence(timeout: timeout))
        // The overview names the model and its effort, and copies the branch on a tap.
        XCTAssertTrue(element(app, "infoModel").label.contains("Medium effort"))
        let branch = element(app, "infoBranch")
        XCTAssertTrue(branch.exists)
        captureU2(app, "08-thread-overview")
        branch.tap()
        XCTAssertEqual(branch.value as? String, "Copied")
    }

    @MainActor func testChoiceChipAnswersTheQuestion() {
        let app = launch("happy")
        openThread(app, "s-auth-refresh")

        let chip = element(app, "choice.Near expiry")
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
        chip.tap()
        XCTAssertTrue(element(app, "composerNote").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "workingIndicator").waitForExistence(timeout: timeout))
    }

    /// PRD v0.2 F-21: several questions, one at a time, with a review before sending.
    @MainActor func testAnswerSeveralQuestionsStepByStep() {
        let app = launch("happy")
        openThread(app, "s-cache-layer")

        let open = element(app, "composerOpenForm")
        XCTAssertTrue(open.waitForExistence(timeout: timeout))
        open.tap()
        XCTAssertTrue(element(app, "questionFormSheet").waitForExistence(timeout: timeout))

        // A choice moves on by itself.
        element(app, "choice.Redis").tap()
        let field = element(app, "questionFormField")
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "questionFormNext").isEnabled)
        field.tap()
        field.typeText("Ten minutes")
        element(app, "questionFormNext").tap()
        element(app, "choice.Everyone").tap()

        // Review, then send.
        XCTAssertTrue(element(app, "reviewAnswer.ttl").waitForExistence(timeout: timeout))
        element(app, "questionFormSend").tap()

        XCTAssertTrue(element(app, "composerNote").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "questionFormSheet").exists)
    }

    /// Decline stops the run, so it asks first.
    @MainActor func testDeclineAsksBeforeStoppingTheRun() {
        let app = launch("happy")
        openThread(app, "s-auth-refresh")

        let decline = element(app, "composerDecline")
        XCTAssertTrue(decline.waitForExistence(timeout: timeout))
        decline.tap()
        let confirm = element(app, "confirmDecline")
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()

        let send = app.buttons["composerSend"]
        expectation(for: NSPredicate(format: "label == %@", "Send message"), evaluatedWith: send)
        waitForExpectations(timeout: timeout)
        XCTAssertFalse(element(app, "composerDecline").exists)
        XCTAssertFalse(element(app, "workingIndicator").exists)
    }

    /// PRD v0.2 §4 flow 3: the agent needs a secret; it goes into a masked form, never the thread.
    @MainActor private func openSecretForm(_ app: XCUIApplication, session: String) {
        openThread(app, session)
        let open = element(app, "composerOpenForm")
        XCTAssertTrue(open.waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "composerField").exists)
        open.tap()
        XCTAssertTrue(element(app, "secretFormSheet").waitForExistence(timeout: timeout))
    }

    /// PRD v0.2 F-22: a masked field, kept only for me; the value never shows again.
    @MainActor func testSecretSavedForMeOnly() {
        let app = launch("happy")
        openSecretForm(app, session: "s-staging-deploy")

        // Scope first: the keyboard would cover it. "Only me" is the second choice.
        let scope = app.segmentedControls["secretScope"]
        XCTAssertTrue(scope.waitForExistence(timeout: timeout))
        scope.buttons.element(boundBy: 1).tap()
        let field = app.secureTextFields["secretField.STAGING_DEPLOY_TOKEN"]
        field.tap()
        field.typeText("s3cr3t-value")
        element(app, "secretSave").tap()

        XCTAssertTrue(element(app, "composerNote").waitForExistence(timeout: timeout))
        // The mock server's confirmation names the scope it stored the secret under.
        let saved = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "for you only")).firstMatch
        XCTAssertTrue(saved.exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "s3cr3t")).firstMatch.exists)
    }

    @MainActor func testSecretCanBeSkipped() {
        let app = launch("happy")
        openSecretForm(app, session: "s-staging-deploy")

        element(app, "secretSkip").tap()

        XCTAssertTrue(element(app, "composerNote").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "secretFormSheet").exists)
    }

    /// Only the thread's creator can provide a secret; anyone else sees what is needed.
    @MainActor func testSecretOnSomeoneElsesThreadIsReadOnly() {
        let app = launch("happy")
        openSecretForm(app, session: "s-webhook-key")

        XCTAssertTrue(element(app, "secretCreatorOnly").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.secureTextFields["secretField.WEBHOOK_SIGNING_KEY"].exists)
        XCTAssertFalse(element(app, "secretSave").exists)
    }
}

/// Steering a live run and stopping it (PRD F-23, F-24; Aven decision 0098).
final class SteeringUITests: AvenUITestCase {
    private let running = "s-rate-limiter"

    @MainActor private func type(_ app: XCUIApplication, _ text: String) {
        let field = element(app, "composerField")
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText(text)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
        let send = element(app, "composerSend")
        waitUntilHittable(send)
        send.tap()
    }

    @MainActor func testAMessageSteersTheRun() {
        let app = launch()
        openThread(app, running)
        let direction = "Keep the database schema unchanged."
        type(app, direction)

        // The agent takes it (in UI tests the mock's next step is 0.4 s away, too soon to catch
        // the queued bubble; SteeringTests cover that state) and it joins the transcript.
        let message = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "You: \(direction)"))
            .firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["Noted. Taking that into account."].waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "steerQueued").exists)
        XCTAssertTrue(app.buttons["stopButton"].exists)
        if capturesU2Screenshots, app.keyboards.firstMatch.exists {
            // Drag towards the keyboard to dismiss it, then return to the latest message.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
            start.press(forDuration: 0.05, thenDragTo: end)
            let latest = app.buttons["jumpToLatest"]
            if latest.isHittable { latest.tap() }
        }
        captureU2(app, "01-steering-delivered")
    }

    @MainActor func testARefusedMessageCanBeDiscarded() {
        let app = launch()
        openThread(app, running)
        type(app, "Please refuse this one")

        XCTAssertTrue(element(app, "steerFailed").waitForExistence(timeout: timeout))
        element(app, "steerDiscard").tap()
        XCTAssertFalse(element(app, "steerFailed").exists)
    }

    @MainActor func testStopAsksFirstAndEndsTheRun() {
        let app = launch()
        openThread(app, running)

        element(app, "stopButton").tap()
        let confirm = element(app, "confirmStop")
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element(app, "workingIndicator"))
        waitForExpectations(timeout: timeout)
        XCTAssertFalse(element(app, "stopButton").exists)
        XCTAssertTrue(element(app, "composerField").waitForExistence(timeout: timeout))
        XCTAssertEqual(app.buttons["composerSend"].label, "Send message")
    }
}

final class FollowUpUITests: AvenUITestCase {
    @MainActor func testIdleEffortChangesWithTheModelAndTheRunConfirmsIt() {
        let app = launch()
        openIdleThread(app, "s-landing-copy")
        let nextRun = app.buttons["composerNextRunModel"]
        waitUntilHittable(nextRun)
        XCTAssertEqual(nextRun.label, "Next run")
        XCTAssertEqual(nextRun.value as? String, "Server default")
        nextRun.tap()

        pickerRow(app, "modelOption.anthropic.sonnet").tap()
        let high = pickerRow(app, "modelEffort.high")
        high.tap()
        XCTAssertTrue(high.isSelected)
        captureU43(app, "01-supported-effort")

        pickerRow(app, "modelOption.anthropic.haiku", up: true).tap()
        XCTAssertTrue(pickerRow(app, "modelEffort.low").isSelected)
        XCTAssertFalse(high.exists)
        captureU43(app, "02-corrected-default")

        pickerRow(app, "modelOption.openai.codex", up: true).tap()
        XCTAssertFalse(app.buttons["modelEffort.low"].exists)
        XCTAssertFalse(app.staticTexts["Reasoning effort"].exists)
        captureU43(app, "03-model-without-effort")

        pickerRow(app, "modelOption.anthropic.haiku", up: true).tap()
        XCTAssertTrue(pickerRow(app, "modelEffort.low").isSelected)
        app.buttons["modelPickerDone"].tap()
        waitUntilHittable(nextRun)
        XCTAssertEqual(nextRun.value as? String, "Haiku 4.5 · Low effort")
        XCTAssertFalse(element(app, "activeRunModel").exists)
        captureU43(app, "04-next-run-draft")

        let info = element(app, "threadInfoButton")
        waitUntilHittable(info)
        info.tap()
        let confirmed = element(app, "infoModel")
        XCTAssertTrue(confirmed.waitForExistence(timeout: timeout))
        XCTAssertTrue(confirmed.label.contains("Sonnet 5.5"))
        app.navigationBars["Thread info"].buttons["Done"].tap()

        let field = element(app, "composerField")
        waitUntilHittable(field)
        field.tap()
        field.typeText("Review the updated headings")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
        let send = app.buttons["composerSend"]
        waitUntilHittable(send)
        send.tap()

        let active = element(app, "activeRunModel")
        let modelConfirmed = NSPredicate(format: "label == %@", "Active model, Haiku 4.5 · Low effort")
        expectation(for: modelConfirmed, evaluatedWith: active)
        waitForExpectations(timeout: timeout)
        XCTAssertEqual(send.label, "Send to the agent")
        XCTAssertFalse(nextRun.exists)
        captureU43(app, "05-active-run-model")

        waitUntilHittable(info)
        info.tap()
        XCTAssertTrue(confirmed.waitForExistence(timeout: timeout))
        XCTAssertTrue(confirmed.label.contains("Haiku 4.5 · Low effort"))
        captureU43(app, "06-confirmed-overview")
    }

    @MainActor func testIdleFollowUpShowsProgressKeepsDraftOnFailureAndStartsRunOnRetry() {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockFollowUpFailure", "YES"]
        app.launch()
        openIdleThread(app, "s-landing-copy")
        let field = element(app, "composerField")
        let send = app.buttons["composerSend"]
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        XCTAssertEqual(send.label, "Send message")
        XCTAssertFalse(send.isEnabled)
        capture(app, "01-idle")

        let draft = "Please review the updated headings."
        field.tap()
        field.typeText(draft)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
        waitUntilHittable(send)
        send.tap()
        let busy = NSPredicate(format: "label == %@ AND isEnabled == false", "Sending message")
        expectation(for: busy, evaluatedWith: send)
        waitForExpectations(timeout: timeout)
        XCTAssertEqual(field.value as? String, draft)
        capture(app, "02-sending")

        let retry = app.buttons["composerRetry"]
        waitUntilHittable(retry)
        XCTAssertEqual(field.value as? String, draft)
        XCTAssertFalse(app.buttons["stopButton"].exists)
        capture(app, "03-retry-keeps-draft")
        retry.tap()

        let stop = app.buttons["stopButton"]
        waitUntilHittable(stop)
        let message = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "You: \(draft)"))
        XCTAssertTrue(message.firstMatch.waitForExistence(timeout: timeout))
        XCTAssertEqual(message.count, 1)
        XCTAssertEqual(send.label, "Send to the agent")
        XCTAssertFalse(send.isEnabled)
        XCTAssertFalse(retry.exists)
        capture(app, "04-follow-up-started-run")

        stop.tap()
        let confirm = element(app, "confirmStop")
        waitUntilHittable(confirm)
        confirm.tap()
        expectation(for: NSPredicate(format: "label == %@", "Send message"), evaluatedWith: send)
        waitForExpectations(timeout: timeout)
        XCTAssertFalse(send.isEnabled)
        XCTAssertNotEqual(field.value as? String, draft)
    }

    @MainActor func testOfflineIdleFollowUpIsDisabled() {
        let app = launch("offline")
        openThread(app, "s-landing-copy")
        let banner = element(app, "offlineBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        XCTAssertTrue(banner.label.contains("Thread changes are unavailable while offline."))
        let send = app.buttons["composerSend"]
        XCTAssertTrue(send.waitForExistence(timeout: timeout))
        XCTAssertFalse(send.isEnabled)
        XCTAssertFalse(element(app, "composerField").isEnabled)
        XCTAssertFalse(app.buttons["composerNextRunModel"].isEnabled)
        capture(app, "05-idle-offline")
    }

    @MainActor func testSharedIdleThreadExplainsReadOnlyAccess() {
        let app = launch()
        openIdleThread(app, "s-file-tree")
        XCTAssertTrue(app.staticTexts["This shared thread is read-only."].waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "composerField").exists)
        XCTAssertFalse(app.buttons["composerSend"].exists)
        XCTAssertFalse(app.buttons["composerNextRunModel"].exists)
        capture(app, "06-shared-read-only")
    }

    @MainActor private func openIdleThread(_ app: XCUIApplication, _ sessionID: String) {
        let idle = app.buttons["filter.idle"]
        waitUntilHittable(idle)
        idle.tap()
        openThread(app, sessionID)
    }

    @MainActor private func pickerRow(_ app: XCUIApplication, _ id: String, up: Bool = false) -> XCUIElement {
        let row = reveal(app, id, up: up)
        if !row.isHittable {
            if up { app.swipeDown() } else { app.swipeUp() }
        }
        waitUntilHittable(row)
        return row
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U41_PROOF"] == "YES" else { return }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "u41-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// The thread's changes (PRD F-30).
final class ChangesUITests: AvenUITestCase {
    @MainActor func testChangesListTheFilesOfEachScope() {
        let app = launch()
        openThread(app, "s-rate-limiter")
        element(app, "changesButton").tap()

        XCTAssertTrue(element(app, "diffSummary").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "diffFile.src/tools/token-bucket.ts").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "diffFile.docs/tools.md").exists)

        // All adds what earlier turns changed.
        app.segmentedControls["diffScope"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(element(app, "diffFile.docs/tools.md").waitForExistence(timeout: timeout))

        // A file opens as a unified diff; each line says what happened to it.
        element(app, "diffFile.src/tools/token-bucket.ts").tap()
        XCTAssertTrue(element(app, "fileDiff").waitForExistence(timeout: timeout))
        let added = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@", "Line 1 added: export class TokenBucket")
        ).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: timeout))
    }
}

/// PRD §4 flow 5: review the changes, CI and artifacts of a finished run.
final class ReviewUITests: AvenUITestCase {
    @MainActor func testReviewChangesChecksAndArtifactsAfterRunCompletes() {
        let app = launch("liveUpdates")
        let idle = app.buttons["filter.idle"]
        waitUntilHittable(idle)
        idle.tap()
        openThread(app, "s-rate-limiter")
        let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "All 40 tests pass")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["stopButton"].exists)
        captureU2(app, "02-review-finished")

        app.buttons["changesButton"].tap()
        let totals = element(app, "diffTotals")
        XCTAssertTrue(totals.waitForExistence(timeout: timeout))
        XCTAssertTrue(totals.label.contains("files"), totals.label)
        XCTAssertTrue(totals.label.contains("+"), totals.label)
        XCTAssertTrue(totals.label.contains("−"), totals.label)
        captureU2(app, "03-changes-summary")

        element(app, "diffFile.src/tools/token-bucket.ts").tap()
        XCTAssertTrue(element(app, "fileDiff").waitForExistence(timeout: timeout))
        captureU2(app, "04-file-diff")
        app.navigationBars["token-bucket.ts"].buttons.element(boundBy: 0).tap()
        let changes = app.navigationBars["Changes"]
        let done = changes.buttons["Done"]
        waitUntilHittable(done)
        done.tap()
        XCTAssertTrue(changes.waitForNonExistence(timeout: timeout))

        let timeline = app.scrollViews["sessionDetail"]
        let navigationBar = app.navigationBars.firstMatch
        let pull = app.buttons["pullRequestRow"]
        for _ in 0..<4 where !pull.isHittable || pull.frame.minY < navigationBar.frame.maxY {
            timeline.swipeDown()
        }
        waitUntilHittable(pull)
        XCTAssertGreaterThanOrEqual(pull.frame.minY, navigationBar.frame.maxY)
        pull.tap()
        XCTAssertTrue(element(app, "pullRequestChecks").waitForExistence(timeout: timeout))
        let ci = element(app, "checksState.31")
        XCTAssertTrue(ci.waitForExistence(timeout: timeout))
        XCTAssertEqual(ci.label, "2 checks failing")
        XCTAssertTrue(element(app, "openOnGitHub").exists)
        captureU2(app, "05-pr-ci")
        let checks = app.navigationBars["Pull request"]
        checks.buttons["Done"].tap()
        XCTAssertTrue(checks.waitForNonExistence(timeout: timeout))

        let image = reveal(app, "artifact.limiter-after.png")
        if !image.isHittable { app.swipeUp() }
        waitUntilHittable(image)
        image.tap()
        XCTAssertTrue(element(app, "artifactViewer").waitForExistence(timeout: timeout))
        let loadedImage = element(app, "artifactImage")
        XCTAssertTrue(loadedImage.waitForExistence(timeout: timeout))
        XCTAssertEqual(loadedImage.label, "Image: After: 10 a minute")
        captureU2(app, "06-artifact")
        element(app, "artifactDone").tap()
    }
}

/// A long thread loads its earlier messages on request (PRD F-14).
final class EarlierMessagesUITests: AvenUITestCase {
    @MainActor func testLoadEarlierMessages() {
        let app = launch()
        openThread(app, "s-settings-sqlite")

        let load = reveal(app, "loadEarlier", up: true)
        XCTAssertTrue(load.exists, "button")
        load.tap()
        // The reading position stays put; the newest of the loaded messages sit just above it.
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Moved table 124")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: timeout), "page")
        captureU2(app, "09-earlier-messages")
    }
}
