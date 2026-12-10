import XCTest

/// Shared set-up for the UI tests: launch against a mock scenario and find elements by their
/// accessibility identifier, never by wording that can change. Tabs are the exception: their
/// names are the app's navigation.
class AvenUITestCase: XCTestCase {
    var timeout: TimeInterval { 5 }

    var capturesU2Screenshots: Bool { ProcessInfo.processInfo.environment["AVEN_U2_SCREENSHOTS"] == "YES" }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor func launch(_ scenario: String = "happy") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", scenario, "-uiTesting", "YES"]
        app.launch()
        return app
    }

    @MainActor func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor func captureU2(_ app: XCUIApplication, _ name: String) {
        guard capturesU2Screenshots else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u2-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor func captureU43(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U43_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u43-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    /// Scrolls until an element exists: lists load rows lazily, and with large text a row can
    /// start below the fold. Scrolls down by default; `up` goes back towards the top.
    @MainActor @discardableResult
    func reveal(_ app: XCUIApplication, _ identifier: String, up: Bool = false, swipes: Int = 6) -> XCUIElement {
        let target = element(app, identifier)
        var left = swipes
        while !target.waitForExistence(timeout: left == swipes ? timeout : 1), left > 0 {
            if up { app.swipeDown() } else { app.swipeUp() }
            left -= 1
        }
        return target
    }

    /// Opens a thread from the list.
    @MainActor func openThread(_ app: XCUIApplication, _ sessionId: String) {
        let card = reveal(app, "sessionCard.\(sessionId)")
        XCTAssertTrue(card.exists)
        if !card.isHittable { app.swipeUp() }
        card.tap()
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: timeout))
    }

    /// Waits until an element can be tapped, e.g. while the keyboard moves it.
    @MainActor func waitUntilHittable(_ element: XCUIElement) {
        expectation(for: NSPredicate(format: "isHittable == true AND isEnabled == true"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    @MainActor func assertMinimumTapHeight(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        // A 44-point frame can be reported just below 44 after subtracting its floating-point edges.
        XCTAssertGreaterThanOrEqual(element.frame.height, 44 - 0.000_001, file: file, line: line)
    }

    @MainActor func visibleKeyboardFrame(in app: XCUIApplication) -> CGRect? {
        app.keyboards.allElementsBoundByIndex.lazy.map(\.frame).first {
            $0.intersection(app.frame).height >= 44 && $0.minY < app.frame.maxY
        }
    }

    @MainActor func waitForVisibleKeyboard(in app: XCUIApplication) {
        let visible = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.visibleKeyboardFrame(in: app) != nil }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: timeout), .completed, "The software keyboard must be onscreen.")
    }

    /// Opens the sign-in sheet from a signed-out or expired state, types the address and continues.
    @MainActor func enterServer(_ app: XCUIApplication, _ server: String, from button: String = "signInButton") {
        let signIn = app.buttons[button]
        XCTAssertTrue(signIn.waitForExistence(timeout: timeout))
        signIn.tap()
        let field = app.textFields["signIn.server"]
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText(server)
        app.buttons["signIn.continue"].tap()
    }

    /// Types an email and password and submits.
    @MainActor func signIn(_ app: XCUIApplication, password: String = "secret") {
        let email = app.textFields["signIn.email"]
        XCTAssertTrue(email.waitForExistence(timeout: timeout))
        email.tap()
        email.typeText("me@example.com")
        let field = app.secureTextFields["signIn.password"]
        field.tap()
        field.typeText(password)
        app.buttons["signIn.submit"].tap()
    }
}
