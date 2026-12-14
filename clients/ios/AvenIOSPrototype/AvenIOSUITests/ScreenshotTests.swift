import XCTest

/// Screenshots of every P0 screen for the checkpoints (`scripts/screenshots.sh`). Skipped in the
/// normal suite; the script turns it on and exports the images from the result bundle.
final class ScreenshotTests: AvenUITestCase {
    /// `default` or `ax3`, set by the script.
    private var size: String { ProcessInfo.processInfo.environment["AVEN_SCREENSHOTS"] ?? "" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(size.isEmpty, "Run scripts/screenshots.sh to take screenshots.")
    }

    @MainActor private func launchSized(_ scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", scenario, "-uiTesting", "YES"]
        if size == "ax3" {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launch()
        return app
    }

    @MainActor private func shoot(_ app: XCUIApplication, _ name: String) {
        // Let sheets and pushes settle.
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "settle")], timeout: 1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(size)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testThreadScreens() {
        let app = launchSized("happy")
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        shoot(app, "01-threads")

        openThread(app, "s-auth-refresh")
        XCTAssertTrue(element(app, "composerField").waitForExistence(timeout: timeout))
        shoot(app, "02-thread-question")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        openThread(app, "s-cache-layer")
        element(app, "composerOpenForm").tap()
        XCTAssertTrue(element(app, "questionFormSheet").waitForExistence(timeout: timeout))
        shoot(app, "03-question-sheet")
    }

    @MainActor func testSecretScreens() {
        let app = launchSized("happy")
        openThread(app, "s-staging-deploy")
        element(app, "composerOpenForm").tap()
        XCTAssertTrue(element(app, "secretFormSheet").waitForExistence(timeout: timeout))
        shoot(app, "04-secret-sheet")

        app.terminate()
        let other = launchSized("happy")
        openThread(other, "s-webhook-key")
        element(other, "composerOpenForm").tap()
        XCTAssertTrue(element(other, "secretCreatorOnly").waitForExistence(timeout: timeout))
        shoot(other, "05-secret-not-creator")
    }

    @MainActor func testTabs() {
        let app = launchSized("happy")
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        app.tabBars.buttons["Activity"].tap()
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        shoot(app, "06-activity")

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element(app, "settingsList").waitForExistence(timeout: timeout))
        shoot(app, "07-settings")
        XCTAssertTrue(reveal(app, "runner.r-macbook").exists)
        shoot(app, "07b-settings-runners")
    }

    @MainActor func testListStates() {
        for (scenario, name, marker) in [
            ("empty", "08-empty", "emptyState"),
            ("offline", "09-offline", "offlineBanner"),
            ("incompatible", "10-incompatible", "incompatibleState"),
        ] {
            let app = launchSized(scenario)
            XCTAssertTrue(element(app, marker).waitForExistence(timeout: timeout))
            shoot(app, name)
            app.terminate()
        }
    }

    @MainActor func testSignIn() {
        let app = launchSized("signedOut")
        let signIn = element(app, "signInButton")
        XCTAssertTrue(signIn.waitForExistence(timeout: timeout))
        shoot(app, "11-signed-out")
        signIn.tap()
        XCTAssertTrue(app.textFields["signIn.server"].waitForExistence(timeout: timeout))
        shoot(app, "12-sign-in")
    }
}
