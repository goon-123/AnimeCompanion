import XCTest
import UIKit

/// Finding settings by search, choosing title placement from sample cards, and
/// linking a source's title to MangaBaka. Owned fixtures only:
/// `--ui-details-preview` names one title "A Map of Tomorrow (RAW)", with other
/// titles in its description and 14 genres; the preview catalog knows it only
/// by its clean name.
final class SettingsAndLinkingUITests: XCTestCase {
    @MainActor
    func testSettingsSearchOpensTitlePlacementAndTheChoiceIsKept() {
        let app = launch()
        openSettings(app)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Search must be there without scrolling\n" + app.debugDescription)
        capture("Settings", app)
        for word in ["grid", "card", "title", "cover"] {
            field.tap()
            if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
            }
            field.typeText(word)
            XCTAssertTrue(app.buttons["settings-result-cardTitles"].waitForExistence(timeout: 5), "“\(word)” must find it\n" + app.debugDescription)
        }
        capture("Settings-Search", app)
        app.buttons["settings-result-cardTitles"].tap()
        let below = app.buttons["card-title-classic"], on = app.buttons["card-title-overlay"]
        XCTAssertTrue(below.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Appearance & layout"].exists)
        XCTAssertEqual(below.label, "Below Cover"); XCTAssertEqual(on.label, "On Cover")
        capture("Title-Placement", app)
        on.tap(); selected(on)
        capture("Title-Placement-On", app)
        XCTAssertFalse(below.isSelected)
        app.navigationBars["Appearance & layout"].buttons.firstMatch.tap()
        // Search is still open on its results, as it was left.
        app.closeSettings()

        app.terminate(); app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 25))
        openSettings(app)
        let appearance = app.buttons["settings-personalization"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 10)); appearance.tap()
        XCTAssertTrue(on.waitForExistence(timeout: 10)); selected(on)
        below.tap(); selected(below)
    }

    @MainActor
    func testReaderSettingIsFoundByAnotherWordAndSaved() {
        let app = launch()
        openSettings(app)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("vibration")
        let result = app.buttons["settings-result-readerHold"]
        XCTAssertTrue(result.waitForExistence(timeout: 5), app.debugDescription); result.tap()
        XCTAssertTrue(app.navigationBars["Reader"].waitForExistence(timeout: 10), app.debugDescription)
        let hold = app.switches["webtoon-hold-to-scroll"]
        XCTAssertTrue(hold.waitForExistence(timeout: 10)); XCTAssertTrue(hold.isHittable, "Search must scroll to the setting")
        capture("Reader-Settings", app)
        flip(hold)
        value(hold, "0")
        app.navigationBars["Reader"].buttons.firstMatch.tap()
        XCTAssertTrue(result.waitForExistence(timeout: 10), "Back returns to the results"); result.tap()
        XCTAssertTrue(hold.waitForExistence(timeout: 10)); value(hold, "0")
        flip(hold); value(hold, "1")
    }

    @MainActor
    func testGenresStayCompactAndARawTitleLinksToItsMangaBakaEntry() {
        let app = launch()
        app.openMangaCollection("sources")
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        let card = app.buttons["manga-title-3"]
        XCTAssertTrue(card.waitForExistence(timeout: 20), app.debugDescription); app.revealInContent(card); card.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 20), app.debugDescription)

        let genres = app.descendants(matching: .any)["manga-genres"].firstMatch, more = app.buttons["manga-genres-more"]
        XCTAssertTrue(genres.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertLessThanOrEqual(genres.frame.maxX, app.frame.maxX + 1, "Genres must not run off the screen")
        capture("Header", app)
        let compact = genres.frame.height
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        XCTAssertTrue(app.staticTexts["Award Winning"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertGreaterThan(genres.frame.height, compact)
        capture("Header-All-Genres", app)
        more.tap()
        let names = app.buttons["manga-alternative-titles"]
        XCTAssertTrue(names.exists); XCTAssertTrue(names.label.contains("Ashita no Chizu"), names.label)

        app.buttons["manga-link-to-library"].tap()
        let field = app.textFields["manga-link-search-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(field.value as? String, "A Map of Tomorrow", "The release note is left out of the search")
        XCTAssertTrue(app.buttons["manga-link-search-option-original"].exists, "The original title stays an option")
        XCTAssertTrue(app.buttons["manga-link-search-option-extracted"].firstMatch.exists, app.debugDescription)
        let entry = app.buttons["manga-link-catalog-77"], other = app.buttons["manga-link-catalog-75"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(entry.label.contains("Same author"), entry.label)
        if other.exists { XCTAssertLessThan(entry.frame.minY, other.frame.minY, "The best match comes first") }
        capture("Link-Matches", app)
        entry.tap()
        let confirm = app.buttons["manga-link-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Linking is confirmed on a comparison\n" + app.debugDescription)
        capture("Link-Compare", app)
        confirm.tap()
        let state = app.buttons["manga-mangabaka-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 25) || app.navigationBars.firstMatch.exists)
        if !state.exists { app.confirmSave() }
        XCTAssertTrue(state.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(state.label.contains("Linked"), state.label)
        capture("Linked", app)
    }

    // MARK: Helpers

    @MainActor private func selected(_ element: XCUIElement) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 5), .completed, element.debugDescription)
    }
    /// Taps the switch itself: on iPad a tap on the row's edge can be missed.
    @MainActor private func flip(_ row: XCUIElement) {
        (row.descendants(matching: .switch).allElementsBoundByIndex.last ?? row).tap()
    }
    @MainActor private func value(_ element: XCUIElement, _ expected: String) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed, element.debugDescription)
    }
    @MainActor private func openSettings(_ app: XCUIApplication) {
        app.appTab("My Library").tap()
        let options = app.buttons["Library options"].firstMatch, direct = app.buttons["Account and settings"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 15) || direct.exists, app.debugDescription)
        if direct.exists { direct.tap() } else {
            options.tap()
            XCTAssertTrue(app.buttons["Account & settings"].waitForExistence(timeout: 5)); app.buttons["Account & settings"].tap()
        }
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), app.debugDescription)
    }
    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-customization-preview", "--ui-webtoon-preview", "--ui-tracking-preview",
                               "--ui-details-preview", "--ui-webtoon-session", UUID().uuidString]
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 60))
        return app
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "228-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
