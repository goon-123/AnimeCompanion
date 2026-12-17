import XCTest

/// Saving a Manga Discovery search as a feed, pinning it to Home and Explore,
/// opening it, and finding it in Customize Home after a relaunch.
/// `--ui-unified-preview` answers MangaBaka searches with owned fixtures.
final class DiscoveryFeedsUITests: XCTestCase {
    @MainActor
    func testSaveAFeedPinItToHomeAndExploreAndOpenIt() {
        let app = launch()
        app.appTab("Explore").tap()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        chooseDesign("classic", app)
        let written = app.buttons["media-section-written"]
        XCTAssertTrue(written.waitForExistence(timeout: 10)); written.tap()
        tap(app.buttons["mangabaka-search"], app)

        // Save as feed, with a live preview, a name, a style and a Home pin.
        let save = app.buttons["discovery-save-feed"]
        XCTAssertTrue(save.waitForExistence(timeout: 15), app.debugDescription); save.tap()
        let name = app.textFields["discovery-feed-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), app.debugDescription)
        name.tap(); name.typeText("Harbor Picks\n")
        let grid = app.buttons["discovery-feed-style-grid"]
        reveal(grid, app); grid.tap()
        let home = app.switches["discovery-feed-pin-home"]
        reveal(home, app)
        if (home.value as? String) != "1" { home.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        let pinned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: home)
        XCTAssertEqual(XCTWaiter.wait(for: [pinned], timeout: 5), .completed, "Show on Home turns on")
        XCTAssertEqual(app.switches["discovery-feed-pin-explore"].value as? String, "1", "New feeds show in Manga Explore")
        capture("Editor", app)
        app.buttons["discovery-feed-save"].tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: name)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)

        // Pinned to Manga Explore, with a shortcut at the top.
        let back = app.navigationBars.buttons.firstMatch
        if back.exists && back.isHittable { back.tap() }
        let shortcut = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Harbor Picks")).firstMatch
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10), "The feed has a shortcut on Manga Explore\n" + app.debugDescription)
        let onExplore = element(app, "discovery-feed-Harbor Picks")
        app.revealInContent(onExplore)
        capture("Explore", app)

        // On Home too, where View All opens the whole feed.
        // Home is a lazy list and the feed sits below Continue reading, so it
        // only exists once it's scrolled near.
        app.appTab("Home").tap()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 15), app.debugDescription)
        let onHome = element(app, "discovery-feed-Harbor Picks")
        app.revealInContent(onHome)
        capture("Home", app)
        let viewAll = onHome.buttons["discovery-feed-view-all"]
        XCTAssertTrue(viewAll.waitForExistence(timeout: 5)); viewAll.tap()
        XCTAssertTrue(element(app, "discovery-feed-title").waitForExistence(timeout: 15), app.debugDescription)
        capture("Feed", app)
        app.navigationBars.buttons.firstMatch.tap()

        // Customize Home places it with the widgets.
        app.buttons["home-actions"].tap()
        app.buttons["home-customize"].tap()
        let hide = app.buttons["home-hide-feed-Harbor Picks"]
        app.revealInContent(hide)
        XCTAssertTrue(app.buttons["home-drag-feed-Harbor Picks"].exists, "A pinned feed can be dragged like a widget")
        capture("Home-Editing", app)
        app.buttons["home-finish-editing"].tap()

        // Still there after a relaunch.
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-fresh-feeds-and-chapters" || $0 == "--ui-reset-content-preferences" }
        app.launch()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 20), app.debugDescription)
        let again = element(app, "discovery-feed-Harbor Picks")
        app.revealInContent(again)
        XCTAssertTrue(again.exists, "Feeds and their Home pin survive a relaunch\n" + app.debugDescription)
    }

    @MainActor
    func testManagerOffersExamplesAndKeepsFeedsInOrder() {
        let app = launch()
        app.appTab("Explore").tap()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        chooseDesign("classic", app)
        let written = app.buttons["media-section-written"]
        XCTAssertTrue(written.waitForExistence(timeout: 10)); written.tap()
        let manage = app.buttons["discovery-feeds-manage"]
        XCTAssertTrue(manage.waitForExistence(timeout: 15)); manage.tap()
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
                               "--ui-unified-preview", "--ui-redesign-preview", "--ui-fresh-feeds-and-chapters"]
        app.launch()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 20), app.debugDescription)
        return app
    }
    @MainActor private func chooseDesign(_ value: String, _ app: XCUIApplication) {
        if app.buttons["media-section-anime"].exists { tap(app.buttons["explore-customize"], app) }
        tap(app.buttons["explore-designs"], app)
        XCTAssertTrue(app.buttons["explore-design-" + value].waitForExistence(timeout: 10))
        app.buttons["explore-design-" + value].tap()
        app.navigationBars["Explore design"].buttons["Done"].tap()
    }
    @MainActor private func tap(_ item: XCUIElement, _ app: XCUIApplication) {
        XCTAssertTrue(item.waitForExistence(timeout: 15), app.debugDescription)
        app.revealInContent(item); item.tap()
    }
    /// Sheet contents: swipe up, which grows the sheet first and then scrolls it.
    @MainActor private func reveal(_ item: XCUIElement, _ app: XCUIApplication) {
        XCTAssertTrue(item.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<8 where !item.isHittable { app.swipeUp() }
        XCTAssertTrue(item.isHittable, "Could not reveal \(item.identifier)")
    }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "Feeds-\(name)"; a.lifetime = .keepAlways; add(a)
    }
}
