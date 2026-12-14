import XCTest

final class SignUpUITests: AvenUITestCase {
    @MainActor func testRegistrationShowsValidationAndCreatesAnAccount() {
        let app = launch("registrationEnabled")
        enterServer(app, "aven.example.com")
        let openForm = app.buttons["signIn.createAccount"]
        waitUntilHittable(openForm)
        openForm.tap()

        let name = app.textFields["signUp.name"]
        let email = app.textFields["signUp.email"]
        let password = app.secureTextFields["signUp.password"]
        let submit = app.buttons["signUp.submit"]
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        XCTAssertTrue(email.exists)
        XCTAssertTrue(password.exists)
        XCTAssertFalse(submit.isEnabled)
        capture(app, "01-create-account")

        name.tap()
        name.typeText("Demo Reviewer")
        email.tap()
        let existingEmail = "used@example.com"
        email.typeText(existingEmail)
        enterPasswordAndSubmit(app, password: password)

        let failure = element(app, "signUp.error.sign_up_failed")
        XCTAssertTrue(failure.waitForExistence(timeout: timeout))
        XCTAssertTrue(failure.label.contains("An account already uses this email"))
        XCTAssertEqual(name.value as? String, "Demo Reviewer")
        XCTAssertEqual(email.value as? String, existingEmail)
        capture(app, "02-validation")

        email.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        email.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existingEmail.count))
        email.typeText("new@example.com")
        XCTAssertEqual(email.value as? String, "new@example.com")
        enterPasswordAndSubmit(app, password: password)
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "signUpSheet").exists)
        capture(app, "03-signed-in")
    }

    @MainActor private func enterPasswordAndSubmit(_ app: XCUIApplication, password: XCUIElement) {
        password.tap()
        password.typeText("T")
        // Keep the system's strong password feature enabled and choose manual entry in the test.
        let close = app.buttons["xmark"]
        if close.waitForExistence(timeout: 1), close.isHittable { close.tap() }
        password.typeText("TestPassword9\n")
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_SCREENSHOTS"] == "signup" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "signup-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
