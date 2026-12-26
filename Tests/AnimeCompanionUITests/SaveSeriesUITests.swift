import XCTest

/// Saving a series asks for its categories, and a source's titles show their
/// publication status, "Unknown" when the source gives none.
final class SaveSeriesUITests: XCTestCase {
    @MainActor
    func testSavingFilesTheSeriesAndSavedSeriesShowsItThere() {
        let app = launch(), category = "Weekly " + UUID().uuidString.prefix(4)
        open(app, title: 0)
        XCTAssertEqual(status(app).label, "Publication status: Completed")
        let save = saveButton(app); save.tap()

        // Cancel saves nothing.
        XCTAssertTrue(app.buttons["save-series-confirm"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.buttons["save-series-uncategorized"].isSelected)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["save-series-confirm"].waitForNonExistence(timeout: 10))
        XCTAssertEqual(save.label, "Save series")

        save.tap()
        let name = app.textFields["category-new-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15)); name.tap(); name.typeText(category + "\n")
        let row = app.buttons["save-series-category-" + category]
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(row.isSelected, "A category made here is chosen")
        capture("Save-Categories", app)
        app.confirmSave()
        XCTAssertTrue(wait(save, label: "Saved series"), app.debugDescription)

        // Tapping it again edits the same choice.
        save.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 15)); XCTAssertTrue(row.isSelected)
        XCTAssertTrue(app.buttons["save-series-remove"].exists)
        app.confirmSave()

        // My Library has it in the category without a refresh or a relaunch.
        app.openMangaCollection("saved")
        // The category's word in iPad's bar, or its shelf's "See all" on iPhone.
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", (XCUIApplication.isPhone ? "See all, " : "") + category)).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 15), app.debugDescription); app.revealInContent(chip); chip.tap()
        XCTAssertTrue(app.buttons["manga-saved-title-0"].waitForExistence(timeout: 10), app.debugDescription)
        capture("Saved-In-Category", app)
    }

    @MainActor
    func testSavingWithoutAskingAndRemovingFromTheSheet() {
        let app = launch()
        open(app, title: 0)
        saveButton(app).tap()
        let quick = app.switches["save-series-quick"]
        app.swipeUp()
        XCTAssertTrue(quick.waitForExistence(timeout: 15), app.debugDescription)
        let control = quick.switches.firstMatch
        (control.exists ? control : quick).tap()
        app.confirmSave()
        XCTAssertTrue(wait(app.buttons["manga-save-title"], label: "Saved series"))
        app.returnToBrowsing()

        let other = app.buttons["manga-title-1"]
        XCTAssertTrue(other.waitForExistence(timeout: 15)); other.tap()
        let save = saveButton(app); save.tap()
        // The preview's series share a cover and an author, so once the first cover
        // has been read it asks about that. Quick saving skips the categories, not this.
        let separate = app.buttons["duplicate-separate"]
        if separate.waitForExistence(timeout: 6) {
            if !separate.isHittable { app.swipeUp() }
            separate.tap()
        }
        XCTAssertTrue(wait(save, label: "Saved series"), "Saves right away\n" + app.debugDescription)
        XCTAssertFalse(app.buttons["save-series-confirm"].exists)
        save.tap()
        let remove = app.buttons["save-series-remove"]
        XCTAssertTrue(app.buttons["save-series-confirm"].waitForExistence(timeout: 15))
        app.swipeUp()
        XCTAssertTrue(remove.waitForExistence(timeout: 10)); remove.tap()
        let confirm = app.buttons["Remove"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription); confirm.tap()
        XCTAssertTrue(wait(save, label: "Save series"), app.debugDescription)
    }

    /// Holding a title in a source files it without opening its page.
    @MainActor
    func testHoldingATitleInASourceAddsItToACategory() {
        let app = launch(), category = "Later " + UUID().uuidString.prefix(4)
        // Not the title the other tests save: AniNext remembers its category.
        let card = browse(app).buttons["manga-title-1"]
        card.press(forDuration: 1.2)
        app.tapMenuItem("New category…")
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10), app.debugDescription); name.tap(); name.typeText(category)
        app.alerts.buttons["Add"].tap()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS ', saved'"), object: card)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 15), .completed, app.debugDescription)
        capture("Source-Quick-Added", app)
        // Its category is in the menu now.
        card.press(forDuration: 1.2)
        let row = app.buttons[category]
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        capture("Source-Quick-Menu", app)
        app.tapMenuItem("Remove from Local…")
        let remove = app.buttons["Remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 10), app.debugDescription); remove.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (label CONTAINS ', saved')"), object: card)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 15), .completed, app.debugDescription)
        // A category that is there takes a title with one tap.
        card.press(forDuration: 1.2)
        app.tapMenuItem(category)
        let again = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS ', saved'"), object: card)
        XCTAssertEqual(XCTWaiter.wait(for: [again], timeout: 15), .completed, app.debugDescription)
    }

    @MainActor
    func testATitleWithoutAStatusSaysUnknown() {
        let app = launch()
        let card = browse(app).buttons["manga-title-5"]
        app.revealInContent(card)
        XCTAssertEqual(card.value as? String, "Glass House, publication status: Unknown")
        capture("Source-Unknown-Status", app)
        card.tap()
        let label = status(app)
        XCTAssertEqual(label.label, "Publication status: Unknown")
        capture("Series-Unknown-Status", app)
    }

    // MARK: Helpers

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-webtoon-preview", "--ui-webtoon-session", UUID().uuidString] + SavedSeriesView.everySeries
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 15))
        return app
    }
    @MainActor @discardableResult private func browse(_ app: XCUIApplication) -> XCUIApplication {
        app.openMangaCollection("sources")
        let tabs = app.segmentedControls["manga-sources-tab"].buttons.firstMatch
        if !XCUIApplication.isPhone, tabs.waitForExistence(timeout: 5), !tabs.isSelected { tabs.tap() }
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        XCTAssertTrue(app.buttons["manga-title-0"].waitForExistence(timeout: 20), app.debugDescription)
        return app
    }
    @MainActor private func open(_ app: XCUIApplication, title index: Int) {
        browse(app).buttons["manga-title-\(index)"].tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 20), app.debugDescription)
    }
    @MainActor private func saveButton(_ app: XCUIApplication) -> XCUIElement {
        let save = app.buttons["manga-save-title"]
        XCTAssertTrue(save.waitForExistence(timeout: 20), app.debugDescription)
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 20), .completed)
        return save
    }
    @MainActor private func status(_ app: XCUIApplication) -> XCUIElement {
        let label = app.staticTexts["manga-publication-status"]
        XCTAssertTrue(label.waitForExistence(timeout: 20), app.debugDescription)
        return label
    }
    @MainActor private func wait(_ element: XCUIElement, label: String) -> Bool {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        return XCTWaiter.wait(for: [expected], timeout: 20) == .completed
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
}
