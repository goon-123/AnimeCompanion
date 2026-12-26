import XCTest

final class MangaBrowsingUITests: XCTestCase {
    @MainActor
    func testDelayedPagesAppendAndRepeatedPagePausesInsteadOfSpinning() {
        let app = launch(["--ui-manga-pagination"])
        openSource(app)
        reveal(app.buttons["manga-title-11"], in: app)
        XCTAssertTrue(app.buttons["manga-title-11"].exists, "Page 2 must actually append new covers")
        let paused = app.staticTexts["manga-catalog-stalled"]
        reveal(paused, in: app)
        XCTAssertFalse(app.progressIndicators["manga-catalog-loading"].exists)
        capture("Pagination-Paused", app)
        // Under the message, so it can still be behind the tab bar.
        let next = app.buttons["manga-catalog-next-page"]
        reveal(next, in: app); next.tap()
        reveal(app.buttons["manga-title-17"], in: app)
        reveal(app.staticTexts["manga-catalog-end"], in: app)
        XCTAssertFalse(paused.exists)
        XCTAssertFalse(app.buttons["manga-catalog-load-more"].exists)
        capture("Pagination-End", app)
    }
    @MainActor
    func testFailedNextPageKeepsCoversAndCanRetry() {
        let app = launch(["--ui-manga-pagination", "--ui-manga-pagination-error"])
        openSource(app)
        reveal(app.buttons["manga-catalog-retry"], in: app)
        XCTAssertTrue(app.buttons["manga-title-5"].exists)
        app.buttons["manga-catalog-retry"].tap()
        reveal(app.buttons["manga-title-11"], in: app)
        reveal(app.staticTexts["manga-catalog-end"], in: app)
        XCTAssertFalse(app.buttons["manga-catalog-retry"].exists)
    }
    @MainActor
    func testAnimeDetailsFromLibraryAndExploreOpenFreshEditableMangaSearch() {
        let app = launch()
        app.appTab("My Library").tap()
        let entry = app.buttons["library-entry-1"]
        app.revealInContent(entry); entry.tap()
        openMangaShortcut(app, expected: "Phase 2 tracked title")
        let field = app.textFields["manga-search-title"]
        let clear = app.buttons["manga-search-clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 10)); clear.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        field.typeText("The Glass Harbor\n")
        // A slow simulator is still typing when the keys have been sent.
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'The Glass Harbor'"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 15), .completed, "\(field.value ?? "")")
        let result = app.buttons["unified-source-title-preview-en-/series/0"]
        XCTAssertTrue(result.waitForExistence(timeout: 15)); result.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 10))

        // The search opened over the library series: Back leads out through it,
        // and Explore is where it was left.
        app.returnToBrowsing()
        XCTAssertTrue(field.waitForExistence(timeout: 10)); app.returnToBrowsing()
        XCTAssertTrue(app.buttons["detail-options"].waitForExistence(timeout: 10)); app.returnToBrowsing()
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        app.openMangaExplore(); app.openExploreMedia(written: false)
        // Trending is the Top 10 row, which has its own buttons.
        let explore = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["top-ten-2", "explore-shelf-entry-2"])).firstMatch
        app.revealInContent(explore); explore.tap()
        openMangaShortcut(app, expected: "Phase 2 title 2")
        XCTAssertFalse(app.buttons["manga-read"].exists)
        capture("Anime-To-Manga-Search", app)
    }
    @MainActor
    func testUnifiedSearchShowsSourceGroupsAndOpensTheNativeSeries() {
        let app = launch()
        app.openMangaExplore()
        app.openExploreSearch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("Glass\n")
        // The scopes are a scrolling row: Sources can start past its right edge.
        let sources = app.buttons["search-scope-sources"]
        XCTAssertTrue(sources.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["search-scope-reading"].isSelected, "Manga & Novels searches manga, novels and sources")
        // By frame: asking an off-screen chip whether it's hittable is an error.
        let window = app.windows.firstMatch
        for _ in 0..<4 where sources.frame.maxX > window.frame.maxX - 8 {
            let row = window.coordinate(withNormalizedOffset: .zero)
            let y = sources.frame.midY - window.frame.minY
            row.withOffset(CGVector(dx: window.frame.width * 0.8, dy: y))
                .press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: window.frame.width * 0.2, dy: y)))
        }
        sources.tap()
        let pinned = app.switches["manga-search-pinned-only"]
        XCTAssertTrue(pinned.waitForExistence(timeout: 10), app.debugDescription)
        if pinned.value as? String == "1" { pinned.tap() }
        XCTAssertTrue(app.buttons["manga-search-source-preview-en"].waitForExistence(timeout: 10))
        let result = app.buttons["unified-source-title-preview-en-/series/0"]
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        capture("Bulk-Source-Search", app)
        result.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 10))
    }
    @MainActor
    func testRepositoryIconsAppearInSourcesAndExtensionInstallRows() {
        let app = launch()
        let iconID = "manga-icon-loaded-eu.kanade.tachiyomi.extension.en.webtoonpreview"
        XCTAssertTrue(app.images[iconID].firstMatch.waitForExistence(timeout: 15))
        capture("Source-Icon", app)
        if XCUIApplication.isPhone {
            app.buttons["manga-sources-manage"].tap()
            XCTAssertTrue(app.navigationBars["Manage sources"].waitForExistence(timeout: 10), app.debugDescription)
        } else {
            app.buttons["local-reading-options"].tap()
            app.buttons["Manage sources"].tap()
        }
        let icon = app.images[iconID].firstMatch
        for _ in 0..<5 where !icon.isHittable { app.swipeUp() }
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        capture("Extension-Install-Icon", app)
    }
    @MainActor
    func testSourceFiltersSortTheCatalogAndClearBackToPopular() {
        let app = launch()
        openSource(app)
        XCTAssertTrue(app.buttons["manga-title-0"].label.contains("The Glass Harbor"))
        app.buttons["manga-source-filters"].tap()
        let apply = app.buttons["source-filters-apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Filters apply to Glass House titles"].waitForExistence(timeout: 10))
        // Sort by title: the first pick is descending, the second flips it.
        app.buttons["source-filter-Sort"].tap()
        let byTitle = app.buttons["source-filter-Sort-Title"]
        XCTAssertTrue(byTitle.waitForExistence(timeout: 10))
        byTitle.tap(); byTitle.tap()
        XCTAssertEqual(byTitle.value as? String, "Ascending")
        // Genres cycle through included and excluded.
        app.buttons["source-filter-Genres"].tap()
        let fantasy = app.buttons["source-filter-Fantasy"]
        XCTAssertTrue(fantasy.waitForExistence(timeout: 10))
        fantasy.tap()
        XCTAssertEqual(fantasy.value as? String, "Included")
        fantasy.tap()
        XCTAssertEqual(fantasy.value as? String, "Excluded")
        capture("Filters-Sheet", app)
        apply.tap()
        XCTAssertTrue(app.buttons["manga-source-clear-filters"].waitForExistence(timeout: 10))
        let first = app.buttons["manga-title-0"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertTrue(first.label.contains("A Map of Tomorrow"), first.label)
        capture("Filters-Applied", app)
        // Reopening keeps the choices; clearing returns to Popular.
        app.buttons["manga-source-filters"].tap()
        XCTAssertTrue(apply.waitForExistence(timeout: 10))
        app.buttons["source-filter-Genres"].tap()
        XCTAssertEqual(app.buttons["source-filter-Fantasy"].value as? String, "Excluded")
        app.buttons["source-filters-cancel"].tap()
        app.buttons["manga-source-clear-filters"].tap()
        XCTAssertFalse(app.buttons["manga-source-clear-filters"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["manga-title-0"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["manga-title-0"].label.contains("The Glass Harbor"))
    }
    @MainActor
    func testSourceCheckReadsOneSeriesThroughEveryStep() {
        let app = launch()
        openSource(app)
        app.buttons["manga-source-settings"].tap()
        let open = app.buttons["source-check-open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15)); open.tap()
        let run = app.buttons["source-check-run"]
        XCTAssertTrue(run.waitForExistence(timeout: 10)); run.tap()
        XCTAssertTrue(app.staticTexts["source-check-passed"].waitForExistence(timeout: 30))
        for stage in ["catalog", "series", "pages", "image", "search"] {
            let row = app.descendants(matching: .any)["source-check-\(stage)"].firstMatch
            XCTAssertEqual(row.value as? String, "Passed", stage)
        }
        XCTAssertTrue(app.buttons["Check again"].exists)
        capture("Source-Check", app)
    }
    @MainActor
    func testCheckSourcesReadsEachListedSourceAndOffersAShareableReport() {
        let app = launch()
        if XCUIApplication.isPhone { app.buttons["manga-sources-manage"].tap() }
        let card = app.buttons["manga-check-sources"]
        XCTAssertTrue(card.waitForExistence(timeout: 10)); app.revealInContent(card); card.tap()
        let run = app.buttons["source-check-all-run"]
        XCTAssertTrue(run.waitForExistence(timeout: 10)); run.tap()
        let row = app.descendants(matching: .any)["source-check-all-preview-en"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let read = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Read"), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [read], timeout: 30), .completed, String(describing: row.value))
        XCTAssertTrue(app.buttons["source-check-all-share"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["source-check-all-run"].exists, "The run button returns when the check ends")
        capture("Check-Sources", app)
    }
    @MainActor private func launch(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-reset-content-preferences", "--ui-webtoon-preview", "--ui-webtoon-session", UUID().uuidString] + extra
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 15))
        app.openMangaCollection("sources")
        if !XCUIApplication.isPhone {
            // The page remembers its tab, and another test may have left it on Extensions.
            let tabs = app.segmentedControls["manga-sources-tab"]
            XCTAssertTrue(tabs.waitForExistence(timeout: 15))
            if !tabs.buttons.element(boundBy: 0).isSelected { tabs.buttons.element(boundBy: 0).tap() }
        }
        XCTAssertTrue(app.buttons["manga-source-preview-en"].waitForExistence(timeout: 15))
        return app
    }
    @MainActor private func openSource(_ app: XCUIApplication) {
        app.buttons["manga-source-preview-en"].tap()
        XCTAssertTrue(app.buttons["manga-title-0"].waitForExistence(timeout: 15))
    }
    @MainActor private func openMangaShortcut(_ app: XCUIApplication, expected: String) {
        app.openAnimeActions()
        let action = app.buttons["detail-find-manga"]
        app.revealInContent(action); action.tap()
        let field = app.textFields["manga-search-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        XCTAssertEqual(field.value as? String, expected)
    }
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let catalog = app.scrollViews["manga-source-catalog"]
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            catalog.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Manga-Browse-\(name)"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
