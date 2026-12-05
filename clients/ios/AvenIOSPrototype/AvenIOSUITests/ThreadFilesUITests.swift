import XCTest

final class ThreadFilesUITests: AvenUITestCase {
    @MainActor func testFolderNavigationPreservesTheRootScrollPosition() {
        let app = launch()
        openFiles(app, sessionID: "s-rate-limiter")
        let docs = element(app, "folder.docs")
        waitUntilHittable(docs)
        XCTAssertEqual(docs.label, "Folder, docs")
        capture(app, "01-root")

        let notes = element(app, "folder.workspace-notes")
        XCTAssertFalse(notes.isHittable)
        let list = app.collectionViews.firstMatch
        for _ in 0..<4 where !notes.isHittable { list.swipeUp() }
        waitUntilHittable(notes)
        let rootPosition = notes.frame.minY
        XCTAssertFalse(docs.isHittable)

        notes.tap()
        let handoff = element(app, "file.handoff.md")
        XCTAssertTrue(handoff.waitForExistence(timeout: timeout))
        XCTAssertEqual(handoff.label, "File, handoff.md")
        capture(app, "02-subfolder")

        back(app, from: "workspace-notes")
        waitUntilHittable(notes)
        XCTAssertEqual(notes.frame.minY, rootPosition, accuracy: 24)
        XCTAssertFalse(docs.isHittable)
        capture(app, "03-root-restored")
    }

    @MainActor func testUnicodeNamesEmptyFolderAndRetryAtAX3() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", "happy", "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        openFiles(app, sessionID: "s-auth-refresh")
        let docs = element(app, "folder.docs")
        waitUntilHittable(docs)
        docs.tap()
        let name = "Résumé – 日本語 release checklist and migration notes.md"
        let file = reveal(app, "file.\(name)")
        XCTAssertTrue(file.waitForExistence(timeout: timeout))
        XCTAssertEqual(file.label, "File, \(name)")
        capture(app, "04-unicode-ax3")

        let empty = reveal(app, "folder.empty", up: true)
        empty.tap()
        XCTAssertTrue(app.staticTexts["Folder is empty"].waitForExistence(timeout: timeout))
        capture(app, "05-empty-folder")
        back(app, from: "empty")

        element(app, "folder.Design notes #1+?").tap()
        let retry = app.buttons["folderRetry"]
        waitUntilHittable(retry)
        capture(app, "06-retry-folder")
        retry.tap()
        XCTAssertTrue(element(app, "file.index.md").waitForExistence(timeout: timeout))
    }

    @MainActor func testSharedThreadCanBrowseFiles() {
        let app = launch()
        openFiles(app, sessionID: "s-webhook-key")
        XCTAssertTrue(element(app, "file.README.md").waitForExistence(timeout: timeout))
        capture(app, "07-shared-thread")
        let docs = element(app, "folder.docs")
        waitUntilHittable(docs)
        docs.tap()
        XCTAssertTrue(element(app, "folder.empty").waitForExistence(timeout: timeout))
    }

    @MainActor func testRunnerUnavailableHasItsOwnMessage() {
        let app = launch()
        openFiles(app, sessionID: "s-staging-deploy")
        XCTAssertTrue(app.staticTexts["Runner unavailable"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["Folder is empty"].exists)
        XCTAssertFalse(app.buttons["folderRetry"].exists)
        capture(app, "08-runner-unavailable")
    }

    @MainActor func testTruncatedSharedFileWrapsAtAX3AndBackKeepsTheFolder() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mockScenario", "happy", "-uiTesting", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        openFiles(app, sessionID: "s-webhook-key")
        XCTAssertTrue(element(app, "file.README.md").waitForExistence(timeout: timeout))
        captureCheckpoint(app, "01-shared-files")
        enterDocs(app)
        let name = "Résumé – 日本語 release checklist and migration notes.md"
        let file = fileRow(app, name)
        XCTAssertEqual(file.label, "File, \(name)")
        captureCheckpoint(app, "02-shared-subfolder-ax3")
        file.tap()
        XCTAssertTrue(element(app, "fileTruncated").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["# Release checklist"].exists)
        let longLine = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "End of the long line.")).firstMatch
        XCTAssertTrue(longLine.exists)
        XCTAssertTrue(longLine.label.contains("日本語"))
        captureViewer(app, "01-shared-truncated-ax3")
        captureCheckpoint(app, "03-truncated-file-ax3")

        element(app, "fileText").swipeUp()
        let checklist = app.staticTexts["Release checklist item 1: reviewed."]
        XCTAssertTrue(checklist.waitForExistence(timeout: timeout))
        XCTAssertTrue(checklist.isHittable)
        XCTAssertTrue(element(app, "fileTruncated").isHittable)
        captureViewer(app, "02-long-line-scrolled")
        captureCheckpoint(app, "04-truncated-file-scrolled")

        back(app, from: name)
        XCTAssertTrue(app.navigationBars["docs"].waitForExistence(timeout: timeout))
        XCTAssertTrue(reveal(app, "file.\(name)").exists)
        captureViewer(app, "03-return-to-folder")
        captureCheckpoint(app, "05-back-to-subfolder")

        fileRow(app, name).tap()
        XCTAssertTrue(element(app, "fileTruncated").waitForExistence(timeout: timeout))
        app.buttons["fileViewerDone"].tap()
        waitUntilHittable(element(app, "threadInfoButton"))
        XCTAssertTrue(element(app, "sessionDetail").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["fileViewerDone"].exists)
        XCTAssertFalse(element(app, "fileText").exists)
        captureCheckpoint(app, "06-done-back-to-shared-thread")
    }

    @MainActor func testFileViewerDistinguishesBinaryEmptyMissingAndRunnerUnavailable() {
        let app = launch()
        openFiles(app, sessionID: "s-auth-refresh")
        enterDocs(app)
        let cases = [
            ("diagram.png", "Binary file", "04-binary"),
            ("empty.txt", "Empty file", "05-empty-file"),
            ("missing.txt", "File not found", "06-missing"),
            ("runner-notes.txt", "Runner unavailable", "07-runner-unavailable"),
        ]
        for (file, title, screenshot) in cases {
            fileRow(app, file).tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: timeout))
            XCTAssertFalse(element(app, "fileText").exists)
            captureViewer(app, screenshot)
            back(app, from: file)
            XCTAssertTrue(app.navigationBars["docs"].waitForExistence(timeout: timeout))
        }
    }

    @MainActor private func enterDocs(_ app: XCUIApplication) {
        let docs = element(app, "folder.docs")
        waitUntilHittable(docs)
        docs.tap()
    }

    @MainActor private func fileRow(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let row = reveal(app, "file.\(name)")
        if !row.isHittable { app.swipeUp() }
        waitUntilHittable(row)
        return row
    }

    @MainActor private func openFiles(_ app: XCUIApplication, sessionID: String) {
        openThread(app, sessionID)
        element(app, "threadInfoButton").tap()
        let infoBar = app.navigationBars["Thread info"]
        XCTAssertTrue(infoBar.waitForExistence(timeout: timeout))
        if infoBar.frame.minY > app.frame.height * 0.3 {
            let handle = infoBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: -300)))
        }
        let files = reveal(app, "threadFilesLink")
        if !files.isHittable { app.swipeUp() }
        waitUntilHittable(files)
        files.tap()
        XCTAssertTrue(app.navigationBars["Files"].waitForExistence(timeout: timeout))
    }

    @MainActor private func back(_ app: XCUIApplication, from name: String) {
        app.navigationBars[name].buttons.element(boundBy: 0).tap()
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        captureProof(app, "u34-\(name)", flag: "AVEN_U34_PROOF")
    }

    @MainActor private func captureViewer(_ app: XCUIApplication, _ name: String) {
        captureProof(app, "u35-\(name)", flag: "AVEN_U35_PROOF")
    }

    @MainActor private func captureCheckpoint(_ app: XCUIApplication, _ name: String) {
        captureProof(app, "u3-checkpoint-\(name)", flag: "AVEN_U3_CHECKPOINT_PROOF")
    }

    @MainActor private func captureProof(_ app: XCUIApplication, _ name: String, flag: String) {
        guard ProcessInfo.processInfo.environment[flag] == "YES" else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
