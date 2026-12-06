#if os(macOS)
import XCTest

/// Real Settings, NSDocument, and process relaunches using an owned cache directory
/// and one unique defaults suite per test. No personal file is opened or modified.
@MainActor
final class TallyLaunchSettingsTests: XCTestCase {
    private var app: XCUIApplication!
    private var session: UUID!
    private var root: URL?
    private var mayHaveCreatedCashFlowFixture = false

    override func setUp() async throws {
        await MainActor.run {
            continueAfterFailure = false
            session = UUID()
            mayHaveCreatedCashFlowFixture = false
            app = XCUIApplication()
            app.launchArguments = ["--ui-testing", "--ui-testing-launch-settings",
                                   "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                   "-ApplePersistenceIgnoreState", "YES",
                                   "-NSQuitAlwaysKeepsWindows", "NO", "-NSRecentDocumentsLimit", "0"]
            app.launchEnvironment["TALLY_LAUNCH_TEST_SESSION"] = session.uuidString
        }
    }

    override func tearDown() async throws {
        let remainingRoot: URL? = try await MainActor.run {
            guard let app = self.app else { return nil }
            app.terminate()
            try attachCreatedCashFlowFixtureEvidence()
            app.launchEnvironment["TALLY_LAUNCH_TEST_ACTION"] = "cleanup"
            app.launch()
            let status = self.field("launchTestStatus")
            let cleaned = XCTNSPredicateExpectation(predicate: NSPredicate { object, _ in
                guard let element = object as? XCUIElement else { return false }
                return element.exists && (element.value as? String ?? element.label) == "cleaned"
            }, object: status)
            let result = XCTWaiter.wait(for: [cleaned], timeout: 15)
            if result != .completed {
                let attachment = XCTAttachment(string: app.debugDescription)
                attachment.name = "Launch fixture cleanup hierarchy"
                attachment.lifetime = .keepAlways
                self.add(attachment)
            }
            app.terminate()
            return result == .completed ? self.root : nil
        }
        if let root {
            XCTAssertNotNil(remainingRoot, "The app-owned fixture cleanup must finish.")
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        }
    }

    func testSettingsKeyboardShortcutAndMenuPersistBrowserChoiceAcrossRelaunch() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        app.typeKey(",", modifierFlags: .command)
        assertPicker("Open last used file")
        attach("Default launch preference in Settings")
        choose("Show file browser")
        expect("launchTestPreference", "fileBrowser")
        closeWindow(containing: picker)
        assertRunning()

        #if DEBUG
        let applicationMenu = app.menuBars.menuBarItems["Tally Beta"]
        #else
        let applicationMenu = app.menuBars.menuBarItems["Tally"]
        #endif
        XCTAssertTrue(applicationMenu.waitForExistence(timeout: 5))
        applicationMenu.click()
        let settings = app.menuItems["Settings…"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()
        assertPicker("Show file browser")
        closeWindow(containing: picker)
        assertOpen("Launch-A.tally")
        expect("launchTestHasBookmark", "true")

        try relaunch()
        assertBrowser()
        expect("launchTestOpenCount", "0")
        expect("launchTestFileCount", "2")
        expect("launchTestPreference", "fileBrowser")
        attach("Browser preference persists after a process relaunch")
        dismissBrowser()
        assertQuit()
    }

    func testClosedLastUsedFileReopensOnNextLaunch() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        expect("launchTestHasBookmark", "true")
        closeDocument("Launch-A.tally")
        assertQuit()
        try launch()
        assertOpen("Launch-A.tally")
        expect("launchTestOpenCount", "1")
        expect("launchTestFileCount", "2")
        attach("Last used file reopens after its window was closed")
    }

    func testEditingThenImmediatelyClosingTheLastWindowPreservesTheSavedAmount() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        let untouchedFile = try Data(contentsOf: fixture("Launch-B.tally"))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Launch fixture A")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        let amount = app.textFields["expenseAmountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        let save = app.buttons["saveExpenseButton"]

        replaceText(in: amount, with: "234.567")
        XCTAssertFalse(save.isEnabled, "An amount with excess fractional digits must not be silently rounded.")
        replaceText(in: amount, with: "234.56")
        XCTAssertTrue(save.isEnabled)
        save.click()
        // Close the native window immediately after committing the editor, without
        // waiting for an autosave or reading the file to make the timing safer.
        close(app.windows["launchDocument-Launch-A.tally"])
        assertQuit()

        let ledger = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture("Launch-A.tally"))) as? [String: Any])
        let items = try XCTUnwrap(ledger["expenses"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0]["merchant"] as? String, "Launch fixture A")
        XCTAssertEqual((items[0]["amountMinor"] as? NSNumber)?.int64Value, 23_456,
                       "Closing the last window must preserve the committed amount on disk.")
        XCTAssertEqual(try Data(contentsOf: fixture("Launch-B.tally")), untouchedFile,
                       "Quitting must not change another file.")

        try launch()
        assertOpen("Launch-A.tally")
        let restoredRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Launch fixture A")).firstMatch
        XCTAssertTrue(restoredRow.waitForExistence(timeout: 5))
        XCTAssertTrue(restoredRow.label.contains("$234.56"))
        expect("launchTestFileCount", "2")
        attach("Edited amount survives immediate final-window close and relaunch")
    }

    func testClosingOneOfTwoDocumentsKeepsTallyOpenAndClosingTheLastQuits() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        app.buttons["launchTestOpenB"].click()
        XCTAssertTrue(app.windows["launchDocument-Launch-B.tally"].waitForExistence(timeout: 12))
        expect("launchTestOpenCount", "2")

        closeDocument("Launch-A.tally")
        expect("launchTestOpenCount", "1")
        assertOpen("Launch-B.tally")
        assertRunning()
        attach("Closing one document leaves the other open")

        closeDocument("Launch-B.tally")
        assertQuit()
        try launch()
        assertOpen("Launch-B.tally")
        expect("launchTestOpenCount", "1")
        expect("launchTestFileCount", "2")
    }

    func testSettingsKeepsTallyOpenUntilItsLastWindowCloses() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        app.typeKey(",", modifierFlags: .command)
        assertPicker("Open last used file")

        closeDocument("Launch-A.tally")
        expect("launchTestOpenCount", "0")
        assertPicker("Open last used file")
        assertRunning()
        attach("Settings keeps Tally open after the document closes")

        closeWindow(containing: picker)
        assertQuit()
    }

    func testPrivacySupportKeepsTallyOpenUntilItsLastWindowCloses() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        let help = app.menuBars.menuBarItems["Help"]
        help.click()
        let privacy = help.menus.menuItems["Privacy & Support"].firstMatch
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        privacy.click()
        let done = app.buttons["privacyPolicyDone"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 8))

        closeDocument("Launch-A.tally")
        expect("launchTestOpenCount", "0")
        XCTAssertTrue(done.exists)
        assertRunning()
        attach("Privacy and Support keeps Tally open after the document closes")

        done.click()
        assertQuit()
    }

    func testCancellingTheInitialFileBrowserWithoutAnOpenWindowQuits() throws {
        try launch()
        assertBrowser()
        expect("launchTestOpenCount", "0")
        expect("launchTestFileCount", "2")
        attach("File browser on an initial launch")
        dismissBrowser()
        assertQuit()
    }

    func testFileOpenBrowserCreatesASecondEditableDocumentAndKeepsTheOriginal() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        let unchangedA = try Data(contentsOf: fixture("Launch-A.tally"))
        openFileBrowserFromMenu()
        attachBrowser("File Open presents the owned native browser with New Document")
        goToOwnedFixtureFolder()
        expect("launchTestOpenCount", "1")
        let newURL = try fixture("Cash Flow.tally")
        XCTAssertFalse(FileManager.default.fileExists(atPath: newURL.path))
        mayHaveCreatedCashFlowFixture = true
        let newDocument = app.windows.buttons["newDocumentFromBrowserButton"].firstMatch
        XCTAssertTrue(newDocument.waitForExistence(timeout: 5))
        XCTAssertTrue(newDocument.isHittable)
        newDocument.click()
        let createdWindow = app.windows["launchDocument-Cash Flow.tally"]
        XCTAssertTrue(createdWindow.waitForExistence(timeout: 12))
        assertRunning()
        expect("launchTestOpenCount", "2")
        expect("launchTestFileCount", "3")
        XCTAssertTrue(app.windows["launchDocument-Launch-A.tally"].exists)
        XCTAssertTrue(FileManager.default.fileExists(atPath: newURL.path))
        let add = createdWindow.buttons["addExpenseButton"]
        XCTAssertTrue(add.exists)
        add.click()
        let merchant = app.textFields["expenseMerchantField"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 5))
        replaceText(in: merchant, with: "File menu creation fixture")
        replaceText(in: app.textFields["expenseAmountField"], with: "24.50")
        let save = app.buttons["saveExpenseButton"]
        XCTAssertTrue(save.isEnabled)
        save.click()
        attach("File Open New Document preserves the original and creates an editable second file")
        closeDocument("Launch-A.tally")
        assertOpen("Cash Flow.tally")
        assertRunning()
        closeDocument("Cash Flow.tally")
        assertQuit()
        XCTAssertEqual(try Data(contentsOf: fixture("Launch-A.tally")), unchangedA)
        try launch()
        assertOpen("Cash Flow.tally")
        let savedRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "File menu creation fixture")).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5))
        XCTAssertTrue(savedRow.label.contains("$24.50"))
    }

    func testCommandOpenBrowserCancelKeepsOriginalThenFinalCloseQuits() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        let unchangedA = try Data(contentsOf: fixture("Launch-A.tally"))
        app.typeKey("o", modifierFlags: .command)
        assertBrowser()
        attachBrowser("Command-O uses the owned native file browser")
        goToOwnedFixtureFolder()
        expect("launchTestOpenCount", "1")
        expect("launchTestFileCount", "2")
        dismissBrowser()
        assertOpen("Launch-A.tally")
        assertRunning()
        XCTAssertEqual(try Data(contentsOf: fixture("Launch-A.tally")), unchangedA)
        closeDocument("Launch-A.tally")
        assertQuit()
        try launch()
        assertOpen("Launch-A.tally")
        expect("launchTestFileCount", "2")
    }

    func testCommandNCreatesEditableCashFlowWhileAnotherFileIsOpen() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        let url = try fixture("Cash Flow.tally")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        mayHaveCreatedCashFlowFixture = true
        app.typeKey("n", modifierFlags: .command)
        let window = app.windows["launchDocument-Cash Flow.tally"]
        XCTAssertTrue(window.waitForExistence(timeout: 12))
        expect("launchTestOpenCount", "2")
        expect("launchTestFileCount", "3")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(window.buttons["addExpenseButton"].exists)
        attach("Command-N still creates the native Cash Flow document")
        closeDocument("Cash Flow.tally")
        assertRunning()
        assertOpen("Launch-A.tally")
        closeDocument("Launch-A.tally")
        assertQuit()
    }

    func testOpeningExistingFileFromInitialBrowserKeepsTallyRunningAndRemembersIt() throws {
        try launch()
        assertBrowser()
        expect("launchTestHasBookmark", "false")
        expect("launchTestOpenCount", "0")
        let aURL = try fixture("Launch-A.tally")
        let unchangedA = try Data(contentsOf: aURL)
        let unchangedB = try Data(contentsOf: fixture("Launch-B.tally"))
        attach("Initial file browser before opening an existing fixture")

        app.typeKey("g", modifierFlags: [.command, .shift])
        let combo = app.comboBoxes.firstMatch
        let pathField = combo.waitForExistence(timeout: 2) ? combo : app.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        replaceText(in: pathField, with: aURL.path)
        app.typeKey(.return, modifierFlags: [])
        let open = app.windows.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertTrue(open.isEnabled && open.isHittable)
        open.click()

        // The open panel closes before asynchronous NSDocument loading finishes.
        // That handoff must not invoke the final-window termination policy.
        assertOpen("Launch-A.tally")
        assertRunning()
        expect("launchTestOpenCount", "1")
        expect("launchTestHasBookmark", "true")
        expect("launchTestPreference", "lastUsedFile")
        expect("launchTestFileCount", "2")
        XCTAssertEqual(try Data(contentsOf: aURL), unchangedA)
        XCTAssertEqual(try Data(contentsOf: fixture("Launch-B.tally")), unchangedB)
        attach("Browser Open keeps the fixture document window alive")

        closeDocument("Launch-A.tally")
        assertQuit()
        try launch()
        assertOpen("Launch-A.tally")
        assertRunning()
        expect("launchTestFileCount", "2")
    }

    func testNewDocumentFromInitialBrowserCreatesEditableCashFlowAndReopensAfterClose() throws {
        try launch()
        assertBrowser()
        expect("launchTestHasBookmark", "false")
        expect("launchTestOpenCount", "0")
        expect("launchTestFileCount", "2")
        let newURL = try fixture("Cash Flow.tally")
        XCTAssertFalse(FileManager.default.fileExists(atPath: newURL.path))
        let unchangedA = try Data(contentsOf: fixture("Launch-A.tally"))
        let unchangedB = try Data(contentsOf: fixture("Launch-B.tally"))
        let newDocument = app.windows.buttons["newDocumentFromBrowserButton"].firstMatch
        XCTAssertTrue(newDocument.waitForExistence(timeout: 5))
        XCTAssertTrue(newDocument.isHittable)
        attach("Initial file browser before New Document")
        mayHaveCreatedCashFlowFixture = true
        newDocument.click()

        // This is the native launch panel action reported by App Review. The
        // browser disappearing must not be treated as the user finishing Tally.
        assertOpen("Cash Flow.tally")
        assertRunning()
        expect("launchTestOpenCount", "1")
        expect("launchTestFileCount", "3")
        expect("launchTestHasBookmark", "true")
        XCTAssertTrue(FileManager.default.fileExists(atPath: newURL.path))
        attach("New Document opens a saved editable Cash Flow window")

        let add = app.buttons["addExpenseButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.click()
        let merchant = app.textFields["expenseMerchantField"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 5))
        replaceText(in: merchant, with: "Launch creation fixture")
        replaceText(in: app.textFields["expenseAmountField"], with: "42.17")
        let save = app.buttons["saveExpenseButton"]
        XCTAssertTrue(save.isEnabled)
        save.click()
        closeDocument("Cash Flow.tally")
        assertQuit()

        let ledger = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: newURL)) as? [String: Any])
        let items = try XCTUnwrap(ledger["expenses"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0]["merchant"] as? String, "Launch creation fixture")
        XCTAssertEqual((items[0]["amountMinor"] as? NSNumber)?.int64Value, 4_217)
        XCTAssertEqual(try Data(contentsOf: fixture("Launch-A.tally")), unchangedA)
        XCTAssertEqual(try Data(contentsOf: fixture("Launch-B.tally")), unchangedB)

        try launch()
        assertOpen("Cash Flow.tally")
        let savedRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Launch creation fixture")).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5))
        XCTAssertTrue(savedRow.label.contains("$42.17"))
        expect("launchTestFileCount", "3")
        attach("Created Cash Flow file and edit survive a process relaunch")
    }

    func testMissingLastUsedFileFallsBackToBrowserWithoutCreatingAFile() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        try relaunch(action: "deleteA")
        assertBrowser()
        expect("launchTestOpenCount", "0")
        expect("launchTestFileCount", "1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: try fixture("Launch-A.tally").path))
        attach("Missing last file opens the file browser")
    }

    func testRenamedLastUsedFileReopensThroughItsBookmark() throws {
        try launch(action: "seedA")
        assertOpen("Launch-A.tally")
        try relaunch(action: "renameA")
        assertOpen("Renamed-A.tally")
        expect("launchTestOpenCount", "1")
        expect("launchTestFileCount", "2")
    }

    func testPreviousVersionRecentFileIsAdoptedAndRemembered() throws {
        try launch(action: "legacyRecentA")
        assertOpen("Launch-A.tally")
        expect("launchTestHasBookmark", "true")
        // The next process has no legacy-history fixture: only the bookmark
        // saved by the production coordinator can reopen this document.
        try relaunch()
        assertOpen("Launch-A.tally")
        expect("launchTestOpenCount", "1")
        expect("launchTestFileCount", "2")
    }


    /// Preserve the new file created by this case inside its UUID-owned cache
    /// fixture. The app-owned cleanup removes it after validating the owner.
    private func attachCreatedCashFlowFixtureEvidence() throws {
        guard mayHaveCreatedCashFlowFixture else { return }
        let root = try XCTUnwrap(root)
        XCTAssertEqual(root.standardizedFileURL, root.resolvingSymlinksInPath().standardizedFileURL)
        let url = try fixture("Cash Flow.tally")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        XCTAssertEqual(values.isRegularFile, true)
        XCTAssertNotEqual(values.isSymbolicLink, true)
        let attachment = XCTAttachment(data: try Data(contentsOf: url), uniformTypeIdentifier: "public.json")
        attachment.name = "Created fictional Cash Flow file before fixture cleanup"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(action: String? = nil) throws {
        app.launchEnvironment["TALLY_LAUNCH_TEST_ACTION"] = action
        app.launch()
        expect("launchTestStatus", "ready")
        let root = URL(fileURLWithPath: text(field("launchTestRootPath")), isDirectory: true)
        XCTAssertEqual(root.lastPathComponent, "TallyLaunchSettingsTests-\(session.uuidString)")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(".test-owner"), encoding: .utf8), session.uuidString)
        self.root = root
    }

    private func relaunch(action: String? = nil) throws {
        app.terminate()
        try launch(action: action)
    }

    private func fixture(_ name: String) throws -> URL {
        let root = try XCTUnwrap(root)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(".test-owner"), encoding: .utf8), session.uuidString)
        return root.appendingPathComponent(name)
    }

    private var picker: XCUIElement { app.popUpButtons["launchBehaviorPicker"].firstMatch }

    private func assertPicker(_ title: String) {
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        let match = XCTNSPredicateExpectation(predicate: NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            return element.value as? String == title || element.label == title
        }, object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 5), .completed)
    }

    private func choose(_ title: String) {
        picker.click()
        let choice = app.menuItems[title].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.click()
        assertPicker(title)
    }

    private func replaceText(in field: XCUIElement, with value: String) {
        field.click()
        app.typeKey("a", modifierFlags: .command)
        field.typeText(value)
    }

    private func assertBrowser() {
        XCTAssertTrue(app.windows.buttons["Open"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.windows.buttons["Cancel"].firstMatch.exists)
        XCTAssertTrue(app.windows.buttons["newDocumentFromBrowserButton"].firstMatch.waitForExistence(timeout: 5),
                      "The browser must use Tally's owned New Document action.")
    }

    private func goToOwnedFixtureFolder() {
        app.typeKey("g", modifierFlags: [.command, .shift])
        let combo = app.comboBoxes.firstMatch
        let pathField = combo.waitForExistence(timeout: 2) ? combo : app.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        replaceText(in: pathField, with: root!.path)
        app.typeKey(.return, modifierFlags: [])
        assertBrowser()
        XCTAssertTrue(app.windows.buttons["newDocumentFromBrowserButton"].firstMatch.exists)
        assertRunning()
    }

    private func openFileBrowserFromMenu() {
        app.menuBars.menuBarItems["File"].click()
        let open = app.menuItems["openDocument:"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        // macOS exposes native menu titles separately from XCUIElement.label,
        // which is empty. Verify the existing public action identifiers instead.
        // The isolated zero-recent fixture omits Open Recent in both the original
        // and patched native menus; its before/after comparison is preserved.
        for action in ["newDocument:", "openDocument:", "performClose:", "saveDocument:",
                       "saveDocumentAs:", "duplicateDocument:", "renameDocument:", "moveDocument:"] {
            XCTAssertTrue(app.menuItems[action].firstMatch.exists,
                          "The native File menu must retain \(action).")
        }
        let menu = app.menuBars.menuBarItems["File"].menus.firstMatch
        let menuAttachment = XCTAttachment(screenshot: menu.exists ? menu.screenshot() : app.screenshot())
        menuAttachment.name = "Native File menu remains intact"
        menuAttachment.lifetime = .keepAlways
        add(menuAttachment)
        XCTAssertTrue(open.isEnabled)
        open.click()
        assertBrowser()
        XCTAssertTrue(app.windows.buttons["newDocumentFromBrowserButton"].firstMatch.waitForExistence(timeout: 5))
    }

    private func attachBrowser(_ name: String) {
        let window = app.windows.containing(.button, identifier: "Open").firstMatch
        XCTAssertTrue(window.exists)
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func dismissBrowser() {
        assertBrowser()
        app.windows.buttons["Cancel"].firstMatch.click()
    }

    private func closeDocument(_ filename: String) {
        let window = app.windows["launchDocument-\(filename)"]
        XCTAssertTrue(window.waitForExistence(timeout: 8))
        close(window)
    }

    private func closeWindow(containing element: XCUIElement) {
        let window = app.windows.containing(.any, identifier: element.identifier).firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 8))
        close(window)
    }

    private func close(_ window: XCUIElement) {
        let button = window.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(button.exists && button.isHittable, "The intended native window must have a close button.")
        button.click()
    }

    private func assertRunning() {
        let quit = XCTNSPredicateExpectation(predicate: NSPredicate { [app] _, _ in
            app?.state == .notRunning
        }, object: nil)
        quit.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [quit], timeout: 2), .completed,
                       "Tally must stay running while another window remains open.")
    }

    private func assertQuit() {
        let quit = XCTNSPredicateExpectation(predicate: NSPredicate { [app] _, _ in
            app?.state == .notRunning
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [quit], timeout: 10), .completed,
                       "Tally must quit after its last Mac window closes.")
    }

    private func assertOpen(_ filename: String) {
        let window = app.windows["launchDocument-\(filename)"]
        XCTAssertTrue(window.waitForExistence(timeout: 12))
        expect("launchTestOpenPaths", root!.appendingPathComponent(filename).path)
    }

    private func field(_ identifier: String) -> XCUIElement { app.staticTexts[identifier].firstMatch }
    private func text(_ element: XCUIElement) -> String { element.value as? String ?? element.label }

    private func expect(_ identifier: String, _ value: String) {
        let element = field(identifier)
        let match = XCTNSPredicateExpectation(predicate: NSPredicate { object, _ in
            guard let element = object as? XCUIElement, element.exists else { return false }
            return (element.value as? String ?? element.label) == value
        }, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 15), .completed,
                       "\(identifier) should equal \(value); found \(element.exists ? text(element) : "absent")")
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
