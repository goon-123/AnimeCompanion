import XCTest

/// Making a backup, restoring it from the list and from the file picker.
final class BackupUITests: XCTestCase {
    @MainActor
    func testBackingUpAndRestoringFromTheListAndThePicker() {
        let app = launch()
        let now = app.buttons["backup-now"]
        XCTAssertTrue(now.waitForExistence(timeout: 10), app.debugDescription)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: now)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 30), .completed, app.debugDescription)
        now.tap()
        let file = app.buttons["backup-file-manual"].firstMatch, message = app.staticTexts["backup-message"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 20), app.debugDescription)
        capture("Backup-Page")
        app.revealInContent(file); file.tap()
        let restore = app.buttons["backup-restore-confirm"]
        XCTAssertTrue(restore.waitForExistence(timeout: 15), app.debugDescription)
        for part in ["library", "sources", "settings"] { XCTAssertTrue(app.switches["backup-part-" + part].exists, part) }
        capture("Backup-Restore")
        restore.tap()
        XCTAssertTrue(restore.waitForNonExistence(timeout: 60), app.debugDescription)
        let before = app.buttons["backup-file-beforeRestore"].firstMatch
        XCTAssertTrue(before.waitForExistence(timeout: 10), "This device is backed up first\n" + app.debugDescription)

        // The file could not be chosen before build 251.
        let choose = app.buttons["backup-choose-file"]
        for _ in 0..<3 where !choose.isHittable { app.swipeDown() }
        choose.tap()
        let picked = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'AniNext Backup'")).firstMatch
        // The picker can open one or two folders above the backups.
        for folder in ["AniNext, ", "Backups, "] where !picked.waitForExistence(timeout: 8) {
            let row = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", folder)).firstMatch
            if row.waitForExistence(timeout: 8) { row.tap() }
        }
        XCTAssertTrue(picked.waitForExistence(timeout: 30), app.debugDescription)
        capture("Backup-Picker")
        picked.tap()
        XCTAssertTrue(restore.waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["Cancel"].firstMatch.tap()
    }

    @MainActor
    func testSyncOffersWaysThatDoNotNeedSigning() {
        let app = launch()
        let github = app.buttons["device-sync-github"]
        app.revealInContent(github)
        let folder = app.buttons["device-sync-choose-folder"]
        app.revealInContent(folder); XCTAssertTrue(folder.exists)
        capture("Sync-Choices")
        github.tap()
        let connect = app.buttons["github-connect"], token = app.secureTextFields["github-token"]
        XCTAssertTrue(connect.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(connect.isEnabled)
        // Refused on this device: nothing is sent to GitHub.
        token.tap(); token.typeText("not a token\n")
        XCTAssertTrue(app.staticTexts["github-error"].waitForExistence(timeout: 10), app.debugDescription)
        capture("Sync-GitHub")
    }

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview",
                               "--ui-classic-explore", "--ui-redesign-preview", "--ui-tour-preview", "--ui-backup-picker"]
        app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 30), app.debugDescription)
        app.appTab("My Library").tap()
        app.openLibrarySettings()
        app.revealSettingsDestination("settings-device-sync")
        app.buttons["settings-device-sync"].tap()
        XCTAssertTrue(app.navigationBars["Sync & backup"].waitForExistence(timeout: 10), app.debugDescription)
        return app
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
