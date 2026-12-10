import UIKit
import XCTest

/// Checkpoint-only checks that change simulator accessibility settings.
final class U5CheckpointUITests: AvenUITestCase {
    private var mode: String { ProcessInfo.processInfo.environment["AVEN_U5_CHECKPOINT"] ?? "" }

    @MainActor func testCoreNavigationAndSheetWithVoiceOver() throws {
        try XCTSkipUnless(["light", "dark"].contains(mode), "Run on an explicitly configured simulator.")
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchAtAX3("happy")
        let card = element(app, "sessionCard.s-auth-refresh")
        XCTAssertTrue(card.waitForExistence(timeout: 12))

        let voiceOver = XCUIDevice.shared.voiceOverService
        let wasEnabled = voiceOver.isEnabled
        if !wasEnabled { try voiceOver.enable() }
        addTeardownBlock { @MainActor in
            if wasEnabled && !voiceOver.isEnabled { try voiceOver.enable() }
            if !wasEnabled && voiceOver.isEnabled { try voiceOver.disable() }
        }
        try assertSpoken("Threads", by: voiceOver)
        capture("01-voiceover-threads")
        try assertSpoken("Fix auth refresh", by: voiceOver)
        capture("02-voiceover-thread-card")

        try voiceOver.disable()
        let signedOut = launchAtAX3()
        signedOut.tabBars.buttons["Settings"].tap()
        let signIn = signedOut.buttons["settingsSignIn"]
        waitUntilHittable(signIn)
        signIn.tap()
        XCTAssertTrue(signedOut.textFields["signIn.server"].waitForExistence(timeout: 12))
        try voiceOver.enable()
        try assertSpoken("aven.example.com", by: voiceOver)
        capture("03-voiceover-sign-in")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor func testServerPickerAnnouncesTheActiveProfile() throws {
        try XCTSkipUnless(mode == "dark", "Run on the checkpoint simulator.")
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver automation requires iOS 27.") }
        let app = launchAtAX3("happy")
        app.tabBars.buttons["Settings"].tap()
        let picker = app.buttons["settings.serverPicker"]
        waitUntilHittable(picker)
        picker.tap()
        XCTAssertTrue(element(app, "serverPicker").waitForExistence(timeout: 12))

        let voiceOver = XCUIDevice.shared.voiceOverService
        if !voiceOver.isEnabled {
            try voiceOver.enable()
            addTeardownBlock { @MainActor in try voiceOver.disable() }
        }
        try assertSpoken("Aven Personal", by: voiceOver)
        let speech = try voiceOver.currentSpeech().utterance
        XCTAssertTrue(speech.localizedCaseInsensitiveContains("Active"), speech)
        capture("07-voiceover-active-profile")
        #else
        throw XCTSkip("VoiceOver automation requires Xcode 27.")
        #endif
    }

    @MainActor func testCoreNavigationWithSystemReduceMotion() throws {
        try XCTSkipUnless(mode == "dark", "Run with the checkpoint simulator in dark mode.")
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()

        let reduce = settings.switches["Reduce Motion"]
        if !reduce.exists {
            if !settings.navigationBars["Accessibility"].exists {
                let accessibility = settings.cells.containing(.staticText, identifier: "Accessibility").firstMatch
                for _ in 0..<4 where !accessibility.isHittable { settings.swipeUp() }
                waitUntilHittable(accessibility)
                accessibility.tap()
            }
            let motion = settings.cells.containing(.staticText, identifier: "Motion").firstMatch
            for _ in 0..<3 where !motion.isHittable { settings.swipeUp() }
            waitUntilHittable(motion)
            motion.tap()
        }
        waitUntilHittable(reduce)
        let original = reduce.value as? String
        XCTAssertNotNil(original)
        let toggle = reduce.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        if original == "0" {
            addTeardownBlock { @MainActor in
                settings.activate()
                if reduce.value as? String == "1" { toggle.tap() }
            }
            toggle.tap()
        }
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: reduce)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 12), .completed)
        capture("04-system-reduce-motion")

        let app = launchAtAX3()
        app.tabBars.buttons["Settings"].tap()
        let signIn = app.buttons["settingsSignIn"]
        waitUntilHittable(signIn)
        signIn.tap()
        let address = app.textFields["signIn.server"]
        waitUntilHittable(address)
        capture("05-sign-in-with-reduce-motion")
        app.buttons["Close"].tap()
        waitUntilHittable(signIn)
        XCTAssertFalse(address.exists)
        capture("06-settings-with-reduce-motion")
    }

    @MainActor private func launchAtAX3(_ scenario: String = "signedOut") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", scenario, "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        return app
    }

    #if compiler(>=6.4)
    @available(iOS 27.0, *)
    @MainActor private func assertSpoken(_ phrase: String, by voiceOver: XCUIVoiceOverService) throws {
        var speech = (try? voiceOver.currentSpeech().utterance) ?? ""
        for _ in 0..<28 where !speech.localizedCaseInsensitiveContains(phrase) {
            speech = try voiceOver.moveForward().utterance
        }
        XCTAssertTrue(speech.localizedCaseInsensitiveContains(phrase), speech)
        print("U5 VoiceOver \(mode): \(speech)")
    }
    #endif

    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "u5-checkpoint-\(mode)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
