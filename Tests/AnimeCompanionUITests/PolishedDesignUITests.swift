import XCTest
import UIKit

/// Native taps and screenshots for both iPhone and iPad, with synthetic progress and no account writes.
final class PolishedDesignUITests: XCTestCase {
    @MainActor
    func testLibraryGenreScrollOpensFreshGenreFilterAndBackReturnsToLibrary() throws {
        let app = launchPreview()
        let tags = app.descendants(matching: .any).matching(identifier: "library-genres-1").firstMatch
        reveal(tags, in: app)
        XCTAssertTrue(tags.buttons["genre-1-Action"].exists)
        let sciFi = tags.buttons["genre-1-Sci-Fi"]
        // Bring the whole tag into the row: a tap on a tag cut off at the row's
        // edge lands on the row, which opens the series.
        for _ in 0..<4 where !sciFi.isHittable || sciFi.frame.maxX > tags.frame.maxX { tags.swipeLeft() }
        XCTAssertTrue(sciFi.isHittable)
        XCTAssertLessThan(tags.frame.height, 65, "Genres must stay in one compact row")
        capture("Library-Scrollable-Genres")
        sciFi.tap()
        assertGenre("Sci-Fi", from: "My Library", in: app)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).firstMatch.waitForExistence(timeout: 45))
        capture("Genre-Filtered-Explore")
        app.returnToBrowsing()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 10), "Back returns to the library the genre was opened from")
        XCTAssertFalse(app.buttons["library-watch-1"].exists)
        app.buttons["library-entry-1"].tap()
        let detailTags = app.descendants(matching: .any).matching(identifier: "detail-genres-1").firstMatch
        XCTAssertTrue(detailTags.waitForExistence(timeout: 45)); reveal(detailTags, in: app)
        detailTags.buttons["genre-1-Action"].tap()
        assertGenre("Action", from: nil, in: app)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).firstMatch.waitForExistence(timeout: 45))
        capture("Detail-Genre-Shortcut")
    }

    @MainActor
    func testExploreGenreShortcutReplacesStaleSearchAndSurvivesDetailBackNavigation() throws {
        let app = launchPreview()
        app.appTab("Explore").tap(); app.openAnimeCatalogSearch()
        let search = app.textFields["discovery-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        app.chooseLayout("List")
        search.tap(); search.typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 45))
        let tags = app.descendants(matching: .any).matching(identifier: "explore-genres-1").firstMatch
        reveal(tags, in: app); tags.buttons["genre-1-Action"].tap()
        assertGenre("Action", in: app)
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 45)); reveal(entry, in: app)
        let identifier = entry.identifier
        entry.tap(); XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 45))
        app.returnToBrowsing()
        XCTAssertTrue(app.navigationBars["Action"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons[identifier].isHittable)
        reveal(search, in: app, upward: false); search.tap(); search.typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 45))
        reveal(tags, in: app); tags.buttons["genre-1-Action"].tap()
        assertGenre("Action", in: app)
        capture("Explore-Genre-Replaces-Stale-Search")
    }

    @MainActor
    func testExploreGridGenreSwipeOnlyScrollsAndTapsOpenFreshResults() throws {
        let app = launchPreview()
        app.appTab("Explore").tap(); app.openAnimeCatalogSearch()
        let search = app.textFields["discovery-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        app.chooseLayout("Grid")
        app.chooseColumns(2)
        search.tap(); search.typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 45))
        let tags = app.descendants(matching: .any).matching(identifier: "explore-genres-1").firstMatch
        reveal(tags, in: app)
        let sciFi = tags.buttons["genre-1-Sci-Fi"]
        // Bring the whole tag into the row: a tap on a tag cut off at the row's
        // edge lands on the row, which opens the series.
        for _ in 0..<4 where !sciFi.isHittable || sciFi.frame.maxX > tags.frame.maxX { tags.swipeLeft() }
        XCTAssertTrue(sciFi.isHittable)
        // The catalog search is titled "Anime search" when reached from the story search.
        XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier IN %@", ["Search", "Anime search"])).firstMatch.exists,
                      "A horizontal swipe must not open a genre or anime")
        XCTAssertFalse(app.buttons["expand-anime-cover"].exists)
        sciFi.tap(); assertGenre("Sci-Fi", in: app)
        reveal(search, in: app, upward: false); search.tap(); search.typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 45))
        reveal(tags, in: app)
        let action = tags.buttons["genre-1-Action"]
        for _ in 0..<4 where !action.isHittable { tags.swipeRight() }
        action.tap(); assertGenre("Action", in: app)
        XCTAssertTrue(app.showsLayout("Grid"))
        capture("Explore-Grid-Genre-Tap-And-Swipe")
    }

    @MainActor
    func testExploreFeaturedAndEveryShelfGenreOpenTheSelectedCatalog() throws {
        let app = launchPreview(); app.appTab("Explore").tap()
        if XCUIApplication.isPhone {
            // Every genre is a button in one row near the end of the page.
            for name in ["Action", "Comedy"] {
                let genre = app.buttons["explore-genre-" + name]
                app.revealInContent(genre); genre.tap(); assertGenre(name, in: app)
                app.returnToBrowsing()
            }
            return
        }
        // The picture names its genres; the Genres menu under it opens them.
        let menu = app.buttons["explore-genre-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 45))
        for name in ["Action", "Comedy"] {
            app.revealInContent(menu); menu.tap(); app.tapMenuItem(name); assertGenre(name, in: app)
            app.returnToBrowsing()
        }
        capture("Explore-All-Section-Genre-Shortcuts")
    }

    @MainActor
    func testCinematicDetailsKeepDubCountTrackingArtworkAndCorrectResumeEpisode() throws {
        let app = launchPreview()
        app.buttons["library-entry-1"].tap()
        let cover = app.buttons["expand-anime-cover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 45))
        XCTAssertTrue(app.buttons["expand-anime-banner"].exists)
        // The hero shows the series logo when it has one, the text title otherwise.
        let named = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let text = app.staticTexts["detail-title"], logo = app.descendants(matching: .any).matching(identifier: "detail-series-logo").firstMatch
            return (text.exists && text.label.contains("Cowboy")) || (logo.exists && logo.label.contains("Cowboy"))
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [named], timeout: 15), .completed, "The hero names the series\n" + app.debugDescription)
        XCTAssertEqual(app.staticTexts["detail-release-status"].label, "Finished")
        app.openAnimeActions()
        let watch = app.buttons["watch-in-vidhub"]
        reveal(watch, in: app)
        XCTAssertTrue(watch.label.contains("Resume episode 9"))
        capture("Cinematic-Details-Header")
        watch.tap()
        XCTAssertTrue(app.textFields["playback-episode-number"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.textFields["playback-episode-number"].value as? String, "9")
        let source = app.buttons["playback-source-0"]
        XCTAssertTrue(source.waitForExistence(timeout: 15)); source.tap()
        XCTAssertTrue(app.staticTexts["Preview launch · Episode 9"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        // More Info counts the episodes; the dubbed count opens the dub schedule.
        app.openAnimeInfo()
        let watched = app.descendants(matching: .any).matching(identifier: "detail-episodes-watched").firstMatch
        reveal(watched, in: app); XCTAssertEqual(watched.label, "Watched: 8")
        app.buttons["detail-episodes-dubbed"].tap()
        XCTAssertTrue(app.navigationBars["English dub"].waitForExistence(timeout: 10))
        let dub = app.staticTexts["detail-dub-count"]
        XCTAssertTrue(dub.waitForExistence(timeout: 15), app.debugDescription)
        let count = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "26/26"), object: dub)
        XCTAssertEqual(XCTWaiter.wait(for: [count], timeout: 35), .completed)
        capture("Details-Dub-Counts-And-Schedule")
        app.navigationBars["English dub"].buttons.firstMatch.tap()
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            app.openAnimeActions()
            XCTAssertGreaterThanOrEqual(watch.frame.minX, 0)
            XCTAssertLessThanOrEqual(watch.frame.maxX, app.frame.width)
            capture("Cinematic-Details-iPad-Landscape")
            app.dismissAnimeActions()
            XCUIDevice.shared.orientation = .portrait
        }
        reveal(cover, in: app, upward: false); app.enlargeCover(); app.buttons["Close enlarged image"].tap()
    }

    @MainActor
    func testAiringDetailsCountdownAndCaughtUpProgressRemainReadable() throws {
        let app = launchPreview(extra: ["--ui-detail-airing-preview"])
        app.buttons["library-entry-1"].tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 45))
        XCTAssertEqual(app.staticTexts["detail-release-status"].label, "Airing now")
        let countdown = app.descendants(matching: .any).matching(identifier: "detail-next-episode-countdown").firstMatch
        XCTAssertTrue(countdown.waitForExistence(timeout: 20), "The page has its countdown\n" + app.debugDescription)
        reveal(countdown, in: app)
        XCTAssertTrue(countdown.label.contains("Next episode airs in"), countdown.label)
        XCTAssertLessThanOrEqual(countdown.frame.maxX, app.frame.width)
        app.openAnimeInfo()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "detail-episodes-aired").firstMatch.label, "Aired: 8/26")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "detail-episodes-watched").firstMatch.label, "Watched: 8")
        capture("Details-Airing-Countdown-And-Progress")
        app.returnToBrowsing()
        app.appTab("Airing Now").tap()
        XCTAssertTrue(app.staticTexts["schedule-airing-title"].isHittable)
        let entry = app.buttons["library-entry-1"]
        reveal(entry, in: app); entry.tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 45))
        let tags = app.descendants(matching: .any).matching(identifier: "detail-genres-1").firstMatch
        reveal(tags, in: app); tags.buttons["genre-1-Action"].tap()
        assertGenre("Action", from: nil, in: app)
        app.returnToBrowsing()
        XCTAssertTrue(app.buttons["detail-options"].waitForExistence(timeout: 10), "Back returns to the series the genre was opened from")
        app.returnToBrowsing()
        XCTAssertTrue(app.staticTexts["schedule-airing-title"].isHittable, "Airing Now must open the glanceable watchlist")
        XCTAssertFalse(app.segmentedControls["schedule-mode"].exists)
    }

    @MainActor private func launchPreview(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-library-preview", "--ui-playback-preview", "--ui-reset-content-preferences"] + extra
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 30))
        app.openExploreControl("explore-dub-filter-toolbar")
        XCTAssertTrue(app.buttons["dub-filter-reset"].waitForExistence(timeout: 15))
        app.buttons["dub-filter-reset"].tap(); app.buttons["Done"].tap()
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 45))
        app.chooseLibraryLayout("List")
        return app
    }
    @MainActor private func assertGenre(_ name: String, from tab: String? = "Explore", in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 15), "The \(name) page did not open\n" + app.debugDescription)
        // The phone tab bar reports the selected tab. On iPad the sidebar folds
        // away once a page opens and the top tab buttons carry no selected trait;
        // there the genre page itself shows Explore is open, as it lives only in
        // Explore's navigation stack.
        // Over a series there is no tab bar, as on the series itself.
        if let tab, UIDevice.current.userInterfaceIdiom != .pad { XCTAssertTrue(app.appTab(tab).isSelected, "The genre opens in the tab it was tapped in") }
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", name), object: app.buttons["discovery-genre"])
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed, "The opened page must apply the tapped genre, not retain old filters")
        XCTAssertEqual(app.buttons["discovery-year"].label, "Year")
        XCTAssertEqual(app.buttons["discovery-season"].label, "Season")
        let search = app.textFields["discovery-search"]
        XCTAssertEqual(search.value as? String, search.placeholderValue)
    }
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, upward: Bool = true) {
        let scroll = app.contentSurface
        for _ in 0..<24 {
            let bounds = scroll.frame
            // Explore's main page has no navigation bar: read one only if it's there.
            let bar = app.navigationBars.firstMatch
            let top = max(bounds.minY, bar.exists ? bar.frame.maxY : 0)
            if element.isHittable, element.frame.midY > top + 20,
               element.frame.midY < bounds.maxY - 65 { return }
            let backwards = element.exists && element.frame.height > 0 ? element.frame.midY < bounds.midY : !upward
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? 0.35 : 0.75))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? 0.70 : 0.40))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTAssertTrue(element.isHittable, "Could not reveal \(element.identifier)")
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Design-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
