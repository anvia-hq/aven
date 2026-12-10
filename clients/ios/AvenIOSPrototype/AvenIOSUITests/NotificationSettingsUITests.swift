import XCTest

final class NotificationSettingsUITests: AvenUITestCase {
    override var timeout: TimeInterval { 15 }

    @MainActor func testOptInWaitsForAnExplicitActionThenEnables() {
        let app = openSettings("notDetermined")
        let enable = revealNotification(app, "notifications.enable")
        waitUntilHittable(enable)
        assertMinimumTapHeight(enable)
        let pending = element(app, "notifications.pending")
        let enabled = element(app, "notifications.enabled")
        XCTAssertFalse(pending.exists)
        XCTAssertFalse(enabled.exists)
        capture(app, "01-opt-in")

        enable.tap()
        XCTAssertTrue(pending.waitForExistence(timeout: timeout))
        XCTAssertFalse(enable.exists)
        capture(app, "02-enabling")

        XCTAssertTrue(enabled.waitForExistence(timeout: timeout))
        XCTAssertFalse(pending.exists)
        capture(app, "03-enabled")
    }

    @MainActor func testAllowedPermissionStillNeedsOptInAndCanBeTurnedOff() {
        let app = openSettings("allowed")
        let enable = revealNotification(app, "notifications.enable")
        waitUntilHittable(enable)
        let enabled = element(app, "notifications.enabled")
        XCTAssertFalse(enabled.exists)
        enable.tap()
        XCTAssertTrue(enabled.waitForExistence(timeout: timeout))

        app.tabBars.buttons["Activity"].tap()
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        app.tabBars.buttons["Settings"].tap()
        let disable = revealNotification(app, "notifications.disable")
        waitUntilHittable(disable)
        disable.tap()
        waitUntilHittable(enable)
        XCTAssertFalse(enabled.exists)
        capture(app, "04-turned-off")
    }

    @MainActor func testFailedOptInCanBeRetriedAtAX3() {
        let app = openSettings("failsOnce", ax3: true)
        let enable = revealNotification(app, "notifications.enable")
        waitUntilHittable(enable)
        enable.tap()
        let retry = revealNotification(app, "notifications.retry")
        waitUntilHittable(retry)
        assertMinimumTapHeight(retry)
        XCTAssertTrue(element(app, "notifications.failed").exists)
        XCTAssertFalse(element(app, "notifications.enabled").exists)
        capture(app, "05-failed-ax3")
        retry.tap()
        XCTAssertTrue(element(app, "notifications.enabled").waitForExistence(timeout: timeout))
    }

    @MainActor func testDeniedPermissionOffersIOSSettingsAtAX3() {
        let app = openSettings("denied", ax3: true)
        let open = revealNotification(app, "notifications.openSettings")
        waitUntilHittable(open)
        assertMinimumTapHeight(open)
        XCTAssertTrue(element(app, "notifications.denied").exists)
        XCTAssertFalse(app.buttons["notifications.enable"].exists)
        capture(app, "06-denied-ax3")
        open.tap()
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: timeout))
    }

    @MainActor func testUnsupportedServerKeepsActivityAndItsBadgeAvailable() {
        let app = openSettings("unsupported")
        let unavailable = revealNotification(app, "notifications.unsupported")
        XCTAssertTrue(unavailable.isHittable)
        XCTAssertFalse(app.buttons["notifications.enable"].exists)
        let activity = app.tabBars.buttons["Activity"]
        XCTAssertFalse((activity.value as? String ?? "").isEmpty, "Activity still has a badge")
        capture(app, "07-unsupported")

        activity.tap()
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertFalse((activity.value as? String ?? "").isEmpty, "Activity still has a badge")
        capture(app, "08-activity-still-available")
    }

    @MainActor private func openSettings(_ fixture: String, ax3: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockNotifications", fixture]
        if ax3 { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launch()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        app.tabBars.buttons["Settings"].tap()
        return app
    }

    @MainActor private func revealNotification(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        let list = app.collectionViews["settingsList"]
        XCTAssertTrue(list.waitForExistence(timeout: timeout))
        let row = element(app, identifier)
        let tabBarTop = app.tabBars.firstMatch.frame.minY
        for _ in 0..<8 {
            let isHittable = row.exists && row.isHittable
            if isHittable && row.frame.maxY <= tabBarTop { break }
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: isHittable ? 0.58 : 0.35))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        return row
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U62_PROOF"] == "YES" else { return }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "u62-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
