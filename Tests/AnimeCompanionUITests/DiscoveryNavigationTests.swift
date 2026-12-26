import XCTest
import UIKit

/// The same navigation regression runs on iPhone and the 11-inch iPad Pro.
final class DiscoveryNavigationTests: XCTestCase {
    @MainActor
    func testPopularSeasonKeepsVisibleResultsPaginationAndFiltersAfterDetails() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        // A fresh simulator opens first-run setup on a plain launch. Any --ui-
        // flag skips it and opens Explore; no preview flag, so the catalog stays live.
        app.launchArguments = ["--ui-live-catalog"]
        app.launch()
        app.openExploreControl("explore-display-options")
        let options = app.navigationBars["Display options"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        reveal(app.buttons["explore-display-reset"], scrolling: app, upward: true)
        app.buttons["explore-display-reset"].tap(); app.buttons["Done"].tap()

        let category = app.buttons["explore-category-seasonal"]
        reveal(category, scrolling: app, upward: true); category.tap()
        let scroll = app.scrollViews["discovery-scroll"]
        XCTAssertTrue(app.textFields["discovery-search"].waitForExistence(timeout: 15))
        waitForTitles(in: app)

        for layout in ["List", "Grid"] {
            reveal(app.discoveryLayout, scrolling: scroll, upward: false)
            choose(layout, in: app)
            if layout == "Grid" { chooseColumns(2, in: app) }
            // Three trips in one layout and one in the other keep it under ten minutes.
            for round in (layout == "List" ? 2 : 0)..<3 {
                if round > 0 { scroll.swipeUp() }
                try openVisibleTitleAndReturn(in: app, swipeBack: round == 2)
            }
            capture("Popular-Season-\(layout)-After-Repeated-Back")
        }

        // A return must retain appended pages, not replace them with page one.
        reveal(app.discoveryLayout, scrolling: scroll, upward: false)
        chooseColumns(4, in: app)
        let marker = app.descendants(matching: .any)["discovery-pagination"].firstMatch
        if marker.exists {
            let previous = app.staticTexts["discovery-count"].label
            // The marker goes away once the season's last page has loaded.
            for _ in 0..<25 where marker.exists && !marker.isHittable { scroll.swipeUp() }
            if marker.exists { scroll.swipeUp() }
            let appended = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", previous),
                                                     object: app.staticTexts["discovery-count"])
            XCTAssertEqual(XCTWaiter.wait(for: [appended], timeout: 35), .completed)
            try openVisibleTitleAndReturn(in: app)
            capture("Popular-Season-Paginated-Return")
        }
        XCTAssertFalse(app.buttons["discovery-more"].exists)

        if XCUIApplication.isPhone {
            reveal(app.buttons["anime-filters"], scrolling: scroll, upward: false)
            app.pickAnimeFilters(["sort-rating", "genre-Action"])
            waitForTitles(in: app)
            try openVisibleTitleAndReturn(in: app)
            reveal(app.buttons["anime-filter-active-genre"], scrolling: scroll, upward: false)
            XCTAssertEqual(app.buttons["anime-filter-active-genre"].label, "Remove Action")
            XCTAssertTrue(app.staticTexts["discovery-count"].label.contains("AniList rating"))
        } else {
            reveal(app.buttons["discovery-genre"], scrolling: scroll, upward: false)
            app.buttons["discovery-genre"].tap(); app.buttons["discovery-genre-option-Action"].tap()
            waitForTitles(in: app)
            app.buttons["discovery-sort"].tap(); app.buttons["AniList rating"].tap()
            waitForTitles(in: app)
            try openVisibleTitleAndReturn(in: app)
            reveal(app.buttons["discovery-genre"], scrolling: scroll, upward: false)
            XCTAssertEqual(app.buttons["discovery-genre"].label, "Action")
            XCTAssertTrue(app.buttons["discovery-sort"].label.contains("AniList rating"))
            XCTAssertTrue(app.buttons["discovery-columns"].label.contains("4 per row"))
        }
        XCTAssertTrue(app.showsLayout("Grid"))
        // Cards narrower than 140 pt (four per row in a phone or tablet pane) leave
        // the genres to the list; the genre filter above still reads Action.
        let genre = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-genres-")).firstMatch
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).firstMatch
        if card.frame.width >= 140, !XCUIApplication.isPhone { XCTAssertTrue(genre.exists); XCTAssertTrue(genre.label.contains("Action")) }
        else { XCTAssertFalse(genre.exists) }
        capture("Popular-Season-Grid-Genres-And-Saved-Filters")
    }

    @MainActor
    private func openVisibleTitleAndReturn(in app: XCUIApplication, swipeBack: Bool = false) throws {
        let viewport = app.browseSurface.frame
        let entries = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-"))
        let visible = entries.allElementsBoundByIndex.first {
            $0.isHittable && $0.frame.midY > app.navigationBars.firstMatch.frame.maxY &&
                $0.frame.midY < viewport.maxY - 80
        }
        let selected = try XCTUnwrap(visible, "Returning to the category must leave real titles visible")
        let identifier = selected.identifier
        let count = app.staticTexts["discovery-count"].label
        selected.tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        if swipeBack && UIDevice.current.userInterfaceIdiom != .pad {
            // A percentage inset moves the start farther from the screen edge
            // on iPad. Begin at one point on both devices and use a deliberate
            // edge swipe rather than the hosted runner's near-zero fast press.
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let edge = origin.withOffset(CGVector(dx: 1, dy: app.frame.height * 0.5))
            let end = origin.withOffset(CGVector(dx: app.frame.width * 0.8, dy: app.frame.height * 0.5))
            edge.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        } else { app.returnToBrowsing() }
        XCTAssertTrue(app.navigationBars["Popular this season"].waitForExistence(timeout: 10))
        let retained = app.buttons[identifier]
        let visibleAgain = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: retained)
        XCTAssertEqual(XCTWaiter.wait(for: [visibleAgain], timeout: 10), .completed,
                       "Popping details must preserve the visible title and scroll position")
        XCTAssertEqual(app.staticTexts["discovery-count"].label, count, "Loaded pages must survive back navigation")
        XCTAssertFalse(app.staticTexts["No matching titles"].exists)
    }

    @MainActor
    private func choose(_ layout: String, in app: XCUIApplication) {
        app.chooseLayout(layout)
    }
    @MainActor
    private func chooseColumns(_ columns: Int, in app: XCUIApplication) {
        app.chooseColumns(columns)
    }
    @MainActor
    private func waitForMenuToClose(_ option: XCUIElement) {
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: option)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed,
                       "Selecting a display option must dismiss the menu so cards can be tapped")
    }
    @MainActor
    private func waitForTitles(in app: XCUIApplication) {
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).firstMatch.exists &&
                !app.staticTexts["Loading anime…"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 40), .completed)
    }
    @MainActor
    private func reveal(_ element: XCUIElement, scrolling surface: XCUIElement, upward: Bool) {
        for _ in 0..<25 {
            if element.isHittable { return }
            let target = (surface as? XCUIApplication)?.contentSurface ?? surface
            if upward { target.swipeUp() } else { target.swipeDown() }
        }
        XCTAssertTrue(element.isHittable, "Could not reveal \(element.identifier)")
    }
    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "AnimeCompanion-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
