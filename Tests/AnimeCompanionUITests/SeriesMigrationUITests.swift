import XCTest

/// Search all sources, migration and the in-app browser from a series page.
/// `--ui-migration-preview` gives the owned preview package a second source,
/// Harbor Mirror, with the same titles, so there is always a replacement.
final class SeriesMigrationUITests: XCTestCase {
    @MainActor
    func testMigratingFromTheSeriesPageMovesProgressAndFollowsTheSeries() {
        let app = launch()
        openTitle(app, source: "preview-en")
        save(app)
        app.buttons["manga-read"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        if !app.buttons["webtoon-close"].exists { app.scrollViews["webtoon-canvas"].tap() }
        XCTAssertTrue(app.buttons["webtoon-close"].waitForExistence(timeout: 5)); app.buttons["webtoon-close"].tap()
        XCTAssertTrue(app.staticTexts["manga-reading-progress"].waitForExistence(timeout: 10))

        openSourceMenu(app)
        capture("Source-Menu", app)
        tapMenuItem(app, id: "manga-source-migrate", label: "Migrate to another source")
        let apply = app.buttons["migration-apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 20), app.debugDescription)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed, "Harbor Mirror must be found and chosen\n" + app.debugDescription)
        capture("Review", app)
        apply.tap()
        let confirm = app.buttons["Migrate series"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Moving needs a confirmation\n" + app.debugDescription); confirm.tap()
        let summary = element(app, "migration-summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(summary.label.contains("1 series moved"), summary.label)
        XCTAssertTrue(app.buttons["migration-undo-all"].exists, "A finished batch can be undone")
        capture("Results", app)
        app.buttons["migration-close"].tap()

        let menu = app.buttons["manga-source-menu"]
        let followed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Harbor Mirror"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [followed], timeout: 15), .completed, "The page must follow the series to Harbor Mirror\n" + app.debugDescription)
        XCTAssertEqual(app.buttons["manga-save-title"].label, "Saved series")
        XCTAssertTrue(app.staticTexts["manga-reading-progress"].waitForExistence(timeout: 10), "Where the person was reading must carry over")
        XCTAssertFalse(app.staticTexts["manga-reading-progress"].label.contains("of 0"), app.staticTexts["manga-reading-progress"].label)
        capture("Moved", app)
    }

    @MainActor
    func testSearchAllSourcesComparesTheOtherSourceAndLinkCanBeUndone() {
        let app = launch()
        openTitle(app, source: "preview-en")
        save(app)
        openSourceMenu(app)
        tapMenuItem(app, id: "manga-source-global-search", label: "Search all sources")
        XCTAssertTrue(element(app, "manga-search-origin").waitForExistence(timeout: 15), app.debugDescription)
        let mirror = app.buttons["unified-source-title-preview-mirror-/series/0"]
        XCTAssertTrue(mirror.waitForExistence(timeout: 30), app.debugDescription)
        capture("Search-All-Sources", app)
        mirror.tap()

        XCTAssertTrue(element(app, "migration-compare-to").waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(element(app, "migration-compare-from").exists)
        let link = app.buttons["migration-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 15), app.debugDescription)
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: link)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 30), .completed, "Linking waits for the other source's chapters\n" + app.debugDescription)
        capture("Compare", app)
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        link.tap()
        let confirm = app.buttons["Link source"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Linking needs a confirmation\n" + app.debugDescription); confirm.tap()
        let undo = app.buttons["migration-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(text(app, "Linked Harbor Mirror").exists, app.debugDescription)
        capture("Linked", app)
        for _ in 0..<4 where !undo.isHittable { app.swipeUp() }
        undo.tap()
        XCTAssertTrue(text(app, "Move undone").waitForExistence(timeout: 15), app.debugDescription)
    }

    @MainActor
    func testOpenInWebViewHasBrowserControlsAndReturnsToTheSeries() {
        let app = launch()
        openTitle(app, source: "preview-mirror")
        openSourceMenu(app)
        tapMenuItem(app, id: "manga-source-webview", label: "Open in WebView")
        let done = app.buttons["series-web-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), app.debugDescription)
        let origin = element(app, "series-web-origin")
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        XCTAssertTrue(origin.label.contains("Harbor Mirror"), "The browser must say which website it shows: " + origin.label)
        for id in ["series-web-back", "series-web-forward", "series-web-reload", "series-web-share", "series-web-safari"] {
            XCTAssertTrue(app.buttons[id].exists, "Missing \(id)\n" + app.debugDescription)
        }
        XCTAssertFalse(app.buttons["series-web-back"].isEnabled, "Nothing to go back to on the first page")
        capture("Browser", app)
        done.tap()
        XCTAssertTrue(app.buttons["manga-source-menu"].waitForExistence(timeout: 10), "Closing the browser must return to the series page")
        XCTAssertTrue(app.buttons["manga-read"].exists)
    }

    @MainActor
    func testBulkMigrationFromSavedSeriesCanBeUndone() {
        let app = launch()
        openTitle(app, source: "preview-en")
        save(app)
        app.terminate(); app.launch()
        app.openMangaCollection("saved")
        let display = app.buttons["saved-series-display"]
        XCTAssertTrue(display.waitForExistence(timeout: 20), app.debugDescription); display.tap()
        tapMenuItem(app, id: "saved-series-migrate", label: "Migrate series")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "migration-series-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription)
        capture("Choose", app)
        row.tap()
        let find = app.buttons["migration-find"]
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: find)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed, app.debugDescription)
        find.tap()
        let apply = app.buttons["migration-apply"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed, app.debugDescription)
        apply.tap()
        let confirm = app.buttons["Migrate series"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription); confirm.tap()
        let undo = app.buttons["migration-undo-all"]
        XCTAssertTrue(undo.waitForExistence(timeout: 30), app.debugDescription)
        undo.tap()
        let summary = element(app, "migration-summary")
        let undone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Migration undone"), object: summary)
        XCTAssertEqual(XCTWaiter.wait(for: [undone], timeout: 20), .completed, app.debugDescription)
        capture("Undone", app)
        app.buttons["migration-close"].tap()
        XCTAssertTrue(app.buttons["manga-saved-title-0"].waitForExistence(timeout: 10), "Undo must keep the series saved")
    }

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-webtoon-preview", "--ui-migration-preview",
                               "--ui-webtoon-session", UUID().uuidString] + SavedSeriesView.everySeries + SavedSeriesView.everyCategory
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 15))
        app.openMangaCollection("sources")
        return app
    }
    @MainActor private func openTitle(_ app: XCUIApplication, source id: String) {
        let source = app.buttons["manga-source-" + id]
        XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        let title = app.buttons["manga-title-0"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), app.debugDescription); title.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 20), app.debugDescription)
    }
    @MainActor private func save(_ app: XCUIApplication) {
        let save = app.buttons["manga-save-title"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 20), .completed); save.tap(); app.confirmSave()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Saved series'"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 20), .completed, app.debugDescription)
    }
    @MainActor private func openSourceMenu(_ app: XCUIApplication) {
        let menu = app.buttons["manga-source-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), app.debugDescription); menu.tap()
    }
    /// Menu items keep their identifier on most systems; the label is the fallback.
    @MainActor private func tapMenuItem(_ app: XCUIApplication, id: String, label: String) {
        let byID = app.buttons[id]
        if byID.waitForExistence(timeout: 5) { byID.tap(); return }
        let byLabel = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        XCTAssertTrue(byLabel.waitForExistence(timeout: 5), "Missing \(id)\n" + app.debugDescription); byLabel.tap()
    }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }
    @MainActor private func text(_ app: XCUIApplication, _ value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "Migration-\(name)"; a.lifetime = .keepAlways; add(a)
    }
}
