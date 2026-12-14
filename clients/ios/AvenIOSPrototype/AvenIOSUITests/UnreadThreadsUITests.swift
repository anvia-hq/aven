import XCTest

final class UnreadThreadsUITests: AvenUITestCase {
    @MainActor func testFinishedRunShowsNewUntilTheThreadIsOpened() {
        let app = launch("liveUpdates")
        let idle = app.buttons["filter.idle"]
        waitUntilHittable(idle)
        idle.tap()

        let row = element(app, "sessionCard.s-rate-limiter")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        XCTAssertTrue(row.label.contains(", New,"), row.label)
        capture(app, "01-finished-unread")

        row.tap()
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: timeout))
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "All 40 tests pass")).firstMatch
                .waitForExistence(timeout: timeout))
        capture(app, "02-thread-opened")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        XCTAssertFalse(row.label.contains(", New,"), row.label)
        capture(app, "03-back-after-reading")
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_SCREENSHOTS"] == "unread" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "unread-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
