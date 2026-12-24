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
        _ = app.readingPlace()

        openSourceMenu(app)
        capture("Source-Sheet-One-Source", app)
        tapSheetRow(app, "manga-source-migrate")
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
        let place = app.readingPlace()
        XCTAssertFalse(place.contains("of 0"), place)
        capture("Moved", app)
    }

    @MainActor
    func testSearchAllSourcesComparesTheOtherSourceAndLinkCanBeUndone() {
        let app = launch()
        openTitle(app, source: "preview-en")
        save(app)
        openSourceMenu(app)
        tapSheetRow(app, "manga-source-global-search")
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

    /// Two linked sources: compared in one sheet, switched with progress kept,
    /// and the preferred source chosen apart from the one being read.
    @MainActor
    func testLinkedSourcesAreComparedSwitchedAndUnlinkedFromOneSheet() {
        let app = launch()
        openTitle(app, source: "preview-en")
        save(app)
        app.buttons["manga-read"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        if !app.buttons["webtoon-close"].exists { app.scrollViews["webtoon-canvas"].tap() }
        XCTAssertTrue(app.buttons["webtoon-close"].waitForExistence(timeout: 5)); app.buttons["webtoon-close"].tap()
        let place = app.readingPlace()

        openSourceMenu(app); tapSheetRow(app, "manga-source-global-search")
        let mirror = app.buttons["unified-source-title-preview-mirror-/series/0"]
        XCTAssertTrue(mirror.waitForExistence(timeout: 30), app.debugDescription); mirror.tap()
        let link = app.buttons["migration-link"]
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isEnabled == true"), object: link)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 30), .completed, app.debugDescription)
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(app.buttons["Link source"].waitForExistence(timeout: 10)); app.buttons["Link source"].tap()
        XCTAssertTrue(app.buttons["migration-undo"].waitForExistence(timeout: 20), app.debugDescription)
        app.returnToBrowsing()
        XCTAssertTrue(element(app, "manga-search-origin").waitForExistence(timeout: 10)); app.returnToBrowsing()

        let menu = app.buttons["manga-source-menu"]
        expect(menu, "label CONTAINS 'Glass House' AND label CONTAINS '2 linked sources'", app)
        expect(menu, "value CONTAINS 'most up-to-date'", app)
        capture("Series-Page-Two-Sources", app)
        openSourceMenu(app)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'linked-source-' AND NOT identifier BEGINSWITH 'linked-source-options'"))
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(rows.count, 2)
        let glass = rows.matching(NSPredicate(format: "label BEGINSWITH 'Glass House'")).firstMatch
        let harbor = rows.matching(NSPredicate(format: "label BEGINSWITH 'Harbor Mirror'")).firstMatch
        for text in ["Currently selected", "4 chapters", "unread", "Released", "checked"] {
            XCTAssertTrue(glass.label.contains(text), "\(text) missing: " + glass.label)
        }
        // Linking says the new source opens first, so it is the preferred one.
        XCTAssertTrue(harbor.label.contains("Preferred source"), harbor.label)
        XCTAssertFalse(glass.label.contains("Preferred source"), glass.label)
        XCTAssertTrue(harbor.label.contains("Same latest chapter"), harbor.label)
        capture("Source-Sheet", app)
        app.buttons["linked-sources-refresh"].tap()
        XCTAssertTrue(app.navigationBars["Sources"].exists, "Refreshing keeps the sheet open")
        harbor.tap()
        expect(menu, "label CONTAINS 'Source, Harbor Mirror'", app)
        XCTAssertEqual(app.buttons["manga-save-title"].label, "Saved series")

        openSourceMenu(app)
        XCTAssertTrue(harbor.waitForExistence(timeout: 10))
        XCTAssertTrue(harbor.label.contains("Currently selected"), harbor.label)
        glass.tap()
        expect(menu, "label CONTAINS 'Source, Glass House'", app)
        openSourceMenu(app)
        XCTAssertTrue(harbor.waitForExistence(timeout: 10))
        XCTAssertTrue(harbor.label.contains("Preferred source"), "Reading from a source doesn't change the preferred one: " + harbor.label)
        app.buttons["linked-sources-done"].tap()
        XCTAssertEqual(app.readingPlace(), place, "Switching keeps where the person was")

        openSourceMenu(app)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'linked-source-options' AND label CONTAINS 'Harbor Mirror'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Unlink from series"].waitForExistence(timeout: 5), app.debugDescription)
        capture("Source-Options", app)
        app.buttons["Unlink from series"].tap()
        XCTAssertTrue(app.buttons["Unlink"].waitForExistence(timeout: 5), app.debugDescription); app.buttons["Unlink"].tap()
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: rows)
        XCTAssertEqual(XCTWaiter.wait(for: [one], timeout: 10), .completed, app.debugDescription)
        app.buttons["linked-sources-done"].tap()
        expect(menu, "NOT label CONTAINS 'linked sources'", app)
    }

    @MainActor private func expect(_ element: XCUIElement, _ format: String, _ app: XCUIApplication) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 20), .completed,
                       "Expected \(format), found “\(element.exists ? element.label + " / " + String(describing: element.value) : "nothing")”\n" + app.debugDescription)
    }

    @MainActor
    func testOpenInWebViewHasBrowserControlsAndReturnsToTheSeries() {
        let app = launch()
        openTitle(app, source: "preview-mirror")
        openSourceMenu(app)
        tapSheetRow(app, "manga-source-webview")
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

    /// Harbor Mirror's website asks for a check that clears by itself: AniNext
    /// runs it, and migration and search go on without a tap.
    @MainActor
    func testAWebsiteCheckThatClearsByItselfNeedsNoTap() {
        let app = launch(["--ui-check-passes"])
        openTitle(app, source: "preview-en")
        save(app)
        openSourceMenu(app)
        tapSheetRow(app, "manga-source-migrate")
        let apply = app.buttons["migration-apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 20), app.debugDescription)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 90), .completed, "Harbor Mirror must be found after its check\n" + app.debugDescription)
        XCTAssertFalse(app.buttons["migration-verify-preview-mirror"].exists)
        XCTAssertFalse(app.buttons["manga-use-source-session"].exists, "No browser may be left open")
        capture("Verified-By-Itself", app)
    }

    /// A check that waits for the person is offered in migration, and
    /// finishing it searches that source again.
    @MainActor
    func testAWebsiteCheckThatWaitsCanBeVerifiedWhileMigrating() {
        let app = launch(["--ui-check-waits"])
        openTitle(app, source: "preview-en")
        save(app)
        openSourceMenu(app)
        tapSheetRow(app, "manga-source-migrate")
        XCTAssertTrue(element(app, "migration-blocked-preview-mirror").waitForExistence(timeout: 40), app.debugDescription)
        capture("Verifying", app)
        let verify = app.buttons["migration-verify-preview-mirror"]
        XCTAssertTrue(verify.waitForExistence(timeout: 90), "AniNext must give up and offer it\n" + app.debugDescription)
        capture("Needs-Person", app)
        verify.tap()
        let use = app.buttons["manga-use-source-session"]
        XCTAssertTrue(use.waitForExistence(timeout: 20), app.debugDescription)
        capture("Website", app)
        use.tap()
        let apply = app.buttons["migration-apply"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 60), .completed, "The verified source must be searched again\n" + app.debugDescription)
        XCTAssertFalse(verify.exists)
    }

    @MainActor private func launch(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-webtoon-preview", "--ui-migration-preview",
                               "--ui-webtoon-session", UUID().uuidString] + extra + SavedSeriesView.everySeries + SavedSeriesView.everyCategory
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
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 10), "One tap opens the sources sheet\n" + app.debugDescription)
    }
    /// The sheet opens half height; its lower rows are a swipe away.
    @MainActor private func tapSheetRow(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons[id].firstMatch, sheet = app.navigationBars["Sources"]
        for _ in 0..<6 where !(row.exists && row.isHittable) {
            let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 260))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -240)))
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Missing \(id)\n" + app.debugDescription); row.tap()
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
