import XCTest

final class ActivityUITests: AvenUITestCase {
    @MainActor func testOpensAndClosesAnnouncementWithoutDismissingIt() {
        let app = openActivity(announcement: "long")
        let banner = app.buttons["announcement.open"]
        let dismiss = app.buttons["announcement.dismiss"]
        waitUntilHittable(banner)
        XCTAssertTrue(banner.label.contains("Scheduled maintenance"))
        XCTAssertEqual(dismiss.label, "Dismiss announcement")
        capture(app, "01-activity-banner")

        banner.tap()
        XCTAssertTrue(app.staticTexts["announcement.paragraph.0"].waitForExistence(timeout: timeout))
        capture(app, "02-announcement-detail")
        app.buttons["announcement.done"].tap()
        waitUntilHittable(banner)
        XCTAssertTrue(dismiss.isHittable)

        dismiss.tap()
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertFalse(banner.exists)
        XCTAssertFalse(dismiss.exists)
        capture(app, "03-after-dismiss")
    }

    @MainActor func testAnnouncementUnavailableStillShowsActivityAndMentions() {
        let app = openActivity(announcement: "unavailable")
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["announcement.open"].exists)
        let mention = reveal(app, "activity.mention.s-landing-copy")
        XCTAssertTrue(mention.exists)
        XCTAssertEqual(mention.value as? String, "Unread")
    }

    @MainActor func testLongAnnouncementControlsAndContentAreReachableAtAX3() {
        let app = openActivity(announcement: "long", accessibilitySize: true)
        let banner = app.buttons["announcement.open"]
        waitUntilHittable(banner)
        XCTAssertTrue(app.buttons["announcement.dismiss"].isHittable)
        capture(app, "04-banner-ax3")

        banner.tap()
        XCTAssertTrue(app.staticTexts["announcement.title"].waitForExistence(timeout: timeout))
        capture(app, "05-detail-ax3")
        let end = app.staticTexts["announcement.paragraph.2"]
        app.swipeUp()
        if !end.isHittable { app.swipeUp() }
        XCTAssertTrue(end.isHittable)
        waitUntilHittable(app.buttons["announcement.done"])
    }

    @MainActor private func openActivity(announcement: String, accessibilitySize: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-mockAnnouncement", announcement, "-uiTesting", "YES"]
        if accessibilitySize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launch()
        app.tabBars.buttons["Activity"].tap()
        return app
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_ANNOUNCEMENT_SCREENSHOTS"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "announcements-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
