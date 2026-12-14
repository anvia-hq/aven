import XCTest

final class NotificationRouteUITests: AvenUITestCase {
    override var timeout: TimeInterval { 18 }

    @MainActor func testColdStartShowsLoadingThenOpensTheThread() {
        let app = launchRoute("thread", cold: true)
        let loading = element(app, "notificationRoute.loading")
        XCTAssertTrue(loading.waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "threadHeader").exists)
        capture(app, "01-cold-opening")
        assertThread("Fix auth refresh", app)
        capture(app, "02-cold-thread")
    }

    @MainActor func testWarmDuplicateReplacesTheOldStackWithOneDestination() {
        let app = launchRoute("duplicate")
        openThread(app, "s-auth-refresh")
        assertThread("Fix auth refresh", app)
        tapNotification(app)
        assertThread("Deploy preview to staging", app)
        capture(app, "03-warm-deduplicated")
        backToThreads(app, expectedCard: "s-staging-deploy")
    }

    @MainActor func testOpensTheThreadInAnotherProfile() {
        let app = launchRoute("otherProfile")
        openThread(app, "s-auth-refresh")
        tapNotification(app)
        assertThread("Review Aven Studio launch copy", app)
        capture(app, "04-other-profile")
        backToThreads(app, expectedCard: "s-landing-copy")
        XCTAssertTrue(element(app, "hostStatusHeader").label.contains("studio.example.com"))
    }

    @MainActor func testOpensTheThreadInAnotherWorkspace() {
        let app = launchRoute("otherWorkspace")
        waitForHome(app)
        tapNotification(app)
        assertThread("Review the release notes", app)
        capture(app, "05-other-workspace")
        backToThreads(app, expectedCard: "s-studio-release")
        XCTAssertFalse(element(app, "sessionCard.s-auth-refresh").exists)
    }

    @MainActor func testRevokedAccessHidesTheOldThreadAndItsContent() {
        let app = launchRoute("denied", ax3: true)
        openThread(app, "s-auth-refresh")
        XCTAssertTrue(app.navigationBars["Fix auth refresh"].exists)
        let oldQuestion = element(app, "questionCard")
        XCTAssertTrue(oldQuestion.waitForExistence(timeout: timeout))
        tapNotification(app)
        XCTAssertTrue(element(app, "notificationRoute.loading").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.navigationBars["Fix auth refresh"].exists)
        XCTAssertFalse(oldQuestion.exists)
        assertFallback("Thread unavailable", app)
        XCTAssertFalse(app.navigationBars["Fix auth refresh"].exists)
        XCTAssertFalse(oldQuestion.exists)
        capture(app, "06-access-revoked-ax3")
        app.buttons["notificationRoute.recover"].tap()
        waitForHome(app, card: "s-staging-deploy")
        XCTAssertFalse(element(app, "sessionCard.s-auth-refresh").exists)
    }

    @MainActor func testSignInRequiredOffersSettingsWithoutThreadDetails() {
        let app = launchRoute("signedOut", cold: true)
        assertFallback("Sign in required", app)
        capture(app, "07-sign-in-required")
        app.buttons["notificationRoute.recover"].tap()
        XCTAssertTrue(element(app, "settingsList").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.tabBars.buttons["Settings"].isSelected)
    }

    @MainActor func testMissingProfileOffersSettingsWithoutThreadDetails() {
        let app = launchRoute("missingProfile", cold: true)
        assertFallback("Server profile unavailable", app)
        capture(app, "08-profile-unavailable")
        app.buttons["notificationRoute.recover"].tap()
        XCTAssertTrue(element(app, "settingsList").waitForExistence(timeout: timeout))
    }

    @MainActor func testMissingThreadOffersReturnToThreads() {
        let app = launchRoute("unavailable", cold: true)
        assertFallback("Thread unavailable", app)
        capture(app, "09-thread-unavailable")
        app.buttons["notificationRoute.recover"].tap()
        waitForHome(app)
    }

    @MainActor private func launchRoute(_ fixture: String, cold: Bool = false, ax3: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockNotificationRoute", fixture]
        if cold { app.launchArguments += ["-mockNotificationColdStart", "YES"] }
        if ax3 { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launch()
        return app
    }

    @MainActor private func tapNotification(_ app: XCUIApplication) {
        let tap = app.buttons["mockNotification.tap"]
        waitUntilHittable(tap)
        tap.tap()
    }

    @MainActor private func assertThread(_ title: String, _ app: XCUIApplication) {
        let header = element(app, "threadHeader")
        let expected = NSPredicate(format: "exists == true AND label CONTAINS %@", title)
        expectation(for: expected, evaluatedWith: header)
        waitForExpectations(timeout: timeout)
        XCTAssertTrue(element(app, "sessionDetail").exists)
        XCTAssertFalse(element(app, "notificationRoute.loading").exists)
    }

    @MainActor private func assertFallback(_ title: String, _ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: timeout))
        waitUntilHittable(app.buttons["notificationRoute.recover"])
        XCTAssertFalse(element(app, "threadHeader").exists)
        XCTAssertFalse(element(app, "sessionDetail").exists)
    }

    @MainActor private func waitForHome(_ app: XCUIApplication, card: String = "s-auth-refresh") {
        XCTAssertTrue(element(app, "sessionCard.\(card)").waitForExistence(timeout: timeout))
    }

    @MainActor private func backToThreads(_ app: XCUIApplication, expectedCard: String) {
        app.navigationBars.buttons.firstMatch.tap()
        waitForHome(app, card: expectedCard)
        XCTAssertFalse(element(app, "sessionDetail").exists)
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U63_PROOF"] == "YES" else { return }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "u63-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
