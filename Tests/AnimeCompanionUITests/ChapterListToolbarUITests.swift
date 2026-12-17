import XCTest

/// The chapter list toolbar, its sort and filter sheet and scanlation groups.
/// `--ui-chapter-groups-preview` gives the owned preview titles 127 chapters
/// from three groups: Harbor Scans 1–60, Tide Team 1–40 and 50–60, Lantern TL 30–45.
final class ChapterListToolbarUITests: XCTestCase {
    @MainActor
    func testArrowFiltersGroupPriorityStickyBarAndMemory() {
        let app = launch(fresh: true)
        openTitle(app)
        let counts = element(app, "chapter-toolbar-counts")
        app.revealInContent(counts)
        wait(counts, labelContains: "127 chapters", app)
        XCTAssertTrue(counts.label.contains("3 groups"), counts.label)

        // The arrow flips the list at once and keeps the sort.
        let arrow = app.buttons["chapter-sort-direction"]
        XCTAssertEqual(arrow.value as? String, "Oldest first")
        arrow.tap()
        wait(arrow, valueIs: "Newest first", app)
        let newest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chapter 60")).firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 5), "Newest first starts at chapter 60\n" + app.debugDescription)
        capture("Newest-First", app)

        // Priority mode shows one version of each chapter and keeps the others.
        openSheet(app)
        let mode = app.segmentedControls["chapter-group-mode"]
        capture("Filter-Sheet", app)
        reveal(mode, app)
        mode.buttons["Priority"].tap()
        XCTAssertTrue(element(app, "chapter-priority-Harbor Scans").waitForExistence(timeout: 5), "Groups can be ranked")
        capture("Group-Priority", app)
        closeSheet(app)
        wait(counts, labelContains: "60 shown", app)
        XCTAssertEqual(app.buttons["chapter-filter-button"].value as? String, "1 filter on")
        XCTAssertTrue(app.buttons["manga-chapter-versions"].firstMatch.waitForExistence(timeout: 5), "Folded versions stay reachable")

        // The bar stays in view below the navigation bar on a long list.
        for _ in 0..<5 { app.swipeUp() }
        XCTAssertTrue(arrow.isHittable, "The toolbar sticks while the list scrolls")
        let bar = app.navigationBars.firstMatch
        if bar.exists { XCTAssertGreaterThanOrEqual(arrow.frame.minY, bar.frame.maxY - 2, "The toolbar sits below the navigation bar") }
        capture("Sticky", app)

        // Hiding a group in filter mode.
        openSheet(app)
        reveal(mode, app)
        mode.buttons["Filter"].tap()
        let lantern = app.buttons["chapter-group-Lantern TL"]
        reveal(lantern, app)
        lantern.tap()
        closeSheet(app)
        wait(counts, labelContains: "111 shown", app)

        // Kept for this series after a relaunch.
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-fresh-feeds-and-chapters" }
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        app.openMangaCollection("sources")
        openTitle(app)
        app.revealInContent(element(app, "chapter-toolbar-counts"))
        wait(element(app, "chapter-toolbar-counts"), labelContains: "111 shown", app)
        XCTAssertEqual(app.buttons["chapter-sort-direction"].value as? String, "Newest first")

        // Reset brings back the defaults.
        openSheet(app)
        let reset = app.buttons["chapter-options-reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5)); reset.tap()
        closeSheet(app)
        wait(element(app, "chapter-toolbar-counts"), labelContains: "127 chapters", app)
        XCTAssertFalse(element(app, "chapter-toolbar-counts").label.contains("shown"))
        XCTAssertEqual(app.buttons["chapter-sort-direction"].value as? String, "Oldest first")
    }

    @MainActor
    func testSortTabAndSearch() {
        let app = launch(fresh: true)
        openTitle(app)
        let counts = element(app, "chapter-toolbar-counts")
        app.revealInContent(counts)
        wait(counts, labelContains: "127 chapters", app)
        openSheet(app)
        app.segmentedControls["chapter-options-tab"].buttons["Sort"].tap()
        let byName = app.buttons["chapter-sort-name"]
        reveal(byName, app); byName.tap()
        capture("Sort-Tab", app)
        closeSheet(app)
        XCTAssertEqual(app.buttons["chapter-sort-direction"].value as? String, "A to Z")
        app.buttons["chapter-sort-direction"].tap()
        wait(app.buttons["chapter-sort-direction"], valueIs: "Z to A", app)

        app.buttons["chapter-search-button"].tap()
        let field = app.textFields["manga-chapter-search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Chapter 45")
        wait(counts, labelContains: "2 shown", app)
        capture("Search", app)
    }

    /// Anime episodes share the bar: the arrow, search and the options sheet, with
    /// the order remembered for each anime.
    @MainActor
    func testEpisodeToolbarFlipsSearchesAndRemembersOrder() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-library-design-preview", "--ui-library-detail-preview",
                               "--ui-playback-preview", "--ui-reset-content-preferences", "--ui-fresh-feeds-and-chapters"]
        app.launch()
        openEpisodes(app)
        let arrow = app.buttons["chapter-sort-direction"]
        app.revealInContent(arrow)
        XCTAssertEqual(arrow.value as? String, "Oldest first")
        XCTAssertTrue(element(app, "chapter-toolbar-counts").label.contains("episodes"), element(app, "chapter-toolbar-counts").label)
        arrow.tap()
        wait(arrow, valueIs: "Newest first", app)

        app.buttons["chapter-search-button"].tap()
        XCTAssertTrue(app.textFields["anime-episode-search"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["chapter-search-button"].tap()
        gone(app.textFields["anime-episode-search"])

        app.buttons["chapter-filter-button"].tap()
        let sheet = app.navigationBars["Episodes"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.segmentedControls["episode-filter-picker"].waitForExistence(timeout: 5))
        capture("Episode-Options", app)
        sheet.buttons["Done"].tap()
        gone(sheet)

        // Remembered for this anime after a relaunch.
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-fresh-feeds-and-chapters" }
        app.launch()
        openEpisodes(app)
        let again = app.buttons["chapter-sort-direction"]
        app.revealInContent(again)
        XCTAssertEqual(again.value as? String, "Newest first")
    }

    // MARK: Helpers

    @MainActor private func launch(fresh: Bool) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-webtoon-preview", "--ui-chapter-groups-preview",
                               "--ui-webtoon-session", UUID().uuidString]
        if fresh { app.launchArguments.append("--ui-fresh-feeds-and-chapters") }
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        app.openMangaCollection("sources")
        return app
    }
    @MainActor private func openTitle(_ app: XCUIApplication) {
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        let title = app.buttons["manga-title-0"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), app.debugDescription); title.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 20), app.debugDescription)
    }
    @MainActor private func openEpisodes(_ app: XCUIApplication) {
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 25)); app.appTab("My Library").tap()
        let entry = app.buttons["library-entry-1"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15), app.debugDescription)
        app.revealInContent(entry); entry.tap()
        let episodes = app.descendants(matching: .any)["anime-detail-tabs"].buttons["Episodes"]
        XCTAssertTrue(episodes.waitForExistence(timeout: 15), app.debugDescription); episodes.tap()
    }
    @MainActor private func openSheet(_ app: XCUIApplication) {
        let filter = app.buttons["chapter-filter-button"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        if !filter.isHittable { app.revealInContent(filter) }
        filter.tap()
        XCTAssertTrue(app.navigationBars["Chapters"].waitForExistence(timeout: 5), app.debugDescription)
    }
    @MainActor private func closeSheet(_ app: XCUIApplication) {
        app.navigationBars["Chapters"].buttons["Done"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.navigationBars["Chapters"])
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
    }
    /// Sheet contents: drag up inside the sheet, just below its title bar, which
    /// grows a half-height sheet first and then scrolls it. Rows further down
    /// may not exist until they're scrolled near.
    @MainActor private func reveal(_ element: XCUIElement, _ app: XCUIApplication) {
        let bar = app.navigationBars["Chapters"]
        for _ in 0..<8 where !(element.exists && element.isHittable) {
            let top = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
            top.withOffset(CGVector(dx: 0, dy: 240)).press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 40)))
        }
        XCTAssertTrue(element.waitForExistence(timeout: 2) && element.isHittable, "Could not reveal \(element.identifier)\n" + app.debugDescription)
    }
    @MainActor private func gone(_ element: XCUIElement) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed, "\(element) should close")
    }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }
    @MainActor private func wait(_ element: XCUIElement, labelContains text: String, _ app: XCUIApplication) {
        // Generous: typing re-filters a long list on every key on a slow simulator.
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 30), .completed, "Expected “\(text)” in “\(element.label)”")
    }
    @MainActor private func wait(_ element: XCUIElement, valueIs text: String, _ app: XCUIApplication) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed, "Expected “\(text)”, found \(String(describing: element.value))")
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "Chapters-\(name)"; a.lifetime = .keepAlways; add(a)
    }
}
