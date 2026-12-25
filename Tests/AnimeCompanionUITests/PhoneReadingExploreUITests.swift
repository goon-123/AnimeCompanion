import XCTest

/// iPhone's Manga page in Explore: the whole cover on top, the genre tiles, and
/// the short end of the page.
final class PhoneReadingExploreUITests: XCTestCase {
    @MainActor func testCoverGenresSettingsAndCreditsOpen() throws {
        guard XCUIApplication.isPhone else { throw XCTSkip("iPad keeps its own page") }
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-classic-explore",
                               "--ui-redesign-preview", "--ui-news-preview", "--ui-webtoon-preview", "--ui-tracking-preview", "--ui-tour-preview", "--ui-redesign-dark"]
        app.launch()
        app.openMangaExplore()

        let read = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reading-featured-details-'")).firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.frame.contains(read.frame), "The buttons under the cover fit on the screen: \(read.frame)")
        // The cover itself, halfway between the page's header and the title.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)).tap()
        XCTAssertTrue(read.waitForNonExistence(timeout: 15), "A tap on the cover opens the series\n" + app.debugDescription)
        app.returnToBrowsing()
        app.openMangaExplore()

        let all = app.buttons["explore-all-tags"]
        app.revealInContent(all)
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'explore-reading-genre-'")).firstMatch
        app.revealInContent(tile)
        XCTAssertLessThan(tile.frame.width, app.frame.width / 2, "Two tiles stand side by side")
        tile.tap()
        XCTAssertTrue(all.waitForNonExistence(timeout: 15), app.debugDescription)
        app.returnToBrowsing()
        app.openMangaExplore()

        let credits = app.buttons["explore-credits"]
        app.revealInContent(credits)
        XCTAssertTrue(app.buttons["explore-customize-page"].exists, app.debugDescription)
        XCTAssertTrue(app.buttons["mangabaka-content-settings"].exists, app.debugDescription)
        credits.tap()
        let done = app.buttons["explore-credits-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), app.debugDescription)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 15), app.debugDescription)
    }
}
