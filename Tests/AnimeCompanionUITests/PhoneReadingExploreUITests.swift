import XCTest

/// iPhone's Explore: the tiles on top of both pages, the rows of Manga &
/// Novels, feeds inside For you, and the short end of the page.
final class PhoneReadingExploreUITests: XCTestCase {
    @MainActor private func launch() throws -> XCUIApplication {
        guard XCUIApplication.isPhone else { throw XCTSkip("iPad keeps its own page") }
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-classic-explore",
                               "--ui-redesign-preview", "--ui-news-preview", "--ui-webtoon-preview", "--ui-tracking-preview", "--ui-tour-preview", "--ui-redesign-dark",
                               "--ui-fresh-feeds-and-chapters"]
        app.launch()
        return app
    }
    @MainActor func testKindsRowsGenresSettingsAndCreditsOpen() throws {
        let app = try launch()
        app.openExploreMedia(written: false)
        let movies = app.buttons["explore-kind-movie"], shows = app.buttons["explore-kind-tv"]
        XCTAssertTrue(movies.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertEqual(movies.frame.minY, shows.frame.minY, accuracy: 1, "Two tiles stand side by side")
        XCTAssertFalse(app.buttons["explore-media-all"].exists)
        capture("Anime", app)
        movies.tap()
        XCTAssertTrue(app.navigationBars["Movies"].waitForExistence(timeout: 15), app.debugDescription)
        app.returnToBrowsing()

        app.openMangaExplore()
        let manga = app.buttons["explore-format-manga"]
        XCTAssertTrue(manga.waitForExistence(timeout: 30), app.debugDescription)
        for format in ["novel", "manhwa", "manhua", "oel", "other"] { XCTAssertTrue(app.buttons["explore-format-" + format].exists, format) }
        capture("Reading", app)
        manga.tap()
        XCTAssertTrue(manga.waitForNonExistence(timeout: 15), app.debugDescription)
        app.returnToBrowsing()
        app.openMangaExplore()

        app.revealInContent(app.buttons["explore-reading-sources"])
        capture("Sources", app)
        // MangaBaka's lists are tabs over one set of covers.
        let trending = app.buttons["explore-list-trending"], popular = app.buttons["explore-list-popular"]
        app.revealInContent(trending)
        XCTAssertTrue(trending.isSelected)
        popular.tap()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: popular)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 10), .completed, app.debugDescription)
        let link = app.buttons["explore-list-link"]
        app.revealInContent(link)
        XCTAssertEqual(link.label, "See all popular titles")
        capture("Lists", app)
        let all = app.buttons["explore-all-tags"]
        app.revealInContent(all)
        let genre = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'explore-reading-genre-'")).firstMatch
        app.revealInContent(genre); genre.tap()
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
    /// A feed made with + is chosen in For you, and holding it removes it again.
    @MainActor func testAFeedIsMadeChosenAndDeletedInsideForYou() throws {
        let app = try launch()
        app.openMangaExplore()
        let new = app.buttons["explore-new-feed"]
        app.revealInContent(new); new.tap()
        let create = app.buttons["discovery-feed-save"]
        XCTAssertTrue(create.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(create.label, "Create")
        let genre = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'discovery-feed-genre-'")).firstMatch
        XCTAssertTrue(genre.waitForExistence(timeout: 20), app.debugDescription)
        let name = genre.label
        genre.tap()
        let picked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: genre)
        XCTAssertEqual(XCTWaiter.wait(for: [picked], timeout: 10), .completed)
        let preview = app.descendants(matching: .any).matching(identifier: "discovery-feed-preview").firstMatch
        XCTAssertTrue(preview.label.contains(name), "The feed is named after what is picked: \(preview.label)")
        // A second one follows too, and taking it out leaves the first.
        let second = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'discovery-feed-genre-'")).element(boundBy: 1)
        let other = second.label
        second.tap()
        let both = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", name + " & " + other), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [both], timeout: 15), .completed, preview.label)
        second.tap()
        // The pages behind it open with a tap and come back to the same choices.
        app.buttons["discovery-feed-all-genres"].tap()
        let all = app.navigationBars["Choose genres & tags"]
        XCTAssertTrue(all.waitForExistence(timeout: 15), app.debugDescription)
        all.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(create.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(genre.isSelected); XCTAssertFalse(second.isSelected)
        capture("Form", app)
        create.tap()
        XCTAssertTrue(create.waitForNonExistence(timeout: 15), app.debugDescription)

        let feed = app.buttons["explore-feed-" + name]
        XCTAssertTrue(feed.waitForExistence(timeout: 15), app.debugDescription)
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: feed)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 10), .completed, "A new feed is the one shown")
        capture("Chosen", app)
        let picks = app.buttons["explore-feed-for-you"]
        picks.tap()
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: picks)
        XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: 10), .completed)
        feed.press(forDuration: 1.2)
        app.tapMenuItem("Delete")
        let delete = app.buttons["Delete feed"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10), app.debugDescription); delete.tap()
        XCTAssertTrue(feed.waitForNonExistence(timeout: 10), app.debugDescription)
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Phone-Explore-\(name)"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
