import XCTest
import UIKit

/// Exercises the new poster layout and saved filters on both native device families.
final class ExploreUpgradeTests: XCTestCase {
    @MainActor
    func testFeaturedPosterPagingOpensSeriesDetailsAndKeepsTabletRotation() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launch()
        resetFilters(in: app)
        let cover = app.buttons["explore-picture-cover-1"]
        XCTAssertTrue(cover.waitForExistence(timeout: 45))
        reveal(cover, in: app); cover.tap()
        assertSelected(cover)
        let details = try XCTUnwrap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "featured-details-")).allElementsBoundByIndex.first { $0.isHittable })
        let id = String(details.identifier.dropFirst("featured-details-".count))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "featured-title-\(id)").firstMatch.isHittable)
        XCTAssertTrue(app.buttons["featured-add-library-\(id)"].exists)
        capture("Featured-Poster-Portrait")
        // The picture itself opens the show, above its name and buttons.
        app.descendants(matching: .any).matching(identifier: "explore-picture").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        XCTAssertFalse(app.buttons["Close enlarged image"].exists)
        capture("Featured-Poster-Opens-Series")
        app.returnToBrowsing()
        reveal(app.buttons["featured-details-\(id)"], in: app)
        app.buttons["featured-details-\(id)"].tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        app.returnToBrowsing()
        XCTAssertTrue(app.waitForExplore(timeout: 10))
        assertSelected(cover)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            reveal(app.buttons["featured-details-\(id)"], in: app)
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
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.buttons["discovery-entry-5"].waitForExistence(timeout: 15))
        openFilters(in: app)
        app.buttons["dub-filter-available"].tap()
        reveal(app.buttons["dub-filter-rating"], in: app)
        app.buttons["dub-filter-rating"].tap()
        XCTAssertTrue(app.buttons["8.0 or higher"].waitForExistence(timeout: 10))
        app.buttons["8.0 or higher"].tap()
        reveal(app.switches["dub-filter-hide-completed"], in: app)
        let hideCompleted = app.switches["dub-filter-hide-completed"]
        // SwiftUI exposes the whole labelled row as a Switch on iOS 26.
        // Tap its actual trailing thumb and verify the selected state.
        hideCompleted.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        // A wide iPad row can report a frame past the thumb.
        let thumb = hideCompleted.switches.firstMatch
        if hideCompleted.value as? String != "1", thumb.exists { thumb.tap() }
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: hideCompleted)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        capture("Saved-Dub-Filters")
        app.buttons["Done"].tap()
        let dub = app.staticTexts["explore-dub-1"]
        XCTAssertTrue(dub.waitForExistence(timeout: 40))
        let known = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "English dub available"), object: dub)
        XCTAssertEqual(XCTWaiter.wait(for: [known], timeout: 35), .completed)
        XCTAssertTrue(app.buttons["discovery-entry-1"].exists)
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["discovery-entry-5"])
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 15), .completed)
        XCTAssertEqual(app.buttons["explore-dub-filters"].value as? String, "Dub available · 8.0+ ★ · Hide completed")
        capture("Dub-Available-Hide-Completed-Results")
        app.chooseLayout("Grid")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "explore-genres-1").firstMatch.exists)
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
    @MainActor
    private func assertSelected(_ cover: XCUIElement) {
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND selected == true"), object: cover)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 10), .completed, XCUIApplication().debugDescription)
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
