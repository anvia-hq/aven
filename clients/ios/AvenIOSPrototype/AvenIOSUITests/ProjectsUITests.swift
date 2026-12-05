import XCTest

final class ProjectsUITests: AvenUITestCase {
    @MainActor func testOpensThreadAndReturnsToProjectsIncludingEmptyProject() {
        let app = launch()
        openProjects(app)
        let thread = app.buttons["projectThread.s-rate-limiter"]
        waitUntilHittable(thread)
        capture(app, "01-projects")

        thread.tap()
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.navigationBars["Add rate limiter to web fetch tool"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(thread.waitForExistence(timeout: timeout))

        let empty = reveal(app, "projectEmpty.p-sandbox")
        XCTAssertTrue(empty.exists)
        if !empty.isHittable { app.swipeUp() }
        XCTAssertTrue(empty.isHittable)
        capture(app, "02-empty-project")
    }

    @MainActor func testShowsCachedProjectsAndRecoversAfterRetry() {
        let app = launch("offlineLaunch")
        openProjects(app)
        let banner = element(app, "offlineBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        XCTAssertTrue(banner.label.contains("updated"))
        let thread = app.buttons["projectThread.s-rate-limiter"]
        XCTAssertTrue(thread.waitForExistence(timeout: timeout))
        XCTAssertTrue(thread.label.contains("Last known"))
        XCTAssertFalse(element(app, "projectSection.p-landing").exists)
        capture(app, "03-saved-projects")

        app.buttons["offlineRetryButton"].tap()
        XCTAssertTrue(app.buttons["projectThread.s-rate-limiter"].waitForExistence(timeout: timeout))
        expectation(for: NSPredicate(format: "NOT (label CONTAINS %@)", "Last known"), evaluatedWith: thread)
        waitForExpectations(timeout: timeout)
        XCTAssertFalse(banner.exists)
    }

    @MainActor func testWorkspaceChangeShowsOnlyTheNewWorkspaceProjects() {
        let app = launch()
        openProjects(app)
        XCTAssertTrue(element(app, "projectSection.p-agents").waitForExistence(timeout: timeout))

        app.tabBars.buttons["Settings"].tap()
        let selector = element(app, "workspaceSelector")
        waitUntilHittable(selector)
        selector.tap()
        let studio = app.buttons["workspace.org-studio"]
        waitUntilHittable(studio)
        studio.tap()

        XCTAssertTrue(element(app, "sessionCard.s-studio-release").waitForExistence(timeout: timeout))
        openProjects(app)
        XCTAssertTrue(element(app, "projectSection.p-studio").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["projectThread.s-studio-release"].exists)
        XCTAssertFalse(element(app, "projectSection.p-agents").exists)
        capture(app, "04-studio-projects")
    }

    @MainActor func testThreadsToolbarAndSearchRemainReachableAtAX3() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", "happy", "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        waitUntilHittable(app.buttons["newSessionButton"])
        waitUntilHittable(app.buttons["projectsButton"])
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))

        // The native search drawer can start collapsed until the list is pulled down.
        let search = app.searchFields.firstMatch
        if !search.isHittable { app.swipeDown() }
        waitUntilHittable(search)
        capture(app, "05-threads-ax3")
    }

    @MainActor private func openProjects(_ app: XCUIApplication) {
        let button = app.buttons["projectsButton"]
        waitUntilHittable(button)
        button.tap()
        XCTAssertTrue(app.navigationBars["Projects"].waitForExistence(timeout: timeout))
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_PROJECTS_SCREENSHOTS"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "projects-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
