import XCTest
import UIKit

/// Uses public metadata and local preview progress, never account writes.
final class ExplorePresentationUITests: XCTestCase {
    @MainActor
    func testFeaturedAndShelfCardsAreCompactWithoutEpisodeSchedules() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchPreview()
        let featuredDub = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "featured-dub-")).firstMatch
        XCTAssertTrue(featuredDub.waitForExistence(timeout: 40))
        reveal(featuredDub, in: app)
        let id = String(featuredDub.identifier.dropFirst("featured-dub-".count))
        XCTAssertTrue(app.staticTexts["featured-title-\(id)"].exists)
        XCTAssertTrue(app.staticTexts["featured-library-\(id)"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "featured-genres-\(id)").firstMatch.exists)
        assertNoEpisodeSchedules(in: app)
        capture("Explore-Simple-Featured")

        let shelfDub = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-dub-")).firstMatch
        reveal(shelfDub, in: app)
        let shelfID = String(shelfDub.identifier.dropFirst("explore-dub-".count))
        XCTAssertTrue(app.staticTexts["explore-library-\(shelfID)"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "explore-genres-\(shelfID)").firstMatch.exists)
        XCTAssertFalse(shelfDub.label.contains("episodes not listed"))
        XCTAssertFalse(shelfDub.label.contains(" released"))
        assertNoEpisodeSchedules(in: app)
        capture("Explore-Simple-Shelves")
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            reveal(shelfDub, in: app)
            XCTAssertTrue(app.appTab("Explore").isHittable)
            assertNoEpisodeSchedules(in: app)
            capture("Explore-Simple-Shelves-iPad-Landscape")
            XCUIDevice.shared.orientation = .portrait
        }
    }

    @MainActor
    func testListAndGridRetainStatusDubGenresAndOnlyMarkAiringTitles() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchPreview()
        // The header search now opens the all-catalog search. Trending's See all
        // (from Top 10 or its shelf) opens the season-free list this test checks.
        let seeAll = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["explore-category-topTen", "explore-category-trending"])).firstMatch
        reveal(seeAll, in: app)
        seeAll.tap()
        let search = app.textFields["discovery-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        selectList(in: app)
        search.tap(); search.typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 40))
        let dub = app.staticTexts["explore-dub-1"]
        let available = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "English dub available"), object: dub)
        XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: 35), .completed)
        XCTAssertEqual(app.staticTexts["explore-library-1"].label, "Watching")
        XCTAssertEqual(app.staticTexts["explore-library-5"].label, "Completed")
        XCTAssertFalse(app.descendants(matching: .any)["explore-airing-1"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["explore-airing-5"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "explore-genres-1").firstMatch.label.contains("Sci-Fi"))
        assertNoEpisodeSchedules(in: app)
        capture("Explore-Simple-Tracked-List")

        app.buttons["discovery-entry-1"].tap()
        // The full dub count lives on the series' English dub page, linked from
        // More Info (the series page opens on Episodes).
        let moreInfo = app.buttons["More Info"]
        if moreInfo.waitForExistence(timeout: 35) { reveal(moreInfo, in: app); moreInfo.tap() }
        let dubLink = app.buttons["detail-episodes-dubbed"]
        // On iPad the episode facts sit below the fold and appear once scrolled to.
        _ = dubLink.waitForExistence(timeout: 5)
        reveal(dubLink, in: app); dubLink.tap()
        let detailedDub = app.staticTexts["detail-dub-count"]
        XCTAssertTrue(detailedDub.waitForExistence(timeout: 35))
        let fullCount = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "26/26"), object: detailedDub)
        XCTAssertEqual(XCTWaiter.wait(for: [fullCount], timeout: 35), .completed, "Details must retain the full dub count")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(dubLink.waitForExistence(timeout: 15))
        app.returnToBrowsing()
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        app.buttons["Clear category search"].tap()
        // On iPhone the status chip sits past the screen edge of the chip row.
        let status = app.buttons["discovery-status"]
        revealChip(status, in: app); status.tap()
        app.buttons["Releasing"].tap()
        let dot = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-airing-")).firstMatch
        XCTAssertTrue(dot.waitForExistence(timeout: 40))
        reveal(dot, in: app)
        let id = String(dot.identifier.dropFirst("explore-airing-".count))
        XCTAssertEqual(dot.label, "Currently airing")
        XCTAssertEqual(app.staticTexts["explore-library-\(id)"].label, "Not on list")
        XCTAssertTrue(app.descendants(matching: .any)["explore-rating-\(id)"].exists)
        assertNoEpisodeSchedules(in: app)
        capture("Explore-Simple-Airing-List")

        reveal(app.buttons["discovery-layout"], in: app, upward: false)
        app.buttons["discovery-layout"].tap(); app.buttons["discovery-layout-option-grid"].tap()
        app.buttons["discovery-columns"].tap(); app.buttons["discovery-column-option-2"].tap()
        let gridDot = app.descendants(matching: .any)["explore-airing-\(id)"]
        XCTAssertTrue(gridDot.waitForExistence(timeout: 15))
        reveal(gridDot, in: app)
        XCTAssertEqual(gridDot.label, "Currently airing")
        XCTAssertTrue(app.staticTexts["explore-library-\(id)"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "explore-genres-\(id)").firstMatch.exists)
        assertNoEpisodeSchedules(in: app)
        capture("Explore-Simple-Airing-Grid")
        reveal(app.buttons["discovery-layout"], in: app, upward: false)
        selectList(in: app)
    }

    /// Explore's own header opens the dub filters; the shelves then say which
    /// filter is on, and one tap clears it. Shelf posters carry the same
    /// rating badges as My Library.
    @MainActor
    func testExploreHeaderDubFilterShowsWhatIsActiveAndClears() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchPreview()
        let header = app.buttons["explore-dub-filter-toolbar"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertEqual(header.value as? String, "All anime")
        XCTAssertFalse(app.buttons["explore-active-dub-filters"].exists)
        let rating = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-rating-")).firstMatch
        XCTAssertTrue(rating.waitForExistence(timeout: 40), "Explore shelves show AniList ratings on their posters")

        header.tap()
        XCTAssertTrue(app.buttons["dub-filter-available"].waitForExistence(timeout: 10))
        app.buttons["dub-filter-available"].tap()
        app.buttons["Done"].tap()
        let active = app.buttons["explore-active-dub-filters"]
        XCTAssertTrue(active.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(active.label.contains("Dub available"), active.label)
        XCTAssertEqual(header.value as? String, "Dub available")
        capture("Explore-Dub-Filter-Active")

        app.buttons["explore-clear-dub-filters"].tap()
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: active)
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 10), .completed)
        XCTAssertEqual(header.value as? String, "All anime")
    }

    @MainActor private func launchPreview() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-library-preview", "--ui-reset-content-preferences"]
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 40))
        app.appTab("Explore").tap()
        app.openExploreControl("explore-dub-filter-toolbar")
        XCTAssertTrue(app.buttons["dub-filter-reset"].waitForExistence(timeout: 10))
        app.buttons["dub-filter-reset"].tap()
        let reset = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Selected"), object: app.buttons["dub-filter-all"])
        XCTAssertEqual(XCTWaiter.wait(for: [reset], timeout: 10), .completed)
        app.buttons["Done"].tap()
        return app
    }
    @MainActor private func selectList(in app: XCUIApplication) {
        if app.buttons["discovery-layout"].label.contains("Grid") {
            app.buttons["discovery-layout"].tap(); app.buttons["discovery-layout-option-list"].tap()
        }
    }
    @MainActor private func assertNoEpisodeSchedules(in app: XCUIApplication) {
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-next-")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "(?i)(Next sub|Next dub|Dub estimate|Dub delayed) ·.*")).firstMatch.exists)
    }
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, upward: Bool = true) {
        let scroll = app.contentSurface
        for _ in 0..<24 {
            let bounds = scroll.frame
            // Explore hides its navigation bar; its floating header is about 60 pt tall.
            let bar = app.navigationBars.firstMatch
            let top = bar.exists ? bar.frame.maxY : bounds.minY + 60
            if element.isHittable, element.frame.midY > max(bounds.minY, top) + 20,
               element.frame.midY < bounds.maxY - 65 { return }
            let backwards = element.exists && element.frame.height > 0 ? element.frame.midY < bounds.midY : !upward
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? 0.35 : 0.75))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? 0.70 : 0.40))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTAssertTrue(element.isHittable, "Could not reveal \(element.identifier)")
    }
    /// Scrolls the horizontal filter chips until `chip` can be tapped.
    @MainActor private func revealChip(_ chip: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        // Off screen, asking isHittable fails the test, so compare frames instead.
        func onScreen() -> Bool { chip.frame.minX >= app.frame.minX && chip.frame.maxX <= app.frame.maxX }
        for _ in 0..<4 where !onScreen() {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let y = chip.frame.midY, width = app.frame.width
            origin.withOffset(CGVector(dx: width * 0.8, dy: y))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: width * 0.25, dy: y)))
        }
        XCTAssertTrue(onScreen(), "Could not reveal \(chip.identifier)")
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "AnimeCompanion-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
