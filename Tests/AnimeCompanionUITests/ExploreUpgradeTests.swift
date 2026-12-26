import XCTest
import UIKit

/// Exercises the new poster layout and saved filters on both native device families.
final class ExploreUpgradeTests: XCTestCase {
    @MainActor
    func testFeaturedPosterPagingOpensSeriesDetailsAndKeepsTabletRotation() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        // On a new simulator the first-launch setup would cover the tabs.
        let app = XCUIApplication(); app.launchArguments = ["-setup.lifecycle", "finished"]; app.launch()
        resetFilters(in: app)
        let cover = app.buttons["explore-picture-cover-1"]
        let picture = app.descendants(matching: .any).matching(identifier: "explore-picture").firstMatch
        if XCUIApplication.isPhone {
            // Dots under the picture instead of small covers: swipe to the next title.
            XCTAssertTrue(picture.waitForExistence(timeout: 45)); picture.swipeLeft()
        } else {
            XCTAssertTrue(cover.waitForExistence(timeout: 45))
            reveal(cover, in: app); cover.tap()
        }
        assertSecond(cover, in: app)
        let id = app.pictureID(app.anyPictureTitle)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "featured-title-\(id)").firstMatch.isHittable)
        XCTAssertTrue(app.buttons["featured-add-library-\(id)"].exists)
        capture("Featured-Poster-Portrait")
        // The picture itself opens the show, above its name and buttons.
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        XCTAssertFalse(app.buttons["Close enlarged image"].exists)
        capture("Featured-Poster-Opens-Series")
        app.returnToBrowsing()
        reveal(app.pictureTitle(id), in: app)
        app.pictureTitle(id).tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        app.returnToBrowsing()
        XCTAssertTrue(app.waitForExplore(timeout: 10))
        assertSecond(cover, in: app)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            reveal(app.pictureTitle(id), in: app)
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "featured-title-\(id)").firstMatch.isHittable)
            XCTAssertTrue(app.appTab("My Library").isHittable)
            capture("Featured-Poster-iPad-Landscape-Glass-Bar")
            XCUIDevice.shared.orientation = .portrait
        }
    }
    @MainActor
    func testDubFiltersHideCompletedPersistAndApplyToSearch() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launchArguments = ["--ui-library-preview"]; app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 40))
        app.appTab("Explore").tap()
        resetFilters(in: app)
        app.openAnimeCatalogSearch()
        XCTAssertTrue(app.textFields["discovery-search"].waitForExistence(timeout: 15))
        app.textFields["discovery-search"].tap(); app.textFields["discovery-search"].typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertTrue(app.buttons["discovery-entry-5"].waitForExistence(timeout: 15))
        if XCUIApplication.isPhone {
            // Every filter of the list is on one page.
            app.pickAnimeFilters(["dub-available", "rating-80", "completed"])
        } else {
            openFilters(in: app)
            app.buttons["dub-filter-available"].tap()
            reveal(app.buttons["dub-filter-rating"], in: app)
            app.buttons["dub-filter-rating"].tap()
            XCTAssertTrue(app.buttons["8.0 or higher"].waitForExistence(timeout: 10))
            app.buttons["8.0 or higher"].tap()
            reveal(app.switches["dub-filter-hide-completed"], in: app)
            let hideCompleted = app.switches["dub-filter-hide-completed"]
            app.flip(hideCompleted, to: "1")
            capture("Saved-Dub-Filters")
            app.buttons["Done"].tap()
        }
        let dub = app.staticTexts["explore-dub-1"]
        XCTAssertTrue(dub.waitForExistence(timeout: 40))
        let known = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "English dub available"), object: dub)
        XCTAssertEqual(XCTWaiter.wait(for: [known], timeout: 35), .completed)
        XCTAssertTrue(app.buttons["discovery-entry-1"].exists)
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["discovery-entry-5"])
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 15), .completed)
        if XCUIApplication.isPhone {
            for name in ["dub", "rating", "completed"] { XCTAssertTrue(app.buttons["anime-filter-active-" + name].exists, name) }
            XCTAssertEqual(app.buttons["anime-filters"].value as? String, "3 picked")
        } else { XCTAssertEqual(app.buttons["explore-dub-filters"].value as? String, "Dub available · 8.0+ ★ · Hide completed") }
        capture("Dub-Available-Hide-Completed-Results")
        app.chooseLayout("Grid")
        if !XCUIApplication.isPhone { XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "explore-genres-1").firstMatch.exists) }
        app.buttons["discovery-entry-1"].tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        app.returnToBrowsing()
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["discovery-entry-5"].exists)
        app.terminate(); app.launch()
        openFilters(in: app)
        XCTAssertEqual(app.buttons["dub-filter-available"].value as? String, "Selected")
        reveal(app.switches["dub-filter-hide-completed"], in: app)
        XCTAssertEqual(app.switches["dub-filter-hide-completed"].value as? String, "1")
        app.buttons["Done"].tap()
        resetFilters(in: app)
        app.openAnimeCatalogSearch()
        app.textFields["discovery-search"].tap(); app.textFields["discovery-search"].typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-5"].waitForExistence(timeout: 40))
    }
    /// The magnifier on Anime opens anime search, its title moves the
    /// same words to the other searches, and filters come and go as chips.
    @MainActor
    func testAnimeSearchFiltersPageAndSwitchToOtherSearches() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-unified-preview", "--ui-classic-explore", "--ui-tour-preview"]; app.launch()
        let explore = app.appTab("Explore")
        XCTAssertTrue(explore.waitForExistence(timeout: 30)); explore.tap()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        app.openAnimeCatalogSearch()
        let entry = app.buttons["discovery-entry-104"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20))
        // iPad keeps the layout it had, a list until covers are chosen.
        if XCUIApplication.isPhone { XCTAssertTrue(app.showsLayout("Grid")) } else { app.chooseLayout("Grid"); app.chooseColumns(4) }
        XCTAssertEqual(app.buttons["discovery-entry-106"].frame.minY, entry.frame.minY, accuracy: 3, "Three covers go across")
        XCTAssertEqual(app.buttons["anime-filters"].value as? String, "None")
        capture("Anime-Search")

        app.pickAnimeFilters(["sort-newest", "season-Winter", "format-TV"])
        XCTAssertEqual(app.buttons["anime-filters"].value as? String, "2 picked")
        XCTAssertTrue(app.staticTexts["discovery-count"].label.hasPrefix("Newest"))
        capture("Anime-Search-Filters-Picked")
        app.buttons["anime-filter-active-season"].tap()
        XCTAssertTrue(app.buttons["anime-filter-active-season"].waitForNonExistence(timeout: 10))
        XCTAssertEqual(app.buttons["anime-filters"].value as? String, "1 picked")
        app.buttons["anime-filters"].tap()
        XCTAssertTrue(app.buttons["anime-filter-format-TV"].waitForExistence(timeout: 10))
        capture("Anime-Filters-Page")
        app.buttons["anime-filters-clear"].tap(); app.buttons["anime-filters-show"].tap()
        XCTAssertTrue(app.buttons["anime-filter-active-format"].waitForNonExistence(timeout: 10))

        let field = app.textFields["discovery-search"]
        field.tap(); field.typeText("Phase\n")
        app.buttons["search-place"].tap()
        app.tapMenuItem("Manga & novels + sources")
        let reading = app.buttons["search-scope-reading"]
        XCTAssertTrue(reading.waitForExistence(timeout: 10)); XCTAssertTrue(reading.isSelected)
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "Phase", "The words come along")
        capture("Search-Moved-To-Reading")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10)); XCTAssertEqual(field.value as? String, "Phase")
    }
    @MainActor
    private func assertSecond(_ cover: XCUIElement, in app: XCUIApplication) {
        let dots = app.descendants(matching: .any).matching(identifier: "explore-picture-dots").firstMatch
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            XCUIApplication.isPhone ? dots.exists && (dots.value as? String ?? "").hasPrefix("2 of ") : cover.exists && cover.isSelected
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 20), .completed, app.debugDescription)
    }
    @MainActor
    private func openFilters(in app: XCUIApplication) {
        app.openExploreControl("explore-dub-filter-toolbar")
        XCTAssertTrue(app.navigationBars["Dub filters"].waitForExistence(timeout: 10))
    }
    @MainActor
    private func resetFilters(in app: XCUIApplication) {
        openFilters(in: app)
        reveal(app.buttons["dub-filter-reset"], in: app)
        app.buttons["dub-filter-reset"].tap()
        let reset = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Selected"), object: app.buttons["dub-filter-all"])
        XCTAssertEqual(XCTWaiter.wait(for: [reset], timeout: 10), .completed, "Reset must select All anime before leaving the sheet")
        reveal(app.switches["dub-filter-hide-completed"], in: app)
        XCTAssertEqual(app.switches["dub-filter-hide-completed"].value as? String, "0")
        app.buttons["Done"].tap()
    }
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, upward: Bool = true) {
        for _ in 0..<15 {
            if element.isHittable { return }
            if upward { app.contentSurface.swipeUp() } else { app.contentSurface.swipeDown() }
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
