import XCTest

final class ComposerCheckpointUITests: AvenUITestCase {
    @MainActor func testIdlePickerRestoresTypingAndSendStaysAboveTheKeyboardAtAX3() {
        let app = launchAtAX3()
        openThread(app, "s-landing-copy")
        let field = element(app, "composerField")
        let nextRun = app.buttons["composerNextRunModel"]
        let send = app.buttons["composerSend"]
        waitUntilHittable(field)
        field.tap()
        field.typeText("Review the heading")
        checkAboveKeyboard(send, in: app)
        assertMinimumTapHeight(send)
        capture(app, "01-idle-send-ax3")

        checkAboveKeyboard(nextRun, in: app)
        nextRun.tap()
        chooseHaiku(in: app)
        capture(app, "02-picker-while-editing")
        app.buttons["modelPickerDone"].tap()

        checkAboveKeyboard(send, in: app)
        app.typeText("s")
        XCTAssertEqual(field.value as? String, "Review the headings")
        XCTAssertEqual(nextRun.value as? String, "Haiku 4.5 · Low effort")
        checkAboveKeyboard(send, in: app)
        capture(app, "03-idle-focus-restored")
        send.tap()

        let active = element(app, "activeRunModel")
        expectation(for: NSPredicate(format: "label == %@", "Active model, Haiku 4.5 · Low effort"), evaluatedWith: active)
        waitForExpectations(timeout: timeout)
        XCTAssertEqual(send.label, "Send to the agent")
    }

    @MainActor func testSteeringSendStaysAboveTheKeyboardAtAX3() {
        let app = launchAtAX3()
        openThread(app, "s-rate-limiter")
        let field = element(app, "composerField")
        waitUntilHittable(field)
        field.tap()
        field.typeText("Keep the existing bucket")

        let send = app.buttons["composerSend"]
        checkAboveKeyboard(send, in: app)
        XCTAssertEqual(send.label, "Send to the agent")
        assertMinimumTapHeight(send)
        XCTAssertTrue(element(app, "activeRunModel").label.contains("Medium effort"))
        capture(app, "04-steering-send-ax3")
        send.tap()
        expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: send)
        waitForExpectations(timeout: timeout)
    }

    @MainActor func testNewThreadPickerRestoresPromptFocusAndStartStaysAboveTheKeyboardAtAX3() {
        let app = launchAtAX3()
        let new = app.buttons["newSessionButton"]
        waitUntilHittable(new)
        new.tap()

        let project = reveal(app, "newThreadProject.p-agents")
        if !project.isHittable { app.swipeUp() }
        waitUntilHittable(project)
        project.tap()
        let prompt = reveal(app, "newThreadPrompt", up: true)
        if !prompt.isHittable { app.swipeDown() }
        waitUntilHittable(prompt)
        prompt.tap()
        prompt.typeText("Review the cache")

        let start = app.buttons["newThreadStart"]
        checkAboveKeyboard(start, in: app)
        capture(app, "05-new-thread-start-ax3")
        let model = app.buttons["newThreadModel"]
        revealModelAboveKeyboard(model, in: app)
        checkAboveKeyboard(model, in: app)
        model.tap()
        chooseHaiku(in: app)
        app.buttons["modelPickerDone"].tap()

        checkAboveKeyboard(start, in: app)
        app.typeText("s")
        XCTAssertEqual(prompt.value as? String, "Review the caches")
        XCTAssertEqual(model.value as? String, "Haiku 4.5 · Low effort, Anthropic")
        checkAboveKeyboard(start, in: app)
        capture(app, "06-new-thread-focus-restored")
        start.tap()
        XCTAssertTrue(element(app, "workingIndicator").waitForExistence(timeout: timeout))
    }

    @MainActor private func launchAtAX3() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", "happy", "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        return app
    }

    @MainActor private func chooseHaiku(in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Model"].waitForExistence(timeout: timeout))
        let keyboard = app.keyboards.firstMatch
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: keyboard)
        waitForExpectations(timeout: timeout)
        let model = reveal(app, "modelOption.anthropic.haiku")
        if !model.isHittable { app.swipeUp() }
        waitUntilHittable(model)
        model.tap()
        XCTAssertTrue(model.isSelected)
        waitUntilHittable(app.buttons["modelPickerDone"])
    }

    @MainActor private func checkAboveKeyboard(_ control: XCUIElement, in app: XCUIApplication) {
        waitForVisibleKeyboard(in: app)
        waitUntilHittable(control)
        guard let keyboard = visibleKeyboardFrame(in: app) else {
            XCTFail("The software keyboard disappeared.")
            return
        }
        XCTAssertLessThanOrEqual(control.frame.maxY, keyboard.minY + 1)
    }

    @MainActor private func revealModelAboveKeyboard(_ model: XCUIElement, in app: XCUIApplication) {
        guard let keyboard = visibleKeyboardFrame(in: app) else {
            XCTFail("The software keyboard must be onscreen before scrolling.")
            return
        }
        for _ in 0..<2 where !model.isHittable || model.frame.maxY > keyboard.minY {
            let top = app.navigationBars["New thread"].frame.maxY
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: app.frame.width - 12, dy: keyboard.minY - 24))
            let end = origin.withOffset(CGVector(dx: app.frame.width - 12, dy: top + 42))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U4A_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u4a-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
