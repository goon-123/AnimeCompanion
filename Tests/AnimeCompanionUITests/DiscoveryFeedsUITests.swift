import XCTest

/// Saving a Manga Discovery search as a feed, pinning it to Home and Explore,
/// opening it, and finding it in Customize Home after a relaunch.
/// `--ui-unified-preview` answers MangaBaka searches with owned fixtures.
final class DiscoveryFeedsUITests: XCTestCase {
    @MainActor
    func testSaveAFeedPinItToHomeAndExploreAndOpenIt() {
        let app = launch()
        app.openMangaExplore()
        openTool("mangabaka-search", menu: "Search with filters", app)

        // Save as feed, with a live preview, a name, a style and a Home pin.
        let save = app.buttons["discovery-save-feed"]
        XCTAssertTrue(save.waitForExistence(timeout: 15), app.debugDescription); save.tap()
        let name = app.textFields["discovery-feed-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), app.debugDescription)
        // The name starts as a suggestion from the filters; clear it first.
        name.tap()
        let clear = app.buttons["Clear name"]
        if clear.waitForExistence(timeout: 3) { clear.tap(); name.tap() }
        name.typeText("Harbor Picks\n")
        XCTAssertEqual(name.value as? String, "Harbor Picks")
        if !XCUIApplication.isPhone { let grid = app.buttons["discovery-feed-style-grid"]; reveal(grid, app); grid.tap() }
        let home = app.switches["discovery-feed-pin-home"]
        reveal(home, app)
        if (home.value as? String) != "1" { (home.descendants(matching: .switch).allElementsBoundByIndex.last ?? home).tap() }
        let pinned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: home)
        XCTAssertEqual(XCTWaiter.wait(for: [pinned], timeout: 5), .completed, "Show on Home turns on")
        if XCUIApplication.isPhone {
            // The look is one row, there while the feed shows on Home.
            let look = app.buttons["discovery-feed-style"]
            reveal(look, app); look.tap(); app.tapMenuItem("Grid")
        }
        XCTAssertEqual(app.switches["discovery-feed-pin-explore"].value as? String, "1", "New feeds show in Manga Explore")
        capture("Editor", app)
        app.buttons["discovery-feed-save"].tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: name)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)

        // Pinned to Manga Explore, with a shortcut at the top.
        goBack(from: "Most popular", app) // Discovery's title is its sort.
        let shortcut = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Harbor Picks")).firstMatch
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10), "The feed has a shortcut on Manga Explore\n" + app.debugDescription)
        if XCUIApplication.isPhone { app.revealInContent(shortcut); shortcut.tap() }
        let onExplore = element(app, "discovery-feed-Harbor Picks")
        scroll(app.scrollViews["manga-explore-scroll"], to: onExplore, app)
        capture("Explore", app)

        // On Home too, after a relaunch, so the feed and its pin are saved.
        // The app starts on Home on both devices; on iPad, switching tabs from
        // Explore can leave the sidebar sliding over Home's bar.
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-fresh-feeds-and-chapters" || $0 == "--ui-reset-content-preferences" }
        app.launch()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 20), app.debugDescription)
        // Home is a lazy list and the feed sits below Continue reading, so it
        // only exists once it's scrolled near.
        let onHome = element(app, "discovery-feed-Harbor Picks")
        scroll(app.scrollViews["home-dashboard"], to: onHome, app)
        capture("Home", app)
        let viewAll = onHome.buttons["discovery-feed-view-all"]
        XCTAssertTrue(viewAll.waitForExistence(timeout: 5)); viewAll.tap()
        XCTAssertTrue(element(app, "discovery-feed-title").waitForExistence(timeout: 15), app.debugDescription)
        capture("Feed", app)
        goBack(from: "Harbor Picks", app)

        // Edit Home places it with the widgets.
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["home-customize"].tap()
        let remove = app.buttons["home-remove-feed-Harbor Picks"]
        scroll(element(app, "home-edit-sheet"), to: remove, app)
        XCTAssertTrue(element(app, "home-visible-feed-Harbor Picks").exists, "A pinned feed has a row like a widget\n" + app.debugDescription)
        capture("Home-Editing", app)
        app.buttons["home-finish-editing"].tap()
    }

    @MainActor
    func testManagerOffersExamplesAndKeepsFeedsInOrder() {
        let app = launch()
        app.openMangaExplore()
        openTool("discovery-feeds-manage", menu: "Discovery feeds", app)
        XCTAssertTrue(element(app, "discovery-feeds-empty").waitForExistence(timeout: 10), app.debugDescription)
        capture("Manager-Empty", app)
        let hiddenGems = app.buttons["Add Hidden Gems"]
        app.revealInContent(hiddenGems); hiddenGems.tap()
        let row = app.buttons["discovery-feed-row-Hidden Gems"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        row.swipeLeft()
        let duplicate = app.buttons["Duplicate"]
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5)); duplicate.tap()
        XCTAssertTrue(app.buttons["discovery-feed-row-Hidden Gems copy"].waitForExistence(timeout: 10))
        capture("Manager", app)
        row.tap()
        XCTAssertTrue(element(app, "discovery-feed-title").waitForExistence(timeout: 15))
    }

    // MARK: Helpers

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview",
                               "--ui-unified-preview", "--ui-redesign-preview", "--ui-fresh-feeds-and-chapters",
                               // Classic Explore, where Manga Explore has the Discovery search and feed shortcuts.
                               "--ui-classic-explore"]
        app.launch()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 20), app.debugDescription)
        return app
    }
    /// A button on iPad's page; in the "…" menu on iPhone.
    @MainActor private func openTool(_ id: String, menu: String, _ app: XCUIApplication) {
        guard XCUIApplication.isPhone else { tap(app.buttons[id], app); return }
        app.buttons["explore-customize"].tap(); app.tapMenuItem(menu)
    }
    @MainActor private func tap(_ item: XCUIElement, _ app: XCUIApplication) {
        XCTAssertTrue(item.waitForExistence(timeout: 15), app.debugDescription)
        app.revealInContent(item); item.tap()
    }
    /// Editor contents: short drags just below the editor's navigation bar, so
    /// lazy sections (the display styles) appear without a fling overshooting them.
    @MainActor private func reveal(_ item: XCUIElement, _ app: XCUIApplication) {
        let bar = app.navigationBars.containing(.button, identifier: "discovery-feed-save").firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<10 where !(item.exists && item.isHittable) {
            let top = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
            top.withOffset(CGVector(dx: 0, dy: 260)).press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 40)))
        }
        XCTAssertTrue(item.waitForExistence(timeout: 2) && item.isHittable, "Could not reveal \(item.identifier)\n" + app.debugDescription)
    }
    /// Leaves a pushed page by its own bar's back button. On iPad the bars also
    /// hold Show Sidebar, which can come first.
    @MainActor private func goBack(from title: String, _ app: XCUIApplication) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 10), app.debugDescription)
        let back = bar.buttons.matching(NSPredicate(format: "identifier != 'ToggleSidebar'")).element(boundBy: 0)
        XCTAssertTrue(back.exists, app.debugDescription); back.tap()
    }
    /// Drags a known page directly. (`revealInContent` first checks dozens of
    /// screens to find the page, which costs most of a minute a step here.)
    @MainActor private func scroll(_ page: XCUIElement, to item: XCUIElement, _ app: XCUIApplication) {
        XCTAssertTrue(page.waitForExistence(timeout: 15), app.debugDescription)
        for _ in 0..<16 {
            let bounds = page.frame
            if item.exists && item.isHittable && item.frame.midY > bounds.minY + 12 && item.frame.midY < bounds.maxY - 35 { return }
            let back = item.exists && item.frame.height > 0 && item.frame.midY < bounds.midY
            let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: back ? 0.35 : 0.75))
            let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: back ? 0.70 : 0.40))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTAssertTrue(item.isHittable, "Could not reveal \(item.identifier)\n" + app.debugDescription)
    }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "Feeds-\(name)"; a.lifetime = .keepAlways; add(a)
    }
}
