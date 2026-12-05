import XCTest

/// Xcode's accessibility audit (the checks Accessibility Inspector runs) on every P0 screen,
/// against the mock server (PRD §12, U1.9). An issue fails the test with its description.
///
/// Three audits are left out because they misreport on this app; each is checked another way:
/// - `.dynamicType` flags plain SwiftUI system-font text (the thread title, message bodies) as
///   "partially unsupported".
/// - `.textClipped` predicts clipping "at larger sizes" for text that wraps, or whose layout
///   stacks at accessibility sizes, and for the system search and text fields.
///   Both are checked with AX3 screenshots on the smallest iPhone (U1.9 notes in `tasks/todo-ui.md`).
/// - `.contrast` flags light text on near-black (13:1) and the system's glass toolbar buttons;
///   contrast is checked exactly on the colour tokens in `ColorContrastTests`.
final class AccessibilityAuditTests: AvenUITestCase {
    override func setUpWithError() throws {
        // Report every issue on a screen, not only the first.
        continueAfterFailure = true
    }

    @MainActor private func audit(_ app: XCUIApplication, _ screen: String) throws {
        // Let a sheet or push finish sliding in: moving elements read as clipped.
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "settle")], timeout: 1)
        let audits = XCUIAccessibilityAuditType.all.subtracting([.dynamicType, .textClipped, .contrast])
        try app.performAccessibilityAudit(for: audits) { issue in
            let element = issue.element.map { "\($0.elementType) id=\($0.identifier) label=\($0.label)" } ?? "no element"
            XCTFail(
                "\(screen): \(issue.compactDescription) — \(element) — \(issue.detailedDescription)")
            return true
        }
    }

    @MainActor func testThreadList() throws {
        let app = launch()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        try audit(app, "Thread list")
    }

    @MainActor func testThreadWithAQuestion() throws {
        let app = launch()
        element(app, "sessionCard.s-auth-refresh").tap()
        XCTAssertTrue(element(app, "composerField").waitForExistence(timeout: timeout))
        try audit(app, "Thread with a question")
    }

    @MainActor func testQuestionSheet() throws {
        let app = launch()
        let card = element(app, "sessionCard.s-cache-layer")
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        card.tap()
        element(app, "composerOpenForm").tap()
        XCTAssertTrue(element(app, "questionFormSheet").waitForExistence(timeout: timeout))
        try audit(app, "Question sheet")
    }

    @MainActor func testSecretSheet() throws {
        let app = launch()
        element(app, "sessionCard.s-staging-deploy").tap()
        element(app, "composerOpenForm").tap()
        XCTAssertTrue(element(app, "secretFormSheet").waitForExistence(timeout: timeout))
        try audit(app, "Secret sheet")
    }

    @MainActor func testActivity() throws {
        let app = launch()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        app.tabBars.buttons["Activity"].tap()
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        try audit(app, "Activity")
    }

    @MainActor func testSettings() throws {
        let app = launch()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element(app, "runner.r-macbook").waitForExistence(timeout: timeout))
        try audit(app, "Settings")
    }

    @MainActor func testSignIn() throws {
        let app = launch("signedOut")
        let signIn = element(app, "signInButton")
        XCTAssertTrue(signIn.waitForExistence(timeout: timeout))
        signIn.tap()
        try audit(app, "Sign in")
    }
}
