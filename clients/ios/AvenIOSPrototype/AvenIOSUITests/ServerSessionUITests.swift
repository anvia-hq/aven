import XCTest

final class ServerSessionUITests: AvenUITestCase {
    override var timeout: TimeInterval { 12 }
    @MainActor func testSignOutKeepsOtherServerUsableAndRequiresSignInToReturn() {
        let app = launch()
        openPicker(app)
        manage(app, "aven", action: "Sign out")
        let confirmation = app.alerts["Sign out of Aven Personal?"]
        capture(app, "01-sign-out-confirmation")
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(profile(app, "aven").label.contains("Active"))

        manage(app, "aven", action: "Sign out")
        confirmation.buttons["Sign out"].tap()
        let personal = profile(app, "aven")
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Sign-in required"), evaluatedWith: personal)
        waitForExpectations(timeout: timeout)
        XCTAssertFalse(personal.label.contains("Active"))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        capture(app, "02-signed-out-profile")

        waitUntilHittable(profile(app, "studio"))
        profile(app, "studio").tap()
        let studioThread = element(app, "sessionCard.s-landing-copy")
        XCTAssertTrue(studioThread.waitForExistence(timeout: timeout))
        XCTAssertTrue(studioThread.label.contains("Review Aven Studio launch copy"))

        openPicker(app)
        waitUntilHittable(personal)
        personal.tap()
        let signInButton = app.buttons["serverPicker.recoverSignIn"]
        waitUntilHittable(signInButton)
        XCTAssertTrue(profile(app, "studio").label.contains("Active"))
        capture(app, "03-recover-personal-from-studio")
        signInButton.tap()
        let address = app.textFields["signIn.server"]
        XCTAssertTrue(address.waitForExistence(timeout: timeout))
        XCTAssertEqual(address.value as? String, "https://aven.example.com/api")
        XCTAssertFalse(address.isEnabled)
        capture(app, "04-targeted-sign-in")
        app.buttons["signIn.continue"].tap()
        signIn(app)
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        openPicker(app)
        XCTAssertTrue(personal.label.contains("Active"))
        XCTAssertTrue(profile(app, "studio").label.contains("Online"))
    }

    @MainActor func testCancelAndRemoveInactiveProfileKeepCurrentContext() {
        let app = launch()
        openPicker(app)
        manage(app, "studio", action: "Remove")
        let confirmation = app.alerts["Remove Aven Studio?"]
        capture(app, "05-remove-confirmation")
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(profile(app, "studio").exists)
        XCTAssertTrue(profile(app, "aven").label.contains("Active"))

        manage(app, "studio", action: "Remove")
        confirmation.buttons["Remove"].tap()
        XCTAssertTrue(profile(app, "studio").waitForNonExistence(timeout: timeout))
        XCTAssertTrue(profile(app, "aven").label.contains("Active"))
        XCTAssertTrue(app.buttons["Done"].exists)
        XCTAssertTrue(profile(app, "lab").exists)
        capture(app, "06-inactive-profile-removed")
    }

    @MainActor func testFailedSignOutKeepsActiveProfileAndCanBeRetried() {
        let app = launchProfileFixture("mockProfileSignOutFailure")
        openPicker(app)
        manage(app, "aven", action: "Sign out")
        let confirmation = app.alerts["Sign out of Aven Personal?"]
        confirmation.buttons["Sign out"].tap()

        let retry = app.buttons["serverPicker.retry"]
        waitUntilHittable(retry)
        let failure = element(app, "serverPicker.error")
        XCTAssertTrue(failure.label.contains("Couldn't sign out of Aven Personal"))
        XCTAssertTrue(profile(app, "aven").label.contains("Active"))
        capture(app, "07-sign-out-retry")

        retry.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: timeout))
        confirmation.buttons["Sign out"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Sign-in required"), evaluatedWith: profile(app, "aven"))
        waitForExpectations(timeout: timeout)
    }

    @MainActor func testRemovingLastActiveProfileOpensEmptyPicker() {
        let app = launchProfileFixture("mockSingleProfile")
        openPicker(app)
        capture(app, "08-last-profile")
        manage(app, "aven", action: "Remove")
        app.alerts["Remove Aven Personal?"].buttons["Remove"].tap()

        XCTAssertTrue(element(app, "serverPicker.empty").waitForExistence(timeout: timeout))
        XCTAssertFalse(profile(app, "aven").exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.buttons["Done"].exists)
        capture(app, "09-no-profiles")
        app.buttons["serverPicker.add"].tap()
        XCTAssertTrue(app.textFields["signIn.server"].waitForExistence(timeout: timeout))
    }

    @MainActor private func launchProfileFixture(_ argument: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-\(argument)", "YES"]
        app.launch()
        return app
    }

    @MainActor private func openPicker(_ app: XCUIApplication) {
        app.tabBars.buttons["Settings"].tap()
        let selector = app.buttons["settings.serverPicker"]
        waitUntilHittable(selector)
        selector.tap()
        XCTAssertTrue(element(app, "serverPicker").waitForExistence(timeout: timeout))
    }

    @MainActor private func profile(_ app: XCUIApplication, _ host: String) -> XCUIElement {
        element(app, "serverProfile.https://\(host).example.com/api")
    }

    @MainActor private func manage(_ app: XCUIApplication, _ host: String, action: String) {
        let menu = app.buttons["manage.serverProfile.https://\(host).example.com/api"]
        waitUntilHittable(menu)
        menu.tap()
        let button = app.buttons[action]
        waitUntilHittable(button)
        button.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: timeout))
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U52_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u52-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
