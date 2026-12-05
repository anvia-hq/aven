import XCTest

final class ComposerUITests: AvenUITestCase {
    private let before = "limiter-before.png"
    private let after = "limiter-after.png"

    @MainActor func testImportCancelRemoveAndRejectOversizedPhoto() {
        let app = launchWithFixturePicker()
        openIdleThread(app)
        selectPhoto(before, in: app)
        XCTAssertTrue(element(app, "composerPhotoImport").waitForExistence(timeout: timeout))
        capturePhotoProof(app, "03-importing")
        let first = element(app, "draftPhoto.\(before)")
        XCTAssertTrue(first.waitForExistence(timeout: timeout))
        XCTAssertEqual(first.label, "Photo, \(before)")

        openFixturePicker(app)
        app.buttons["mockPhotoCancel"].tap()
        XCTAssertTrue(first.exists)
        XCTAssertFalse(element(app, "composerPhotoImport").exists)

        selectPhoto(after, in: app)
        let second = element(app, "draftPhoto.\(after)")
        XCTAssertTrue(second.waitForExistence(timeout: timeout))
        let field = element(app, "composerField")
        waitUntilHittable(field)
        field.tap()
        field.typeText("Keep this draft")
        waitForVisibleKeyboard(in: app)
        let remove = app.buttons["removePhoto.\(before)"]
        waitUntilHittable(remove)
        XCTAssertEqual(remove.label, "Remove \(before)")
        assertMinimumTapHeight(remove)
        capturePhotoProof(app, "04-draft-photos")
        remove.tap()
        XCTAssertFalse(first.exists)
        XCTAssertTrue(second.exists)
        XCTAssertEqual(field.value as? String, "Keep this draft")

        selectPhoto("oversized-photo.jpg", in: app)
        let error = element(app, "composerError")
        XCTAssertTrue(error.waitForExistence(timeout: timeout))
        XCTAssertTrue(error.label.contains("5 MB or smaller"))
        XCTAssertTrue(second.exists)
        XCTAssertFalse(element(app, "draftPhoto.oversized-photo.jpg").exists)
        capturePhotoProof(app, "05-photo-size-limit")
    }

    @MainActor func testPhotoOnlySendKeepsDraftOnFailureAndRetryConfirmsIt() {
        let app = launchWithFixturePicker(extraArguments: ["-mockFollowUpFailure", "YES"])
        openIdleThread(app)
        selectPhoto(before, in: app)
        let photo = element(app, "draftPhoto.\(before)")
        XCTAssertTrue(photo.waitForExistence(timeout: timeout))
        let send = app.buttons["composerSend"]
        waitUntilHittable(send)
        send.tap()
        expectation(for: NSPredicate(format: "label == %@ AND isEnabled == false", "Sending message"), evaluatedWith: send)
        waitForExpectations(timeout: timeout)
        XCTAssertTrue(photo.exists)
        capturePhotoProof(app, "06-photo-only-sending")

        let retry = app.buttons["composerRetry"]
        waitUntilHittable(retry)
        XCTAssertTrue(photo.exists)
        XCTAssertFalse(element(app, "userPhotoMessage").exists)
        capturePhotoProof(app, "07-photo-only-retry")
        retry.tap()
        checkConfirmedPhoto(before, in: app)
        XCTAssertFalse(photo.exists)
        capturePhotoProof(app, "08-photo-only-confirmed")
    }

    @MainActor func testModelRejectionKeepsThePhotoUntilAnotherModelAcceptsIt() {
        let app = launchWithFixturePicker()
        openIdleThread(app)
        chooseModel("openai.codex", in: app)
        selectPhoto(after, in: app)
        let photo = element(app, "draftPhoto.\(after)")
        XCTAssertTrue(photo.waitForExistence(timeout: timeout))

        let send = app.buttons["composerSend"]
        waitUntilHittable(send)
        send.tap()
        let error = element(app, "composerError")
        XCTAssertTrue(error.waitForExistence(timeout: timeout))
        XCTAssertTrue(error.label.contains("This model doesn’t accept photos"))
        XCTAssertTrue(photo.exists)
        capturePhotoProof(app, "09-model-rejection")

        chooseModel("default", in: app)
        waitUntilHittable(send)
        send.tap()
        checkConfirmedPhoto(after, in: app)
    }

    @MainActor func testPhotoCanSteerAnActiveRun() {
        let app = launchWithFixturePicker()
        openThread(app, "s-rate-limiter")
        selectPhoto(after, in: app)
        let send = app.buttons["composerSend"]
        waitUntilHittable(send)
        XCTAssertEqual(send.label, "Send to the agent")
        send.tap()
        checkConfirmedPhoto(after, in: app)
        XCTAssertTrue(element(app, "activeRunModel").label.contains("Medium effort"))
    }

    @MainActor func testQuestionAndOfflineComposersDoNotOfferPhotoUpload() {
        let app = launchWithFixturePicker()
        openThread(app, "s-auth-refresh")
        XCTAssertTrue(element(app, "questionCard").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["composerAddPhoto"].exists)

        let offline = launch("offline")
        openThread(offline, "s-landing-copy")
        XCTAssertTrue(element(offline, "offlineBanner").waitForExistence(timeout: timeout))
        XCTAssertFalse(offline.buttons["composerAddPhoto"].isEnabled)
    }

    @MainActor private func launchWithFixturePicker(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockScenario", "happy", "-uiTesting", "YES", "-mockPhotoPicker", "YES"] + extraArguments
        app.launch()
        return app
    }

    @MainActor private func openIdleThread(_ app: XCUIApplication) {
        let idle = app.buttons["filter.idle"]
        waitUntilHittable(idle)
        idle.tap()
        openThread(app, "s-landing-copy")
    }

    @MainActor private func openFixturePicker(_ app: XCUIApplication) {
        let add = app.buttons["composerAddPhoto"]
        waitUntilHittable(add)
        add.tap()
        XCTAssertTrue(app.navigationBars["Sample photos"].waitForExistence(timeout: timeout))
    }

    @MainActor private func selectPhoto(_ name: String, in app: XCUIApplication) {
        openFixturePicker(app)
        app.buttons["mockPhoto.\(name)"].tap()
    }

    @MainActor private func chooseModel(_ id: String, in app: XCUIApplication) {
        let model = app.buttons["composerNextRunModel"]
        waitUntilHittable(model)
        model.tap()
        let row = reveal(app, "modelOption.\(id)")
        waitUntilHittable(row)
        row.tap()
        app.buttons["modelPickerDone"].tap()
    }

    @MainActor private func checkConfirmedPhoto(_ name: String, in app: XCUIApplication) {
        let message = element(app, "userPhotoMessage")
        let delivered = NSPredicate(format: "exists == true AND label CONTAINS %@", name)
        expectation(for: delivered, evaluatedWith: message)
        waitForExpectations(timeout: timeout)
    }
}

final class NativePhotoPickerUITests: AvenUITestCase {
    /// Run on a simulator seeded with a sample through simctl addmedia.
    @MainActor func testImportsASampleFromTheNativeLibrary() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AVEN_U44_NATIVE"] == "YES", "Seed a simulator with one sample photo.")
        let app = launch()
        let idle = app.buttons["filter.idle"]
        waitUntilHittable(idle)
        idle.tap()
        openThread(app, "s-landing-copy")
        let addPhoto = app.buttons["composerAddPhoto"]
        waitUntilHittable(addPhoto)
        addPhoto.tap()

        let sample = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        capturePhotoProof(app, "01-native-picker")
        sample.tap()
        let done = app.navigationBars["Photos"].buttons
            .matching(NSPredicate(format: "label == %@ OR label == %@", "Done", "Add")).firstMatch
        waitUntilHittable(done)
        done.tap()

        let imported = app.staticTexts.containing(NSPredicate(format: "identifier BEGINSWITH %@", "draftPhoto.")).firstMatch
        XCTAssertTrue(imported.waitForExistence(timeout: 10))
        XCTAssertTrue(imported.label.hasPrefix("Photo, "))
        XCTAssertTrue(app.buttons["composerSend"].isEnabled)
        capturePhotoProof(app, "02-native-imported-draft")
    }
}

extension AvenUITestCase {
    @MainActor fileprivate func capturePhotoProof(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U44_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u44-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}

final class ComposerFileSuggestionUITests: AvenUITestCase {
    @MainActor func testOpensAFolderInsertsAUnicodeFileAndContinuesTyping() {
        let app = launch()
        openSuggestionThread(app, "s-landing-copy", filter: "idle")
        let field = element(app, "composerField")
        waitUntilHittable(field)
        field.tap()
        field.typeText("Review @")

        let folder = app.buttons["fileSuggestion.docs"]
        waitUntilHittable(folder)
        XCTAssertEqual(folder.label, "Folder, docs")
        captureFileProof(app, "01-workspace-results")
        folder.tap()
        let path = "docs/Résumé – 日本語 release checklist and migration notes.md"
        let file = app.buttons["fileSuggestion.\(path)"]
        XCTAssertTrue(file.waitForExistence(timeout: timeout))
        waitUntilHittable(file)
        XCTAssertEqual(file.label, "File, \(path)")
        captureFileProof(app, "02-folder-results")
        file.tap()

        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
        app.typeText("please")
        XCTAssertEqual(field.value as? String, "Review @\(path) please")
        XCTAssertFalse(app.buttons["closeFileSuggestions"].exists)
        XCTAssertTrue(app.buttons["composerSend"].isEnabled)
        captureFileProof(app, "03-inserted-unicode-path")
    }

    @MainActor func testEmptyResultsCanBeClosedWithoutChangingTheDraft() {
        let app = launch()
        openSuggestionThread(app, "s-rate-limiter", filter: "running")
        let field = element(app, "composerField")
        waitUntilHittable(field)
        field.tap()
        field.typeText("@not-found")
        XCTAssertTrue(element(app, "fileSuggestionsEmpty").waitForExistence(timeout: timeout))
        captureFileProof(app, "04-empty-results")
        app.buttons["closeFileSuggestions"].tap()
        XCTAssertEqual(field.value as? String, "@not-found")
        XCTAssertFalse(app.buttons["closeFileSuggestions"].exists)
    }

    @MainActor func testUnavailableWorkspaceStillAllowsTyping() {
        let app = launch()
        openSuggestionThread(app, "s-settings-sqlite", filter: "running")
        let field = element(app, "composerField")
        waitUntilHittable(field)
        field.tap()
        field.typeText("@")
        XCTAssertTrue(element(app, "fileSuggestionsUnavailable").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["composerSend"].isEnabled)
        captureFileProof(app, "05-workspace-unavailable")
    }

    @MainActor func testHardwareKeyboardChoosesASuggestion() {
        let app = launch()
        openSuggestionThread(app, "s-rate-limiter", filter: "running")
        let field = element(app, "composerField")
        waitUntilHittable(field)
        field.tap()
        field.typeText("@read")
        let readme = app.buttons["fileSuggestion.README.md"]
        waitUntilHittable(readme)
        field.typeKey(.downArrow, modifierFlags: [])
        let selection = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: readme)
        XCTAssertEqual(XCTWaiter.wait(for: [selection], timeout: timeout), .completed)
        captureFileProof(app, "06-keyboard-selection")
        field.typeKey(.tab, modifierFlags: [])
        expectation(for: NSPredicate(format: "value == %@", "@README.md "), evaluatedWith: field)
        waitForExpectations(timeout: timeout)
        app.typeText("please")
        XCTAssertEqual(field.value as? String, "@README.md please")
    }

    @MainActor private func openSuggestionThread(_ app: XCUIApplication, _ id: String, filter: String) {
        let chip = app.buttons["filter.\(filter)"]
        waitUntilHittable(chip)
        chip.tap()
        openThread(app, id)
    }

    @MainActor private func captureFileProof(_ app: XCUIApplication, _ name: String) {
        guard ProcessInfo.processInfo.environment["AVEN_U45_PROOF"] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "u45-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
