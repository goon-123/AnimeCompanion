import XCTest
import UIKit

final class IPadLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        // The app is portrait-only on iPhone; CI runs this class on iPad.
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layouts")
    }
    @MainActor
    func testLibraryPosterGrowthGridDensityAndPersistenceWithoutRemovedShelves() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-library-preview", "--ui-layout-preview"]
        XCUIDevice.shared.orientation = .portrait; app.launch()
        selectTab("My Library", in: app)
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 40))
        openDisplay("library", in: app)
        reveal(app.buttons["library-display-reset"], in: app)
        app.buttons["library-display-reset"].tap(); app.buttons["Done"].tap()
        app.chooseLibraryLayout("List")
        let initialHeight = app.buttons["library-entry-1"].frame.height

        openDisplay("library", in: app)
        let listSize = app.sliders["library-list-size"]
        XCTAssertTrue(listSize.isHittable)
        setSlider(listSize, position: 1, bounds: 60...240, accepting: 210...240)
        let savedList = listSize.value as? String
        XCTAssertFalse(app.sliders["library-coming-size"].exists)
        capture("Library-Display-Options")
        app.buttons["Done"].tap()
        if app.scrollViews["library-scroll"].frame.width >= 660 {
            XCTAssertGreaterThan(app.buttons["library-entry-1"].frame.height, initialHeight + 50,
                                 "Increasing list poster width must visibly grow an unconstrained row")
        } else {
            XCTAssertTrue(app.staticTexts["library-list-size-constrained"].exists)
            XCTAssertGreaterThanOrEqual(app.buttons["library-entry-1"].frame.height, initialHeight)
            XCTAssertLessThanOrEqual(app.buttons["library-entry-1"].frame.maxX, app.scrollViews["library-scroll"].frame.maxX)
        }
        capture("Library-Large-List-Portrait")
        XCTAssertFalse(app.buttons["library-coming-up"].exists)
        XCTAssertFalse(app.staticTexts["Continue Watching"].exists)

        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "library-genres-1").firstMatch.label.contains("Sci-Fi"))

        app.chooseLibraryLayout("Grid")
        app.chooseLibraryColumns(3)
        let entries = [1, 199, 205].map { app.buttons["library-entry-\($0)"] }
        XCTAssertTrue(entries.allSatisfy { $0.exists })
        // The first cover stands twice as large, with the next two one above the other beside it.
        let ordered = entries.sorted { $0.frame.width > $1.frame.width }
        XCTAssertGreaterThan(ordered[0].frame.width, ordered[1].frame.width * 1.8)
        XCTAssertEqual(ordered[1].frame.width, ordered[2].frame.width, accuracy: 2)
        XCTAssertEqual(ordered[1].frame.minX, ordered[2].frame.minX, accuracy: 2)
        for small in ordered.dropFirst() { XCTAssertGreaterThanOrEqual(small.frame.minX, ordered[0].frame.maxX - 1) }
        XCTAssertFalse(ordered[1].frame.insetBy(dx: 1, dy: 1).intersects(ordered[2].frame))
        capture("Library-Three-Columns-Portrait")
        rotate(.landscapeLeft, in: app)
        for entry in entries {
            XCTAssertGreaterThanOrEqual(entry.frame.minX, 0)
            XCTAssertLessThanOrEqual(entry.frame.maxX, app.frame.width)
        }
        capture("Library-Three-Columns-Landscape")
        app.terminate(); app.launch()
        selectTab("My Library", in: app)
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 40))
        app.assertLibraryLayout("Grid")
        app.assertLibraryColumns(3)
        openDisplay("library", in: app)
        XCTAssertEqual(app.sliders["library-list-size"].value as? String, savedList)
        XCTAssertFalse(app.sliders["library-coming-size"].exists)
        app.buttons["Done"].tap()
        app.chooseLibraryLayout("List")
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testExploreShelfListAndGridSizesRotateAndRemainIndependent() throws {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--ui-library-preview"]
        XCUIDevice.shared.orientation = .portrait; app.launch()
        selectTab("My Library", in: app)
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 40))
        openDisplay("library", in: app)
        let originalLibrarySize = app.sliders["library-list-size"].value as? String
        app.buttons["Done"].tap(); selectTab("Explore", in: app)
        waitForLoading("Finding your season…", in: app)
        let shelf = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-shelf-entry-")).firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 35))
        openDisplay("explore", in: app)
        reveal(app.buttons["explore-display-reset"], in: app)
        app.buttons["explore-display-reset"].tap(); app.buttons["Done"].tap()
        reveal(shelf, in: app)
        let originalShelfWidth = shelf.frame.width
        openDisplay("explore", in: app)
        let shelfSize = app.sliders["explore-shelf-size"]
        reveal(shelfSize, in: app)
        setSlider(shelfSize, position: 1, bounds: 100...360, accepting: 320...360)
        let savedShelf = shelfSize.value as? String
        let selectedShelfWidth = CGFloat(sliderPoints(shelfSize))
        capture("Explore-Shelf-Size-Control")
        app.buttons["Done"].tap()
        reveal(shelf, in: app)
        let expectedShelfWidth = min(selectedShelfWidth, app.scrollViews["explore-scroll"].frame.width * 0.85)
        let enlargedShelf = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(shelf.frame.width - expectedShelfWidth) <= 3 && shelf.frame.width >= originalShelfWidth
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [enlargedShelf], timeout: 10), .completed,
                       "The visible shelf must grow after the display sheet finishes dismissing")
        capture("Explore-Large-Shelves-Portrait")

        app.revealInContent(app.buttons["explore-category-topTen"]); app.buttons["explore-category-topTen"].tap()
        XCTAssertTrue(app.textFields["discovery-search"].waitForExistence(timeout: 15))
        app.chooseLayout("List")
        waitForLoading("Loading anime…", in: app)
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 35))
        let initialListHeight = entry.frame.height
        openDisplay("explore", in: app)
        setSlider(app.sliders["explore-list-size"], position: 1, bounds: 60...240, accepting: 220...240)
        capture("Explore-List-Size-Control")
        app.buttons["Done"].tap()
        if app.scrollViews["discovery-scroll"].frame.width >= 680 {
            XCTAssertGreaterThan(entry.frame.height, initialListHeight + 60)
        } else {
            XCTAssertTrue(app.staticTexts["explore-list-size-constrained"].exists)
            XCTAssertGreaterThanOrEqual(entry.frame.height, initialListHeight)
        }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-dub-")).firstMatch.exists)
        capture("Explore-Large-List-Portrait")

        app.chooseLayout("Grid")
        chooseRows(2, button: "discovery-columns", in: app)
        let twoColumnWidth = entry.frame.width
        chooseRows(3, button: "discovery-columns", in: app)
        XCTAssertGreaterThan(twoColumnWidth, entry.frame.width + 15)
        // Cards 140 pt or wider show the genres; three per row on a phone is narrower.
        let genres = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-genres-")).firstMatch
        if entry.frame.width >= 140 {
            XCTAssertTrue(genres.exists)
            XCTAssertTrue(genres.label.hasPrefix("Genres: "))
        } else {
            XCTAssertFalse(genres.exists, "Narrow cards leave the genres to the list")
        }
        capture("Explore-Three-Columns-Portrait")
        rotate(.landscapeLeft, in: app)
        capture("Explore-Three-Columns-Landscape")
        chooseRows(8, button: "discovery-columns", in: app)
        capture("Explore-Eight-Columns-Landscape")
        let pane = app.scrollViews["discovery-scroll"].frame
        let fitting = min(8, max(1, Int(floor((pane.width - 32 + 14) / 78))))
        XCTAssertTrue(app.buttons["discovery-columns"].label.contains("8 per row"), "Resizing must retain the saved density")
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).allElementsBoundByIndex
        let firstRow = tiles.filter { abs($0.frame.minY - tiles[0].frame.minY) < 3 }
        XCTAssertEqual(firstRow.count, fitting)
        for tile in firstRow {
            XCTAssertEqual(tile.frame.width, firstRow[0].frame.width, accuracy: 1, "Every card in a row has the same width")
            XCTAssertEqual(tile.frame.height, firstRow[0].frame.height, accuracy: 1, "Every card in a row has the same height")
            XCTAssertGreaterThanOrEqual(tile.frame.minX, pane.minX)
            XCTAssertLessThanOrEqual(tile.frame.maxX, pane.maxX)
        }
        chooseRows(3, button: "discovery-columns", in: app)
        app.terminate(); app.launch()
        openDisplay("explore", in: app)
        reveal(app.sliders["explore-shelf-size"], in: app)
        XCTAssertEqual(app.sliders["explore-shelf-size"].value as? String, savedShelf)
        app.buttons["Done"].tap(); selectTab("My Library", in: app)
        openDisplay("library", in: app)
        XCTAssertEqual(app.sliders["library-list-size"].value as? String, originalLibrarySize)
        app.buttons["Done"].tap()
        selectTab("Explore", in: app)
        app.revealInContent(app.buttons["explore-category-topTen"]); app.buttons["explore-category-topTen"].tap()
        XCTAssertTrue(app.textFields["discovery-search"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.showsLayout("Grid"))
        XCTAssertTrue(app.buttons["discovery-columns"].label.contains("3 per row"))
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testAllTabsDetailAndFullScreenArtworkInBothOrientations() throws {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--ui-library-preview"]
        XCUIDevice.shared.orientation = .portrait; app.launch()
        rotate(.landscapeLeft, in: app)
        for title in ["Explore", "Schedule", "News", "My Library"] {
            selectTab(title, in: app)
            if title == "Explore" { XCTAssertTrue(app.waitForExplore(timeout: 15)) }
            else if title == "My Library" { XCTAssertTrue(app.buttons["library-section"].waitForExistence(timeout: 15)) }
            else { XCTAssertTrue(app.navigationBars[title == "News" ? "Anime News" : "Weekly schedule"].waitForExistence(timeout: 15)) }
            if title == "Explore" { waitForLoading("Finding your season…", in: app) }
            if title == "Schedule" { waitForLoading("Loading releases…", in: app) }
            if title == "News" { waitForLoading("Loading headlines…", in: app) }
            capture("\(title)-Landscape")
        }
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 40))
        let search = app.openLibrarySearch()
        search.tap(); search.typeText("Cowboy\n")
        app.buttons["library-entry-1"].tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        capture("Detail-Landscape")
        app.enlargeCover()
        capture("Expanded-Artwork-Landscape")
        rotate(.portrait, in: app)
        XCTAssertTrue(app.buttons["Close enlarged image"].isHittable)
        capture("Expanded-Artwork-Portrait")
        app.buttons["Close enlarged image"].tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].isHittable)
        capture("Detail-Portrait")
        // The dub schedule opens from the dubbed count in More Info.
        app.openAnimeInfo()
        let dubSchedule = app.buttons["detail-episodes-dubbed"]
        app.revealInContent(dubSchedule); dubSchedule.tap()
        XCTAssertTrue(app.navigationBars["English dub"].waitForExistence(timeout: 10))
        capture("Detail-Dub-Schedule-Portrait")
    }

    @MainActor
    private func selectTab(_ title: String, in app: XCUIApplication) {
        // iPadOS can put the native tab bar at the top instead of the bottom.
        let tab = app.appTab(title).firstMatch
        if tab.waitForExistence(timeout: 10) { tab.tap() }
        else {
            let button = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10)); button.tap()
        }
    }
    @MainActor
    private func openDisplay(_ scope: String, in app: XCUIApplication) {
        if scope == "explore" { app.openExploreControl("explore-display-options") }
        else {
            // My Library keeps Display options with its other controls.
            app.revealLibraryControl("library-display-options").tap()
        }
        XCTAssertTrue(app.navigationBars["Display options"].waitForExistence(timeout: 10))
    }
    @MainActor
    private func chooseRows(_ count: Int, button: String, in app: XCUIApplication) {
        app.buttons[button].tap()
        let option = app.buttons["discovery-column-option-\(count)"]
        XCTAssertTrue(option.waitForExistence(timeout: 10)); option.tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: option)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)
        XCTAssertTrue(app.buttons[button].label.contains("\(count) per row"))
    }
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if element.isHittable { return }
            app.contentSurface.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
    @MainActor
    private func setSlider(_ slider: XCUIElement, position: CGFloat,
                           bounds: ClosedRange<Double>, accepting range: ClosedRange<Double>) {
        // The accessibility value is expressed in points, not a percentage.
        // Drag the visible thumb from its actual value rather than relying on
        // XCTest's percentage-based slider adjustment to interpret that label.
        XCTAssertTrue(slider.isHittable)
        for _ in 0..<3 {
            let normalized = min(1, max(0, (sliderPoints(slider) - bounds.lowerBound) /
                                      (bounds.upperBound - bounds.lowerBound)))
            let travel = max(1, slider.frame.width - 28)
            let origin = slider.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: 14 + travel * CGFloat(normalized),
                                                   dy: slider.frame.height / 2))
            let end = origin.withOffset(CGVector(dx: 14 + travel * position,
                                                 dy: slider.frame.height / 2))
            start.press(forDuration: 0.1, thenDragTo: end)
            if range.contains(sliderPoints(slider)) { break }
        }
        // A drag that starts beside the thumb scrolls the form instead.
        if !range.contains(sliderPoints(slider)) { slider.adjust(toNormalizedSliderPosition: position) }
        XCTAssertTrue(range.contains(sliderPoints(slider)),
                      "\(slider.identifier) selected \(sliderPoints(slider)) points; expected \(range)\n" + XCUIApplication().debugDescription)
    }
    @MainActor
    private func sliderPoints(_ slider: XCUIElement) -> Double {
        guard let value = slider.value as? String,
              let number = value.split(separator: " ").first,
              let points = Double(number) else { return -1 }
        return points
    }
    @MainActor
    private func rotate(_ orientation: UIDeviceOrientation, in app: XCUIApplication) {
        XCUIDevice.shared.orientation = orientation
        let predicate = NSPredicate { _, _ in
            orientation.isLandscape ? app.frame.width > app.frame.height : app.frame.height > app.frame.width
        }
        let resized = XCTNSPredicateExpectation(predicate: predicate, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [resized], timeout: 15), .completed, "iPad must rotate natively, not stay in an iPhone-size window")
    }
    @MainActor
    private func waitForLoading(_ label: String, in app: XCUIApplication) {
        let indicator = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 45), .completed)
    }
    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "AnimeCompanion-iPad-\(name.replacingOccurrences(of: " ", with: "-"))"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
