import XCTest

/// Signing in, and the server states around it (PRD F-01, F-01a, F-02).
final class SignInUITests: AvenUITestCase {
    /// PRD F-01: address, then email and password; the thread list loads after sign-in.
    @MainActor func testSignedOutScenarioSignsInAndLoadsThreads() {
        let app = launch("signedOut")
        enterServer(app, "aven.example.com")
        XCTAssertTrue(app.textFields["signIn.email"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["signIn.submit"].isEnabled)
        XCTAssertFalse(app.buttons["signIn.createAccount"].exists)

        signIn(app)

        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
    }

    @MainActor func testWrongPasswordExplainsAndKeepsTheForm() {
        let app = launch("signedOut")
        enterServer(app, "aven.example.com")
        signIn(app, password: "wrong")

        XCTAssertTrue(element(app, "signIn.error.sign_in_failed").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.textFields["signIn.email"].exists)
    }

    @MainActor func testUnreachableServerExplainsWhy() {
        let app = launch("signedOut")
        enterServer(app, "unreachable.example.com")
        XCTAssertTrue(element(app, "signIn.error.server_unreachable").waitForExistence(timeout: timeout))
    }

    /// PRD F-01a: a GitHub-only server is explained before anyone types a password.
    @MainActor func testGitHubOnlyServerExplainsWhyEmailSignInIsMissing() {
        let app = launch("githubOnly")
        enterServer(app, "aven.example.com")
        XCTAssertTrue(element(app, "signIn.emailSignInOff").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["signIn.openWeb"].exists)
        XCTAssertFalse(app.textFields["signIn.email"].exists)
        XCTAssertFalse(app.buttons["signIn.github"].exists)
        captureGitHubSignIn(app, "01-legacy-web-fallback")
    }

    /// PRD F-02: a `401` keeps the threads on screen under a banner; signing in again clears it.
    @MainActor func testExpiredSessionShowsABannerAndSignsInAgain() {
        let app = launch("sessionExpired")
        let card = element(app, "sessionCard.s-auth-refresh")
        XCTAssertTrue(card.waitForExistence(timeout: timeout))

        // Returning to the app reloads the current session and the server now answers 401.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: timeout))
        app.activate()
        let banner = element(app, "sessionExpiredBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: 12))
        XCTAssertTrue(card.exists)
        XCTAssertFalse(app.buttons["newSessionButton"].isEnabled)
        XCTAssertEqual(card.value as? String, "Read only")

        openThread(app, "s-auth-refresh")
        XCTAssertTrue(element(app, "sessionExpiredBanner").exists)
        XCTAssertTrue(app.buttons["choice.Near expiry"].exists)
        XCTAssertFalse(app.buttons["choice.Near expiry"].isEnabled)
        XCTAssertFalse(app.buttons["composerDecline"].isEnabled)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        enterServer(app, "aven.example.com", from: "sessionExpiredSignIn")
        signIn(app)

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: banner)
        waitForExpectations(timeout: timeout)
        XCTAssertTrue(app.buttons["newSessionButton"].isEnabled)
    }

    @MainActor func testUnsupportedServerExplainsWithoutRetry() {
        let app = launch("incompatible")
        XCTAssertTrue(element(app, "incompatibleState").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["retryButton"].exists)
    }
}

final class GitHubSignInUITests: AvenUITestCase {
    override var timeout: TimeInterval { 12 }

    @MainActor func testOffersEmailAlongsideGitHubWhenEnabled() {
        let app = launchGitHubSignIn("available")
        enterServer(app, "aven.example.com")
        let github = app.buttons["signIn.github"]
        waitUntilHittable(github)
        assertMinimumTapHeight(github)
        XCTAssertTrue(app.textFields["signIn.email"].isHittable)
        XCTAssertFalse(app.buttons["signIn.openWeb"].exists)
        captureGitHubSignIn(app, "02-github-and-email")

        signIn(app)
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
    }

    @MainActor func testGitHubOnlyCanSignInAtAX3() {
        let app = launchGitHubSignIn("githubOnly", ax3: true)
        enterServer(app, "aven.example.com")
        let github = app.buttons["signIn.github"]
        waitUntilHittable(github)
        assertMinimumTapHeight(github)
        XCTAssertFalse(app.textFields["signIn.email"].exists)
        XCTAssertFalse(app.buttons["signIn.openWeb"].exists)
        captureGitHubSignIn(app, "03-native-github-only-ax3")

        github.tap()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
    }

    @MainActor func testCancelThenRetrySignsInToTheSelectedProfile() {
        let app = launchGitHubSignIn("cancelThenFail", scenario: "happy")
        app.tabBars.buttons["Settings"].tap()
        let picker = element(app, "settings.serverPicker")
        waitUntilHittable(picker)
        picker.tap()
        let lab = reveal(app, "serverProfile.https://lab.example.com/api")
        waitUntilHittable(lab)
        lab.tap()
        let recover = reveal(app, "serverPicker.recoverSignIn")
        waitUntilHittable(recover)
        recover.tap()
        let address = app.textFields["signIn.server"]
        XCTAssertTrue(address.waitForExistence(timeout: timeout))
        XCTAssertEqual(address.value as? String, "https://lab.example.com/api")
        XCTAssertFalse(address.isEnabled)
        app.buttons["signIn.continue"].tap()

        let github = app.buttons["signIn.github"]
        waitUntilHittable(github)
        github.tap()
        let cancel = app.buttons["signIn.githubCancel"]
        waitUntilHittable(cancel)
        XCTAssertTrue(element(app, "signIn.githubProgress").exists)
        XCTAssertFalse(app.textFields["signIn.email"].isEnabled)
        captureGitHubSignIn(app, "04-github-in-progress")
        cancel.tap()
        waitUntilHittable(github)
        XCTAssertTrue(app.textFields["signIn.email"].isEnabled)
        let failure = element(app, "signIn.error.github_sign_in_failed")
        XCTAssertFalse(failure.exists)
        captureGitHubSignIn(app, "05-cancel-restores-options")

        github.tap()
        XCTAssertTrue(failure.waitForExistence(timeout: timeout))
        waitUntilHittable(github)
        captureGitHubSignIn(app, "06-github-failed-can-retry")
        github.tap()

        let card = element(app, "sessionCard.s-landing-copy")
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        XCTAssertTrue(card.label.contains("Review Aven Lab launch copy"), card.label)
        XCTAssertFalse(address.exists)
        captureGitHubSignIn(app, "07-selected-profile-signed-in")
    }

    @MainActor private func launchGitHubSignIn(_ fixture: String, scenario: String = "signedOut", ax3: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", scenario, "-uiTesting", "YES", "-mockGitHubSignIn", fixture]
        if ax3 {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launch()
        return app
    }
}

@MainActor private func captureGitHubSignIn(_ app: XCUIApplication, _ name: String) {
    guard ProcessInfo.processInfo.environment["AVEN_U61_PROOF"] == "YES" else { return }
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "u61-\(name)"
    attachment.lifetime = .keepAlways
    XCTContext.runActivity(named: name) { $0.add(attachment) }
}
