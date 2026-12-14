import XCTest

final class ShipUITests: AvenUITestCase {
    @MainActor func testDefaultWorkflowIsReadyOnlyInUnshipped() {
        let app = launch()
        openChanges(app, threadID: "s-landing-copy", filter: "idle")
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        selectUnshipped(in: app)

        let review = app.buttons["reviewShip"]
        waitUntilHittable(review)
        XCTAssertTrue(element(app, "shipReady").exists)
        XCTAssertEqual(element(app, "shipReason").label, "Uses Aven’s default workflow.")
        XCTAssertTrue(element(app, "diffFile.content/landing.md").exists)
        captureProof(app, "01-default-workflow-ready")

        review.tap()
        let cancel = app.buttons["Cancel"]
        waitUntilHittable(cancel)
        XCTAssertTrue(app.buttons["Open new PR"].exists)
        XCTAssertTrue(confirmationText(in: app, containing: "aven/4b2531d6").exists)
        captureProof(app, "02-review-readiness")
        captureConfirmationProof(app, "08-open-new-cancel-option")
        cancel.tap()
        XCTAssertTrue(review.exists)
        XCTAssertFalse(element(app, "shipAccepted").exists)
        let turn = app.segmentedControls["diffScope"].buttons["Turn"]
        turn.tap()
        XCTAssertFalse(review.exists)
    }

    @MainActor func testGitHubBlockedShowsTheReasonBeforeTheWebLinkAtAX3() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", "happy", "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        openChanges(app, threadID: "s-terminal-highlight", filter: "idle")
        selectUnshipped(in: app)

        let reason = element(app, "shipReason")
        XCTAssertTrue(reason.waitForExistence(timeout: timeout))
        XCTAssertTrue(reason.label.contains("Connect GitHub"))
        let link = element(app, "shipOpenWeb")
        waitUntilHittable(link)
        XCTAssertLessThanOrEqual(reason.frame.maxY, link.frame.minY)
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureProof(app, "03-github-blocked-ax3")
        if ProcessInfo.processInfo.environment["AVEN_U48_VOICEOVER"] == "YES" {
            try verifySpokenReasonBeforeLink()
        }
    }

    @MainActor private func verifySpokenReasonBeforeLink() throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        if !voiceOver.isEnabled {
            try voiceOver.enable()
            addTeardownBlock { @MainActor in try voiceOver.disable() }
        }
        var speech = (try? voiceOver.currentSpeech().utterance) ?? ""
        for _ in 0..<24 where !speech.contains("Connect GitHub") {
            speech = try voiceOver.moveForward().utterance
        }
        XCTAssertTrue(speech.contains("Connect GitHub"), speech)
        let next = try voiceOver.moveForward().utterance
        XCTAssertTrue(next.contains("Open Aven on the web"), next)
        print("VoiceOver Ship reading order: \(speech) → \(next)")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor func testSharedThreadCannotReviewShip() {
        let app = launch()
        openChanges(app, threadID: "s-file-tree", filter: "idle")
        selectUnshipped(in: app)

        let reason = element(app, "shipReason")
        XCTAssertTrue(reason.waitForExistence(timeout: timeout))
        XCTAssertEqual(reason.label, "Only the person who created this thread can Ship its changes.")
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        XCTAssertFalse(element(app, "shipOpenWeb").exists)
        captureProof(app, "04-shared-read-only")
    }

    @MainActor func testRunningThreadShowsBusyState() {
        let app = launch()
        openChanges(app, threadID: "s-rate-limiter", filter: "running")
        selectUnshipped(in: app)
        XCTAssertTrue(element(app, "shipBusy").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureProof(app, "05-active-run")
    }

    @MainActor func testNoChangesShowsNoShipAction() {
        let app = launch()
        openChanges(app, threadID: "s-changelog", filter: "running")
        selectUnshipped(in: app)
        XCTAssertTrue(element(app, "shipNoChanges").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureProof(app, "06-no-unshipped-changes")
    }

    @MainActor func testRunnerOfflineExplainsWhyShipIsUnavailable() {
        let app = launch()
        openChanges(app, threadID: "s-staging-deploy", filter: "needsInput")
        selectUnshipped(in: app)
        let reason = element(app, "shipReason")
        XCTAssertTrue(reason.waitForExistence(timeout: timeout))
        XCTAssertTrue(reason.label.contains("runner that holds this workspace is offline"))
        XCTAssertFalse(element(app, "shipOpenWeb").exists)
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureProof(app, "07-runner-offline")
    }

    @MainActor func testUpdateDraftPullRequestAtAX3() throws {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), XCUIDevice.shared.voiceOverService.isEnabled {
            try XCUIDevice.shared.voiceOverService.disable()
            addTeardownBlock { @MainActor in try XCUIDevice.shared.voiceOverService.enable() }
        }
        #endif
        let app = launchShip(fixture: "standard", largeText: true)
        openChanges(app, threadID: "s-web-fetch-retry", filter: "idle")
        selectUnshipped(in: app)
        openConfirmation(in: app)

        let update = app.buttons["Update PR #32"]
        waitUntilHittable(update)
        XCTAssertTrue(app.buttons["Open new PR"].exists)
        let branch = "aven/retry-fetch-tests-with-updated-timeout-and-backoff-settings"
        XCTAssertTrue(confirmationText(in: app, containing: branch).exists)
        XCTAssertTrue(confirmationText(in: app, containing: "Repository: aven-agents").exists)
        captureConfirmationProof(app, "02-update-or-open-new-ax3")
        if ProcessInfo.processInfo.environment["AVEN_U49_VOICEOVER"] == "YES" {
            try verifyConfirmationFocus()
        }
        update.tap()
        XCTAssertTrue(element(app, "shipAccepted").waitForExistence(timeout: 10))
    }

    @MainActor func testRejectedRequestRequiresRefreshAndCanRetryOpenPR() {
        let app = launchShip(fixture: "rejectOnce")
        openChanges(app, threadID: "s-web-fetch", filter: "failed")
        selectUnshipped(in: app)
        openConfirmation(in: app)
        captureConfirmationProof(app, "01-open-pr")
        app.buttons["Open PR"].tap()

        let busy = element(app, "shipSubmitting")
        XCTAssertTrue(busy.exists)
        XCTAssertFalse(app.navigationBars["Changes"].buttons["Done"].isEnabled)
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureConfirmationProof(app, "03-submitting")
        XCTAssertTrue(element(app, "shipRejected").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureConfirmationProof(app, "04-rejected-refresh-required")

        app.buttons["refreshShip"].tap()
        openConfirmation(in: app)
        app.buttons["Open PR"].tap()
        XCTAssertTrue(element(app, "shipAccepted").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureConfirmationProof(app, "05-request-accepted")
    }

    @MainActor func testAmbiguousResponseThatWasReceivedCannotResubmitAfterRefresh() {
        let app = launchShip(fixture: "ambiguousOnce")
        openChanges(app, threadID: "s-landing-copy", filter: "idle")
        selectUnshipped(in: app)
        openConfirmation(in: app)
        app.buttons["Open new PR"].tap()
        XCTAssertTrue(element(app, "shipUnconfirmed").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureConfirmationProof(app, "06-unconfirmed")

        app.buttons["refreshShip"].tap()
        let reason = element(app, "shipRecoveryReason")
        XCTAssertTrue(reason.waitForExistence(timeout: 10))
        XCTAssertTrue(reason.label.contains("already in progress"))
        XCTAssertFalse(app.buttons["reviewShip"].exists)
        captureConfirmationProof(app, "07-refresh-blocks-duplicate")
    }

    @MainActor func testShipTranscriptReconnectsToConfirmedPullRequestAndOpensChecks() {
        let app = launchShip(fixture: "reconnectResult")
        startShipTranscript(in: app)
        XCTAssertTrue(element(app, "shipCardAccepted").waitForExistence(timeout: timeout))
        captureTranscriptProof(app, "01-accepted")
        XCTAssertTrue(element(app, "shipCardRunning").waitForExistence(timeout: 15))
        captureTranscriptProof(app, "02-running")
        XCTAssertTrue(element(app, "shipCardWaiting").waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "shipCardConfirmed").exists)
        XCTAssertTrue(element(app, "reconnecting").waitForExistence(timeout: 10))
        captureTranscriptProof(app, "03-reconnecting")

        let checks = app.buttons["shipCardChecks.42"]
        XCTAssertTrue(checks.waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "reconnecting").exists)
        XCTAssertTrue(element(app, "shipCardConfirmed").exists)
        XCTAssertFalse(confirmationText(in: app, containing: "<ship_request>").exists)
        captureTranscriptProof(app, "04-pr-confirmed")
        waitUntilHittable(checks)
        checks.tap()
        let selected = element(app, "checksState.42")
        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        XCTAssertEqual(selected.label, "Checks passed")
        XCTAssertTrue(element(app, "openOnGitHub").exists)
        captureTranscriptProof(app, "05-confirmed-pr-checks")
    }

    @MainActor func testCompletedShipRunWithoutPullRequestKeepsWaitingAfterRefresh() {
        let app = launchShip(fixture: "noPullRequest")
        startShipTranscript(in: app)
        let waiting = element(app, "shipCardWaiting")
        XCTAssertTrue(waiting.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["stopButton"].exists)
        XCTAssertFalse(element(app, "shipCardConfirmed").exists)
        XCTAssertFalse(app.buttons["shipCardChecks.24"].exists)

        let refresh = app.buttons["shipCardRefresh"]
        waitUntilHittable(refresh)
        refresh.tap()
        XCTAssertTrue(waiting.waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "shipCardConfirmed").exists)
        captureTranscriptProof(app, "06-run-complete-waiting-for-pr")
    }

    @MainActor func testShipRunFailureAppearsInTranscript() {
        let app = launchShip(fixture: "runFails")
        startShipTranscript(in: app)
        XCTAssertTrue(element(app, "shipCardFailed").waitForExistence(timeout: 20))
        XCTAssertTrue(confirmationText(in: app, containing: "The runner couldn’t push these changes.").exists)
        XCTAssertFalse(element(app, "shipCardConfirmed").exists)
        captureTranscriptProof(app, "07-run-failed")
    }

    @MainActor private func startShipTranscript(in app: XCUIApplication) {
        openChanges(app, threadID: "s-landing-copy", filter: "idle")
        selectUnshipped(in: app)
        openConfirmation(in: app)
        app.buttons["Open new PR"].tap()
        XCTAssertTrue(element(app, "shipAccepted").waitForExistence(timeout: 10))
        let done = app.navigationBars["Changes"].buttons["Done"]
        waitUntilHittable(done)
        done.tap()
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: timeout))
    }

    @MainActor private func captureTranscriptProof(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U410_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u410-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor private func launchShip(fixture: String, largeText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockShipFixture", fixture]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launch()
        return app
    }

    @MainActor private func openConfirmation(in app: XCUIApplication) {
        let review = app.buttons["reviewShip"]
        waitUntilHittable(review)
        review.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: timeout))
    }

    @MainActor private func confirmationText(in app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    @MainActor private func verifyConfirmationFocus() throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        let enabledHere = !voiceOver.isEnabled
        if enabledHere {
            try voiceOver.enable()
            addTeardownBlock { @MainActor in
                if voiceOver.isEnabled { try voiceOver.disable() }
            }
        }
        defer { if enabledHere { try? voiceOver.disable() } }
        var spoken = (try? voiceOver.currentSpeech().utterance) ?? ""
        for _ in 0..<8 where !spoken.contains("Ship changes?") {
            spoken = try voiceOver.moveBackward().utterance
        }
        XCTAssertTrue(spoken.contains("Ship changes?"), spoken)

        var readingOrder = [spoken]
        for _ in 0..<8 {
            let next = try voiceOver.moveForward().utterance
            readingOrder.append(next)
            if next.contains("Update PR #32") || next.contains("Open new PR") { break }
        }
        print("VoiceOver Ship confirmation: \(readingOrder)")
        let action = try XCTUnwrap(readingOrder.last)
        XCTAssertTrue(action.contains("Update PR #32") || action.contains("Open new PR"), action)
        XCTAssertTrue(readingOrder.dropLast().contains { $0.localizedCaseInsensitiveContains("repository") }, readingOrder.description)
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor private func captureConfirmationProof(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U49_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u49-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor private func openChanges(_ app: XCUIApplication, threadID: String, filter: String) {
        let chip = app.buttons["filter.\(filter)"]
        let firstChip = app.buttons["filter.all"]
        XCTAssertTrue(firstChip.waitForExistence(timeout: 15))
        let rowY = firstChip.frame.midY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<3 where !chip.isHittable {
            let start = origin.withOffset(CGVector(dx: app.frame.width - 30, dy: rowY))
            let end = origin.withOffset(CGVector(dx: 25, dy: rowY))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        waitUntilHittable(chip)
        chip.tap()
        openThread(app, threadID)
        let changes = app.buttons["changesButton"]
        waitUntilHittable(changes)
        changes.tap()
    }

    @MainActor private func selectUnshipped(in app: XCUIApplication) {
        let scope = app.segmentedControls["diffScope"].buttons["Unshipped"]
        waitUntilHittable(scope)
        scope.tap()
    }

    @MainActor private func captureProof(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U48_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u48-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
