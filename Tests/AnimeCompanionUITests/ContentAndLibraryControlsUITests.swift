import XCTest

final class ContentAndLibraryControlsUITests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-library-controls-preview"]
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-section"].waitForExistence(timeout: 15))
        return app
    }
    @MainActor private func showReading(_ app: XCUIApplication) {
        app.openLibrarySection("Manga & Novels")
        XCTAssertTrue(app.buttons["mangabaka-library-status-reading"].waitForExistence(timeout: 10))
    }
    /// A title in the library, whose cover or row is one button.
    @MainActor private func title(_ name: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }
    /// The ratings page behind the library's controls.
    @MainActor private func openRatings(_ app: XCUIApplication) {
        app.revealLibraryControl("library-content-ratings").tap()
        XCTAssertTrue(app.switches["mangabaka-rating-safe"].waitForExistence(timeout: 10), app.debugDescription)
    }
    @MainActor private func closeRatings(_ app: XCUIApplication) {
        app.navigationBars["Content preferences"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["library-controls-done"].waitForExistence(timeout: 10)); app.closeLibraryControls()
    }
    @MainActor private func tapSwitch(_ value: XCUIElement) {
        XCTAssertTrue(value.waitForExistence(timeout: 10))
        (value.descendants(matching: .switch).allElementsBoundByIndex.last ?? value).tap()
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot()); image.name = name; image.lifetime = .keepAlways; add(image)
    }
    @MainActor private func reopen(_ app: XCUIApplication) {
        app.terminate(); app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }; app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20)); app.appTab("My Library").tap()
    }
    @MainActor func testActiveDefaultsAndCompletePagingBeforeFinalSort() {
        let app = launch()
        XCTAssertTrue(app.buttons["combined-library-status-active"].isSelected)
        XCTAssertFalse(app.buttons["combined-entry-mangabaka:806"].exists)
        showReading(app)
        XCTAssertTrue(app.buttons["mangabaka-library-status-reading"].isSelected)
        let finalPage = app.descendants(matching: .any).matching(identifier: "reading-library-title-807").firstMatch
        XCTAssertTrue(finalPage.waitForExistence(timeout: 15), "The second page must load automatically")
        app.assertLibraryOrder("Last updated")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "reading-library-title-806").firstMatch.exists)
        capture("Reading-Active-Complete-Sort", app)
        app.openLibrarySection("Anime")
        XCTAssertTrue(app.buttons["library-status-CURRENT"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["library-status-CURRENT"].isSelected)
        app.buttons["library-status-all"].tap(); XCTAssertTrue(app.buttons["library-status-all"].isSelected)
    }
    @MainActor func testIndependentRatingsFilterImmediatelyAndSurviveRelaunch() {
        let app = launch(); showReading(app)
        openRatings(app)
        XCTAssertEqual(app.switches["mangabaka-rating-safe"].value as? String, "1")
        XCTAssertEqual(app.switches["mangabaka-rating-suggestive"].value as? String, "1")
        XCTAssertEqual(app.switches["mangabaka-rating-erotica"].value as? String, "0")
        tapSwitch(app.switches["mangabaka-rating-erotica"])
        XCTAssertEqual(app.switches["settings-adult-content"].value as? String, "0", "Manga ratings do not require the anime adult switch")
        tapSwitch(app.switches["mangabaka-rating-suggestive"])
        XCTAssertEqual(app.switches["mangabaka-rating-pornographic"].value as? String, "0")
        capture("Independent-MangaBaka-Ratings", app)
        closeRatings(app)
        XCTAssertTrue(title("Cedar Letters", app).waitForExistence(timeout: 10))
        XCTAssertFalse(title("Beacon Letters", app).exists); XCTAssertFalse(title("Dawn Letters", app).exists)
        reopen(app); showReading(app)
        openRatings(app)
        XCTAssertEqual(app.switches["mangabaka-rating-erotica"].value as? String, "1")
        XCTAssertEqual(app.switches["mangabaka-rating-suggestive"].value as? String, "0")
        XCTAssertEqual(app.switches["mangabaka-rating-pornographic"].value as? String, "0")
    }
    @MainActor func testIndependentSortsAndDirectionSurviveRelaunch() {
        let app = launch(); showReading(app)
        app.chooseLibraryOrder("Title"); app.chooseLibraryDirection("Z–A")
        app.openLibrarySection("All")
        app.chooseLibraryOrder("Completion")
        app.openLibraryControls(); capture("Combined-Sort-Options", app); app.closeLibraryControls()
        reopen(app)
        app.openLibrarySection("All")
        app.assertLibraryOrder("Completion")
        showReading(app)
        app.assertLibraryOrder("Title", direction: "Z–A")
    }
    @MainActor func testCustomOpeningStatusPersistsAndDoesNotChangeOtherLibraries() {
        let app = launch(); showReading(app)
        app.revealLibraryControl("library-default-reading").tap()
        let completed = app.buttons["library-default-choice-reading-completed"].firstMatch
        XCTAssertTrue(completed.waitForExistence(timeout: 10), app.debugDescription); completed.tap()
        app.closeLibraryControls()
        XCTAssertTrue(app.buttons["mangabaka-library-status-completed"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["mangabaka-library-status-completed"].isSelected)
        XCTAssertTrue(title("Finished Letters", app).waitForExistence(timeout: 10))
        reopen(app); showReading(app)
        XCTAssertTrue(app.buttons["mangabaka-library-status-completed"].isSelected)
        app.openLibrarySection("All")
        XCTAssertTrue(app.buttons["combined-library-status-active"].isSelected)
        capture("Saved-Custom-Library-Default", app)
    }
}
