import XCTest

/// The source series page (reading button, chapter list, bulk actions), the
/// floating search on source pages, and titles on covers.
final class SeriesPageUITests: XCTestCase {
    @MainActor
    func testReadingButtonAndBulkChapterActionsFollowProgress() {
        let app = launch()
        openSource(app)
        app.buttons["manga-title-0"].tap()
        let read = app.buttons["manga-read"]
        XCTAssertTrue(read.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(read.label.hasPrefix("Start Reading"), read.label)
        XCTAssertTrue(app.staticTexts["manga-credit"].exists)
        XCTAssertTrue(app.staticTexts["manga-publication-status"].exists)
        XCTAssertTrue(app.staticTexts["manga-chapter-count"].exists)
        capture("Series-Page", app)

        // Read, Save and Link stay in the bar at the bottom, however far the page scrolls.
        let bar = [read, app.buttons["manga-save-title"], app.buttons["manga-link-to-library"]]
        for button in bar { XCTAssertTrue(button.isHittable, button.identifier) }
        let y = read.frame.minY
        XCTAssertGreaterThan(y, app.frame.height * 0.7, "The bar sits at the bottom")
        app.swipeUp()
        for button in bar { XCTAssertTrue(button.isHittable, button.identifier) }
        XCTAssertEqual(read.frame.minY, y, accuracy: 2)
        capture("Bar-After-Scrolling", app)

        // Touch and hold offers selecting, and the bar takes the toolbar's place.
        let counts = app.descendants(matching: .any)["chapter-toolbar-counts"].firstMatch
        wait(counts, "label CONTAINS '4 chapters' AND label CONTAINS '4 unread'")
        let first = app.buttons["manga-chapter-0"], second = app.buttons["manga-chapter-1"]
        app.revealInContent(first)
        first.press(forDuration: 1.2)
        let select = app.buttons["Select chapters"]
        XCTAssertTrue(select.waitForExistence(timeout: 5), app.debugDescription)
        for title in ["Mark as read", "Mark previous as read", "Bookmark"] { XCTAssertTrue(app.buttons[title].exists, title) }
        capture("Chapter-Menu", app)
        select.tap()
        let count = app.staticTexts["chapter-selection-count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(count.label, "1 selected")
        app.revealInContent(second); second.tap()
        wait(count, "label == '2 selected'")
        capture("Selecting", app)
        app.buttons["chapter-selection-read"].tap()
        wait(counts, "label CONTAINS '2 unread'")
        XCTAssertEqual(first.value as? String, "Read")

        // A chapter marked read makes it Continue; all of them, Re-read.
        for _ in 0..<4 where !(read.exists && read.isHittable) { app.swipeDown() }
        XCTAssertTrue(read.label.hasPrefix("Continue Reading"), read.label)
        XCTAssertTrue(read.label.contains("Chapter 3"), read.label)
        let actions = app.buttons["manga-chapter-actions"]
        app.revealInContent(actions); actions.tap()
        let all = app.buttons["Mark all as read"]
        XCTAssertTrue(all.waitForExistence(timeout: 5)); all.tap()
        let confirm = app.buttons["Mark as read"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        wait(counts, "label CONTAINS 'All read'")
        for _ in 0..<4 where !(read.exists && read.isHittable) { app.swipeDown() }
        XCTAssertTrue(read.label.hasPrefix("Re-read"), read.label)
        capture("Finished", app)
    }

    @MainActor
    func testSourceSearchFoldsOnScrollAndIsKeptOnReturn() {
        // The earlier page folds its search. The new ones keep it: see PageDesignsUITests.
        let app = launch(["--ui-manga-pagination", "-manga.source.look.v1", "classic"])
        openSource(app)
        let field = app.textFields["floating-search-field"], folded = app.buttons["floating-search-open"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertGreaterThanOrEqual(app.buttons["manga-title-0"].frame.minY, field.frame.maxY, "Search must not cover the first cards")
        capture("Search-Open", app)
        app.scrollViews["manga-source-catalog"].swipeUp()
        XCTAssertTrue(folded.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(folded.isHittable)
        capture("Search-Folded", app)
        folded.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "Tapping the icon starts a search")
        field.typeText("Glass\n")
        let title = app.buttons["manga-title-0"]
        wait(title, "label CONTAINS 'Glass'")
        capture("Search-Results", app)
        title.tap()
        XCTAssertTrue(app.staticTexts["manga-detail-title"].waitForExistence(timeout: 20), app.debugDescription)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "Glass", "Coming back keeps the search")
    }

    @MainActor
    func testTitlesOnCoversAtDifferentSizesAndRemembered() {
        let app = launch()
        openSource(app)
        let cards = app.buttons["manga-title-0"]
        let classic = cards.frame.height
        capture("Classic", app)
        choose(app, "manga-source-column-option-title-overlay")
        let shorter = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in MainActor.assumeIsolated { cards.frame.height < classic - 20 } }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [shorter], timeout: 10), .completed, "Nothing is left below the cover")
        XCTAssertTrue(cards.label.contains("The Glass Harbor"))
        capture("Overlay", app)
        for count in [2, 4] {
            choose(app, "manga-source-column-option-\(count)")
            capture("Overlay-\(count)", app)
        }
        app.terminate(); app.launch()
        app.openMangaCollection("sources")
        openSource(app)
        XCTAssertLessThan(cards.frame.height, cards.frame.width * 1.6, "The choice is remembered")
        capture("Overlay-Remembered", app)
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 15), app.debugDescription)
        capture("Overlay-Library", app)
        app.openMangaCollection("sources"); openSource(app)
        choose(app, "manga-source-column-option-0")
        choose(app, "manga-source-column-option-title-classic")
    }

    // MARK: Helpers

    @MainActor private func choose(_ app: XCUIApplication, _ id: String) {
        let menu = app.buttons["manga-source-columns"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), app.debugDescription); menu.tap()
        let option = app.buttons[id]
        XCTAssertTrue(option.waitForExistence(timeout: 5), app.debugDescription); option.tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: option)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 5), .completed)
    }
    @MainActor private func wait(_ element: XCUIElement, _ format: String) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 20), .completed, "Expected \(format), found “\(element.exists ? element.label : "nothing")”")
    }
    @MainActor private func launch(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-reset-content-preferences", "--ui-webtoon-preview",
                               "--ui-webtoon-session", UUID().uuidString] + extra
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        app.openMangaCollection("sources")
        return app
    }
    @MainActor private func openSource(_ app: XCUIApplication) {
        if app.buttons["manga-title-0"].exists { return }
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        XCTAssertTrue(app.buttons["manga-title-0"].waitForExistence(timeout: 20), app.debugDescription)
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "SeriesPage-\(name)"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
