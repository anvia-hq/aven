import XCTest

/// Pin, archive and rename from the thread list (PRD F-16).
final class ThreadActionsUITests: AvenUITestCase {
    private let thread = "s-landing-copy"

    @MainActor func testSwipeRightPinsAThread() {
        let app = launch()
        let idle = element(app, "filter.idle")
        waitUntilHittable(idle)
        idle.tap()
        let row = reveal(app, "sessionCard.\(thread)")
        waitUntilHittable(row)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        let pin = element(app, "pin.\(thread)")
        waitUntilHittable(pin)
        pin.tap()

        XCTAssertTrue(reveal(app, "pinnedSection", up: true).exists)
        captureU2(app, "12-pinned")
    }

    @MainActor func testSwipeLeftArchivesAThread() {
        let app = launch()
        let row = reveal(app, "sessionCard.\(thread)")
        row.swipeLeft()
        let archive = element(app, "archive.\(thread)")
        if archive.waitForExistence(timeout: 2) { archive.tap() }

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element(app, "sessionCard.\(thread)"))
        waitForExpectations(timeout: timeout)

        reveal(app, "filter.archived", up: true).tap()
        XCTAssertTrue(reveal(app, "sessionCard.\(thread)").exists)
    }

    @MainActor func testRenameFromTheMenu() {
        let app = launch()
        let row = reveal(app, "sessionCard.\(thread)")
        row.press(forDuration: 1.0)
        app.buttons["Rename"].tap()

        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.typeText(" v2")
        element(app, "renameConfirm").tap()

        let renamed = NSPredicate(format: "label CONTAINS %@", "Tighten landing page copy v2")
        expectation(for: renamed, evaluatedWith: element(app, "sessionCard.\(thread)"))
        waitForExpectations(timeout: timeout)
    }
}
