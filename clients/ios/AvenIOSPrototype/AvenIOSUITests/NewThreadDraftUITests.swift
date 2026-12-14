import XCTest

final class NewThreadDraftUITests: AvenUITestCase {
    private let photoName = "limiter-before.png"

    @MainActor func testRetriesTheFirstMessageWithTheSameDraftAndTarget() {
        let app = launchNewThread(failFirstSend: true)
        selectProject(in: app)
        let prompt = reveal(app, "newThreadPrompt", up: true)
        if !prompt.isHittable { app.swipeDown() }
        waitUntilHittable(prompt)
        prompt.tap()
        prompt.typeText("Review @")
        XCTAssertFalse(app.buttons["closeFileSuggestions"].exists)
        app.typeText(XCUIKeyboardKey.delete.rawValue + "/sum")
        let skill = app.buttons["skillSuggestion.summarize"]
        waitUntilHittable(skill)
        captureProof(app, "01-skill-before-creation")
        skill.tap()
        app.typeText("the cache changes")
        XCTAssertEqual(prompt.value as? String, "Review /summarize the cache changes")

        addPhoto(in: app)
        chooseModel(in: app)
        let start = app.buttons["newThreadStart"]
        waitUntilHittable(start)
        captureProof(app, "02-draft-before-start")
        start.tap()

        XCTAssertTrue(element(app, "newThreadError").waitForExistence(timeout: 10))
        XCTAssertEqual(prompt.value as? String, "Review /summarize the cache changes")
        XCTAssertTrue(element(app, "draftPhoto.\(photoName)").exists)
        XCTAssertEqual(app.buttons["newThreadModel"].value as? String, "Haiku 4.5 · Medium effort, Anthropic")
        XCTAssertFalse(app.buttons["newThreadProject.p-agents"].exists)
        captureProof(app, "03-draft-after-rejection")
        app.swipeUp()
        let locked = reveal(app, "newThreadDestinationLocked")
        XCTAssertTrue(locked.isHittable)
        XCTAssertTrue(element(app, "newThreadLockedProject").exists)
        XCTAssertTrue(element(app, "newThreadLockedRunner").exists)
        captureProof(app, "04-locked-destination")

        let returnedPrompt = reveal(app, "newThreadPrompt", up: true)
        if !returnedPrompt.isHittable { app.swipeDown() }
        waitUntilHittable(returnedPrompt)
        returnedPrompt.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.85)).tap()
        app.typeText(" @read")
        let readme = app.buttons["fileSuggestion.README.md"]
        waitUntilHittable(readme)
        captureProof(app, "05-file-after-workspace-ready")
        readme.tap()
        waitUntilHittable(start)
        start.tap()
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "userPhotoMessage").waitForExistence(timeout: 10))
        let sent = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "/summarize", "@README.md"))
        XCTAssertTrue(sent.firstMatch.waitForExistence(timeout: timeout))
        captureProof(app, "06-confirmed-message")
    }

    @MainActor func testDiscardsTheDraftAndReopensAnEmptyComposer() {
        let app = launchNewThread()
        let prompt = element(app, "newThreadPrompt")
        waitUntilHittable(prompt)
        prompt.tap()
        prompt.typeText("Draft that will be discarded")
        addPhoto(in: app)

        let cancel = app.buttons["newThreadCancel"]
        waitUntilHittable(cancel)
        cancel.tap()
        let discard = app.buttons["Discard draft"]
        waitUntilHittable(discard)
        captureProof(app, "07-discard-confirmation")
        discard.tap()
        openNewThread(app)
        XCTAssertFalse(element(app, "draftPhoto.\(photoName)").exists)
        XCTAssertFalse((element(app, "newThreadPrompt").value as? String ?? "").contains("discarded"))
    }

    @MainActor private func launchNewThread(failFirstSend: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockPhotoPicker", "YES"]
        if failFirstSend { app.launchArguments += ["-mockFirstMessageFailure", "YES"] }
        app.launch()
        openNewThread(app)
        return app
    }

    @MainActor private func openNewThread(_ app: XCUIApplication) {
        let new = app.buttons["newSessionButton"]
        XCTAssertTrue(new.waitForExistence(timeout: 15))
        waitUntilHittable(new)
        new.tap()
        XCTAssertTrue(element(app, "newThreadPrompt").waitForExistence(timeout: timeout))
    }

    @MainActor private func selectProject(in app: XCUIApplication) {
        let project = reveal(app, "newThreadProject.p-agents")
        if !project.isHittable { app.swipeUp() }
        waitUntilHittable(project)
        project.tap()
    }

    @MainActor private func addPhoto(in app: XCUIApplication) {
        let add = reveal(app, "composerAddPhoto")
        if !add.isHittable { app.swipeUp() }
        waitUntilHittable(add)
        add.tap()
        let sample = app.buttons["mockPhoto.\(photoName)"]
        waitUntilHittable(sample)
        sample.tap()
        XCTAssertTrue(element(app, "draftPhoto.\(photoName)").waitForExistence(timeout: 10))
    }

    @MainActor private func chooseModel(in app: XCUIApplication) {
        let model = reveal(app, "newThreadModel")
        if !model.isHittable { app.swipeUp() }
        waitUntilHittable(model)
        model.tap()
        let haiku = reveal(app, "modelOption.anthropic.haiku")
        waitUntilHittable(haiku)
        haiku.tap()
        let medium = reveal(app, "modelEffort.medium")
        if !medium.isHittable { app.swipeUp() }
        waitUntilHittable(medium)
        medium.tap()
        app.buttons["modelPickerDone"].tap()
    }

    @MainActor private func captureProof(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U47_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u47-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
