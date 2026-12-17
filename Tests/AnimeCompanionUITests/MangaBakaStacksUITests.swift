import XCTest
import UIKit

/// MangaBaka Stacks in Manga Explore, and the full-screen cover on series
/// pages. Owned fixtures only (`LibraryCustomizationPreview.stacks`):
/// "Quiet harbors" (901) and "Lanterns and letters" (902) are featured;
/// "One long voyage" (903) is a spoiler stack that isn't.
final class MangaBakaStacksUITests: XCTestCase {
    /// The shelf opens a stack; the stack page lists its series, saves the
    /// stack, and the browser's Saved shelf shows it after a relaunch.
    @MainActor func testStackShelfOpensAStackAndSavingKeepsIt() {
        let app = launch()
        app.openMangaExplore()
        let card = app.buttons["stack-card-901"]
        scroll(app.scrollViews["manga-explore-scroll"], to: card, app)
        XCTAssertTrue(card.label.contains("Quiet harbors"), card.label)
        XCTAssertTrue(app.buttons["stack-card-902"].exists)
        capture("Explore-Shelf", app)

        card.tap()
        let title = app.staticTexts["stack-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(title.label, "Quiet harbors")
        for id in [73, 74, 75] {
            // Below the fold in a list, so bring each into view.
            scroll(app.scrollViews["stack-page"], to: app.buttons["stack-series-\(id)"], app)
        }
        scroll(app.scrollViews["stack-page"], to: app.buttons["stack-save"], app)
        let save = app.buttons["stack-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10)); save.tap()
        waitForLabel(save, containing: "Saved")
        capture("Stack-Page-Grid", app)

        // The list shows the curator's note and each series' place.
        scroll(app.scrollViews["stack-page"], to: app.segmentedControls["stack-series-layout"], app)
        app.chooseLayout("List", in: "stack-series-layout")
        XCTAssertTrue(app.buttons["stack-series-73"].waitForExistence(timeout: 10))
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Owned note: start here.")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10), "The first entry's note shows in the list\n" + app.debugDescription)
        capture("Stack-Page-List", app)

        // A series opens its MangaBaka page.
        let first = app.buttons["stack-series-73"]
        scroll(app.scrollViews["stack-page"], to: first, app); first.tap()
        XCTAssertTrue(app.scrollViews["mangabaka-detail-scroll"].waitForExistence(timeout: 20), app.debugDescription)
        let similar = app.buttons["mangabaka-tab-Similar"]
        if similar.waitForExistence(timeout: 5) {
            scroll(app.scrollViews["mangabaka-detail-scroll"], to: similar, app); similar.tap()
            let shelf = app.descendants(matching: .any)["series-stacks"]
            XCTAssertTrue(shelf.waitForExistence(timeout: 15), "A series page lists the stacks it's in\n" + app.debugDescription)
            XCTAssertTrue(app.buttons["series-stack-901"].exists)
            capture("Series-In-Stacks", app)
        }

        // Saved stacks stay saved.
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }
        app.launch()
        app.openMangaExplore()
        let seeAll = app.buttons["explore-stacks-see-all"]
        scroll(app.scrollViews["manga-explore-scroll"], to: seeAll, app); seeAll.tap()
        let shelves = app.segmentedControls["stacks-shelf-picker"]
        XCTAssertTrue(shelves.waitForExistence(timeout: 15), app.debugDescription)
        shelves.buttons["Saved"].tap()
        XCTAssertTrue(app.buttons["stack-card-901"].waitForExistence(timeout: 10), "The saved stack is listed\n" + app.debugDescription)
        XCTAssertFalse(app.buttons["stack-card-902"].exists)
        XCTAssertEqual(app.staticTexts["stacks-count"].label, "1 saved stack")
        capture("Browser-Saved", app)
    }

    /// The browser uses the shared layout control: Grid with a titles-per-row
    /// button, or List without it, remembered after a relaunch.
    @MainActor func testStackBrowserSwitchesShelvesAndLayouts() {
        let app = launch()
        app.openMangaExplore()
        let seeAll = app.buttons["explore-stacks-see-all"]
        scroll(app.scrollViews["manga-explore-scroll"], to: seeAll, app); seeAll.tap()
        let shelves = app.segmentedControls["stacks-shelf-picker"]
        XCTAssertTrue(shelves.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.buttons["stack-card-901"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertFalse(app.buttons["stack-card-903"].exists, "Featured leaves out stacks that aren't featured")

        app.chooseLayout("Grid", in: "stacks-layout")
        XCTAssertTrue(app.buttons["stacks-columns"].waitForExistence(timeout: 5))
        app.chooseColumns(2, in: "stacks-columns")
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stack-card-'")).allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(cards.count, 2)
        XCTAssertEqual(cards[0].frame.width, cards[1].frame.width, accuracy: 1, "Stack cards share one width")
        XCTAssertEqual(cards[0].frame.height, cards[1].frame.height, accuracy: 1, "Stack cards share one height")
        capture("Browser-Grid", app)

        app.chooseLayout("List", in: "stacks-layout")
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["stacks-columns"])
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed, "Titles per row is only for the grid")
        shelves.buttons["Trending"].tap()
        XCTAssertTrue(app.buttons["stack-card-903"].waitForExistence(timeout: 15), "Trending lists every stack\n" + app.debugDescription)
        capture("Browser-Trending-List", app)

        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }
        app.launch()
        app.openMangaExplore()
        scroll(app.scrollViews["manga-explore-scroll"], to: seeAll, app); seeAll.tap()
        XCTAssertTrue(app.segmentedControls["stacks-layout"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.showsLayout("List", in: "stacks-layout"), "The layout is remembered")
    }

    /// Without a connection the shelf says so and offers a retry, and Explore still works.
    @MainActor func testStacksFailureIsQuietAndRetryable() {
        let app = launch(extra: ["--ui-stacks-failure"])
        app.openMangaExplore()
        // Explore names each row "explore-row-…", which takes the shelf's own name.
        let shelf = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", ["explore-stacks", "explore-row-catalog.stacks"])).firstMatch
        scroll(app.scrollViews["manga-explore-scroll"], to: app.buttons["explore-stacks-see-all"], app)
        XCTAssertTrue(shelf.exists)
        XCTAssertFalse(app.buttons["stack-card-901"].exists)
        XCTAssertTrue(shelf.buttons["Try again"].waitForExistence(timeout: 15), "The shelf offers a retry\n" + app.debugDescription)
        capture("Shelf-Failure", app)
    }

    /// A saved series' MangaBaka page and its source page both open the cover full screen.
    @MainActor func testSeriesCoversOpenFullScreen() {
        let app = launch()
        app.openSavedSeries()
        let harbor = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'manga-saved-title-' AND label BEGINSWITH %@", "The Glass Harbor")).firstMatch
        XCTAssertTrue(harbor.waitForExistence(timeout: 20), app.debugDescription); harbor.tap()
        let cover = app.buttons["mangabaka-series-cover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 20), app.debugDescription); cover.tap()
        let close = app.buttons["Close enlarged image"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), app.debugDescription)
        let position = app.staticTexts["expanded-image-position"]
        if position.exists { XCTAssertTrue(position.label.hasPrefix("1 of"), position.label) }
        capture("MangaBaka-Cover", app)
        close.tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 10), "Closing returns to the same series page")

        let options = app.buttons["manga-linked-source-options"]
        app.revealInContent(options); options.tap()
        let open = app.buttons["Open Glass House page"]
        XCTAssertTrue(open.waitForExistence(timeout: 10)); open.tap()
        XCTAssertTrue(app.staticTexts["manga-detail-title"].waitForExistence(timeout: 20), app.debugDescription)
        let sourceCover = app.buttons["manga-series-cover"]
        XCTAssertTrue(sourceCover.waitForExistence(timeout: 10), app.debugDescription)
        if sourceCover.isEnabled {
            sourceCover.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 10), app.debugDescription)
            capture("Source-Cover", app)
            close.tap()
            XCTAssertTrue(app.staticTexts["manga-detail-title"].waitForExistence(timeout: 10))
        }
    }

    // MARK: Helpers

    @MainActor private func launch(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview",
                               "--ui-unified-preview", "--ui-webtoon-preview", "--ui-tracking-preview",
                               "--ui-webtoon-session", UUID().uuidString,
                               // Classic Explore, where Manga Explore has its own shelves.
                               "--ui-classic-explore"] + extra
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 25), app.debugDescription)
        return app
    }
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
    @MainActor private func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval = 10) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed,
                       "Expected “\(text)” in “\(element.exists ? element.label : "missing element")”")
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Stacks-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
