import XCTest

final class WorkspaceUITests: AvenUITestCase {
    @MainActor func testSwitchingWorkspaceReloadsThreads() {
        let app = launch()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        let host = element(app, "hostStatusHeader")
        expectation(for: NSPredicate(format: "label CONTAINS %@", "workspace Personal"), evaluatedWith: host)
        waitForExpectations(timeout: timeout)

        let settings = app.tabBars.buttons["Settings"]
        settings.tap()
        let selector = element(app, "workspaceSelector")
        waitUntilHittable(selector)
        XCTAssertEqual(selector.label, "Personal")
        capture(app, "01-settings")

        selector.tap()
        XCTAssertTrue(element(app, "organizationPicker").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["workspace.org-personal"].isEnabled)
        let studio = app.buttons["workspace.org-studio"]
        waitUntilHittable(studio)
        capture(app, "02-picker")
        studio.tap()

        XCTAssertTrue(element(app, "sessionCard.s-studio-release").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "sessionCard.s-auth-refresh").exists)
        XCTAssertTrue(host.label.contains("workspace Studio"), host.label)
        XCTAssertTrue(app.tabBars.buttons["Threads"].isSelected)
        capture(app, "03-studio-threads")

        let activity = app.tabBars.buttons["Activity"]
        activity.tap()
        XCTAssertTrue(element(app, "activityEmpty").waitForExistence(timeout: timeout))

        settings.tap()
        XCTAssertEqual(selector.label, "Studio")
        XCTAssertTrue(reveal(app, "runner.r-studio").exists)
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_SCREENSHOTS"] == "workspace" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "workspace-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
