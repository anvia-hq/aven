import UIKit
import XCTest

/// Opt-in simulator verification. The host picks the simulator's actual appearance.
final class SystemAppearanceProofTests: AvenUITestCase {
    private var proof: String { ProcessInfo.processInfo.environment["AVEN_U54_PROOF"] ?? "" }

    @MainActor func testTabsAtAX3() throws {
        let appearance = try requiredAppearance()
        let app = launchAX3()
        XCTAssertTrue(element(app, "sessionCard.s-auth-refresh").waitForExistence(timeout: timeout))
        capture(app, "01-threads", appearance)

        app.tabBars.buttons["Activity"].tap()
        XCTAssertTrue(element(app, "activity.s-auth-refresh").waitForExistence(timeout: timeout))
        capture(app, "02-activity", appearance)

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element(app, "settingsList").waitForExistence(timeout: timeout))
        let navigationBar = app.navigationBars["Settings"]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: timeout))
        let expandedHeight = navigationBar.frame.height
        capture(app, "03-settings-scroll-edge", appearance)

        app.collectionViews.firstMatch.swipeUp()
        XCTAssertLessThan(navigationBar.frame.height, expandedHeight - 20)
        capture(app, "04-settings-collapsed", appearance)
    }

    @MainActor func testSignInAtAX3() throws {
        let appearance = try requiredAppearance()
        let app = launchAX3("signedOut")
        let signIn = element(app, "signInButton")
        waitUntilHittable(signIn)
        signIn.tap()
        XCTAssertTrue(app.textFields["signIn.server"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["signIn.continue"].isHittable)
        capture(app, "05-sign-in", appearance)
    }

    @MainActor func testComposerAndDiffAtAX3() throws {
        let appearance = try requiredAppearance()
        let app = launchAX3()
        let idle = filter(app, "idle", forward: true)
        waitUntilHittable(idle)
        idle.tap()
        openThread(app, "s-landing-copy")
        let composer = element(app, "composerField")
        waitUntilHittable(composer)
        composer.tap()
        app.typeText("Review the headline")
        waitUntilHittable(app.buttons["composerSend"])
        capture(app, "06-composer", appearance)

        app.navigationBars.buttons.firstMatch.tap()
        let running = filter(app, "running", forward: false)
        waitUntilHittable(running)
        running.tap()
        openThread(app, "s-rate-limiter")
        let changes = app.buttons["changesButton"]
        waitUntilHittable(changes)
        changes.tap()
        let file = reveal(app, "diffFile.src/tools/token-bucket.ts")
        waitUntilHittable(file)
        file.tap()
        XCTAssertTrue(element(app, "fileDiff").waitForExistence(timeout: timeout))
        let added = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@", "Line 1 added: export class TokenBucket")
        ).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: timeout))
        capture(app, "07-diff", appearance)
    }

    @MainActor func testLiveListAndPresentedSheetFollowSystemAppearance() throws {
        try XCTSkipUnless(proof == "live", "Run alongside host appearance changes.")
        let app = launch("signedOut")
        app.tabBars.buttons["Settings"].tap()
        let settings = element(app, "settingsList")
        let signIn = app.buttons["settingsSignIn"]
        waitUntilHittable(signIn)
        XCTAssertTrue(settings.exists)
        capture(app, "08-live-list-before", "light")

        XCTContext.runActivity(named: "U54 switch list to dark") { _ in
            waitForAppearance("dark", in: app)
        }
        XCTAssertTrue(settings.exists)
        XCTAssertTrue(signIn.isHittable)
        capture(app, "09-live-list-after", "dark")

        signIn.tap()
        let address = app.textFields["signIn.server"]
        waitUntilHittable(address)
        address.tap()
        address.typeText("aven.example.com")
        capture(app, "10-live-sheet-before", "dark")

        XCTContext.runActivity(named: "U54 switch sheet to light") { _ in
            waitForAppearance("light", in: app)
        }
        XCTAssertEqual(address.value as? String, "aven.example.com")
        XCTAssertTrue(app.buttons["signIn.continue"].isHittable)
        capture(app, "11-live-sheet-after", "light")
    }

    private func requiredAppearance() throws -> String {
        try XCTSkipUnless(["light", "dark"].contains(proof), "Set AVEN_U54_PROOF on a light or dark simulator.")
        return proof
    }

    @MainActor private func launchAX3(_ scenario: String = "happy") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", scenario, "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        return app
    }

    @MainActor private func filter(_ app: XCUIApplication, _ group: String, forward: Bool) -> XCUIElement {
        let target = app.buttons["filter.\(group)"]
        let filterBar = app.scrollViews.containing(.button, identifier: "filter.all").firstMatch
        for _ in 0..<3 where !target.isHittable && filterBar.exists {
            if forward { filterBar.swipeLeft() } else { filterBar.swipeRight() }
        }
        return target
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String, _ appearance: String) {
        let screenshot = app.screenshot()
        XCTAssertTrue(matches(appearance, screenshot: screenshot), "\(name) should render in \(appearance)")
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "u54-\(appearance)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor private func waitForAppearance(_ appearance: String, in app: XCUIApplication) {
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.matches(appearance, screenshot: app.screenshot()) },
            object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 20), .completed)
    }

    /// Most screen pixels are Aven backgrounds. Downsample before checking whether the
    /// rendered screen is light or dark so the assertion includes native UI and the sheet.
    @MainActor private func matches(_ appearance: String, screenshot: XCUIScreenshot) -> Bool {
        guard let image = screenshot.image.cgImage,
            let sample = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ),
            let data = sample.data
        else { return false }
        sample.interpolationQuality = .high
        sample.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let rgb = data.assumingMemoryBound(to: UInt8.self)
        let brightness = (Double(rgb[0]) + Double(rgb[1]) + Double(rgb[2])) / (3 * 255)
        return appearance == "light" ? brightness > 0.65 : brightness < 0.35
    }
}
