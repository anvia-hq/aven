import XCTest

final class ServerPickerUITests: AvenUITestCase {
    private let sharedThreadID = "s-landing-copy"
    private let primaryTitle = "Tighten landing page copy"
    private let studioTitle = "Review Aven Studio launch copy"

    @MainActor func testSwitchReplacesOpenThreadAndLoadsDestinationTabs() {
        let app = launch()
        let mention = element(app, "activity.mention.\(sharedThreadID)")
        let idle = app.buttons["filter.idle"]
        waitUntilHittable(idle)
        idle.tap()
        openThread(app, sharedThreadID)
        let detail = element(app, "sessionDetail")
        XCTAssertTrue(detail.waitForExistence(timeout: timeout))
        let header = element(app, "threadHeader")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        XCTAssertTrue(header.label.contains(primaryTitle), header.label)
        capture(app, "00-original-thread")

        app.buttons["threadInfoButton"].tap()
        let info = element(app, "threadInfoSheet")
        XCTAssertTrue(info.waitForExistence(timeout: timeout))
        let switchServer = reveal(app, "threadInfo.serverPicker")
        if !switchServer.isHittable { app.swipeUp() }
        waitUntilHittable(switchServer)
        switchServer.tap()
        XCTAssertTrue(element(app, "serverPicker").waitForExistence(timeout: timeout))

        let personal = profile(app, "aven")
        XCTAssertTrue(personal.label.contains("Active"))
        capture(app, "02-profiles")

        let studio = profile(app, "studio")
        waitUntilHittable(studio)
        assertMinimumTapHeight(studio)
        studio.tap()

        let progress = element(app, "serverPicker.progress")
        XCTAssertTrue(progress.exists)
        capture(app, "03-switching")
        XCTAssertTrue(personal.label.contains("Active"))

        let card = element(app, "sessionCard.\(sharedThreadID)")
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        XCTAssertTrue(card.label.contains(studioTitle), card.label)
        XCTAssertFalse(detail.exists)
        XCTAssertFalse(info.exists)
        XCTAssertFalse(element(app, "serverPicker").exists)
        XCTAssertTrue(app.tabBars.buttons["Threads"].isSelected)
        capture(app, "04-studio-threads")

        openThread(app, sharedThreadID)
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        XCTAssertTrue(header.label.contains(studioTitle), header.label)
        XCTAssertFalse(header.label.contains(primaryTitle), header.label)
        app.navigationBars.buttons.firstMatch.tap()

        let activity = app.tabBars.buttons["Activity"]
        waitUntilHittable(activity)
        activity.tap()
        XCTAssertTrue(mention.waitForExistence(timeout: timeout))
        XCTAssertTrue(mention.label.contains(studioTitle), mention.label)
        capture(app, "05-studio-activity")

        app.tabBars.buttons["Settings"].tap()
        let email = reveal(app, "accountEmail")
        XCTAssertTrue(email.exists)
        XCTAssertTrue(email.label.contains("demo@studio.example.com"), email.label)
        XCTAssertTrue(element(app, "settings.serverPicker").label.contains("Aven Studio"))
        capture(app, "06-studio-settings")

        openPicker(app)
        XCTAssertTrue(profile(app, "studio").label.contains("Active"))
        profile(app, "aven").tap()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        XCTAssertFalse(detail.exists)
    }

    @MainActor func testOfflineAndSignedOutProfilesKeepTheActiveContext() {
        let app = launch()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        openPicker(app)
        let archive = profile(app, "archive")
        XCTAssertTrue(archive.label.contains("Offline"))
        archive.tap()
        let error = element(app, "serverPicker.error")
        XCTAssertTrue(error.waitForExistence(timeout: timeout))
        XCTAssertTrue(error.label.contains("Couldn't switch to Aven Archive"), error.label)
        XCTAssertTrue(profile(app, "aven").label.contains("Active"))
        capture(app, "07-offline")

        let lab = profile(app, "lab")
        XCTAssertTrue(lab.label.contains("Sign-in required"))
        lab.tap()
        XCTAssertTrue(error.waitForExistence(timeout: timeout))
        XCTAssertTrue(error.label.contains("Aven Lab needs sign-in"), error.label)
        XCTAssertTrue(profile(app, "aven").label.contains("Active"))
        capture(app, "08-sign-in-required")
    }

    @MainActor func testAddServerUsesSignInAndActivatesTheNewProfile() {
        let app = launch()
        openPicker(app, captureEntry: true)
        let addServer = app.buttons["serverPicker.add"]
        waitUntilHittable(addServer)
        assertMinimumTapHeight(addServer)
        addServer.tap()

        let address = app.textFields["signIn.server"]
        XCTAssertTrue(address.waitForExistence(timeout: timeout))
        capture(app, "09-add-server")
        app.buttons["Close"].tap()
        waitUntilHittable(addServer)
        XCTAssertTrue(profile(app, "aven").label.contains("Active"))

        enterServer(app, "new.example.com", from: "serverPicker.add")
        signIn(app)
        let card = element(app, "sessionCard.\(sharedThreadID)")
        // The newly added profile loads its host and threads before the destination card appears.
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        XCTAssertTrue(card.label.contains("Review new.example.com launch copy"), card.label)
        XCTAssertFalse(element(app, "serverPicker").exists)
        XCTAssertFalse(element(app, "signInSheet").exists)

        openPicker(app)
        let added = profile(app, "new")
        XCTAssertTrue(added.label.contains("Active"), added.label)
        XCTAssertTrue(profile(app, "aven").exists)
        capture(app, "10-added-profile")
    }

    @MainActor func testProfileRowsAndAddServerAreReachableAtAX3() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", "happy", "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        openPicker(app)
        let personal = profile(app, "aven")
        XCTAssertTrue(personal.label.contains("https://aven.example.com"))
        XCTAssertTrue(personal.label.contains("Active"))
        assertMinimumTapHeight(personal)
        capture(app, "11-picker-ax3")

        let addServer = app.buttons["serverPicker.add"]
        for _ in 0..<4 where !addServer.isHittable { app.swipeUp() }
        waitUntilHittable(addServer)
        assertMinimumTapHeight(addServer)
    }

    @MainActor private func openPicker(_ app: XCUIApplication, captureEntry: Bool = false) {
        app.tabBars.buttons["Settings"].tap()
        let selector = app.buttons["settings.serverPicker"]
        waitUntilHittable(selector)
        if captureEntry { capture(app, "01-settings") }
        selector.tap()
        XCTAssertTrue(element(app, "serverPicker").waitForExistence(timeout: timeout))
    }

    @MainActor private func profile(_ app: XCUIApplication, _ host: String) -> XCUIElement {
        element(app, "serverProfile.https://\(host).example.com/api")
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U51_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u51-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
