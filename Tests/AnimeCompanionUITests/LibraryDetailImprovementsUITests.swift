import XCTest
import UIKit

final class LibraryDetailImprovementsUITests: XCTestCase {
    @MainActor func testBothLayoutsKeepCountdownAndBroadcastCatchUpWithDubPreference() {
        let app = launch(extra: ["--ui-library-detail-dub-preference"])
        app.chooseLibraryLayout("List")
        for (id, state) in [(1, "Behind original broadcast"), (990101, "Caught up with original broadcast")] {
            let entry = app.buttons["library-entry-\(id)"]
            app.revealInContent(entry)
            let next = app.staticTexts["library-next-episode-\(id)"]
            XCTAssertTrue(next.label.contains("Airs in"))
            XCTAssertEqual(next.value as? String, state)
            let dub = app.staticTexts["library-dub-\(id)"]
            let rating = app.descendants(matching: .any).matching(identifier: "library-rating-\(id)").firstMatch
            XCTAssertTrue(dub.exists); XCTAssertTrue(rating.exists)
            XCTAssertFalse(dub.frame.intersects(rating.frame))
            XCTAssertTrue(entry.frame.contains(dub.frame)); XCTAssertTrue(entry.frame.contains(rating.frame))
            XCTAssertFalse(entry.label.contains("15/17 released"))
            capture("List-\(id == 1 ? "Behind" : "Caught-Up")")
        }
        // A cover says the same in one line: how far behind, or when the next episode airs.
        app.chooseLibraryLayout("Grid")
        for (id, line) in [(1, "1 behind"), (990101, " in ")] {
            let entry = app.buttons["library-entry-\(id)"]
            app.revealInContent(entry)
            XCTAssertTrue(entry.label.contains(line), entry.label)
            XCTAssertTrue(entry.label.contains("Dub"), entry.label)
            capture("Grid-\(id == 1 ? "Behind" : "Caught-Up")")
        }
    }

    // Each says on its own whether the swipe still works after one thing.
    @MainActor func testSwipeBackFromAPageJustOpened() throws { try swipesBack(rounds: 6) { _ in } }
    @MainActor func testSwipeBackFromMoreInfo() throws { try swipesBack(rounds: 4) { $0.openAnimeInfo() } }
    @MainActor func testSwipeBackAfterScrolling() throws { try swipesBack(rounds: 4) { $0.openAnimeInfo(); $0.swipeUp() } }
    @MainActor func testSwipeBackAfterTheEntryEditor() throws {
        try swipesBack { app in
            app.openAnimeActions(); app.buttons["detail-edit-entry"].tap()
            let field = app.textFields["tracking-episode-input"]
            XCTAssertTrue(field.waitForExistence(timeout: 10)); app.buttons["Cancel"].tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        }
    }
    @MainActor func testSwipeBackAfterThePlayer() throws {
        try swipesBack { app in
            app.openAnimeActions(); app.buttons["watch-in-vidhub"].tap()
            let field = app.textFields["playback-episode-number"]
            XCTAssertTrue(field.waitForExistence(timeout: 10)); app.buttons["Done"].tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        }
    }
    @MainActor func testSwipeBackAfterTheMenu() throws {
        try swipesBack(rounds: 2) { app in
            app.openAnimeActions(); app.dismissAnimeActions()
            XCTAssertTrue(app.buttons["watch-in-vidhub"].waitForNonExistence(timeout: 10))
        }
    }
    @MainActor func testSwipeBackAfterTheEpisodeSearch() throws {
        try swipesBack(rounds: 2) { app in
            let open = app.buttons["chapter-search-button"]
            app.revealInContent(open); open.tap()
            XCTAssertTrue(app.textFields["anime-episode-search"].waitForExistence(timeout: 10))
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
            app.openAnimeInfo()
        }
    }
    @MainActor func testSwipeBackAfterChoosingAnotherEpisode() throws {
        try swipesBack(rounds: 2) { app in
            app.openAnimeActions(); app.buttons["watch-in-vidhub"].tap()
            let field = app.textFields["playback-episode-number"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            app.enterPlaybackEpisode(2); app.buttons["playback-episode-go"].tap()
            let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '2'"), object: field)
            XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 15), .completed)
            app.buttons["Done"].tap(); XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        }
    }
    /// Every round is tried, and the log says what iOS did with each swipe.
    @MainActor private func swipesBack(rounds: Int = 1, after steps: (XCUIApplication) -> Void) throws {
        guard XCUIApplication.isPhone else { throw XCTSkip("iPad's page has its own way back") }
        let app = launch(extra: ["--ui-swipe-recorder"]), entry = app.buttons["library-entry-1"]
        let recorder = app.descendants(matching: .any).matching(identifier: "swipe-recorder").firstMatch
        var missed: [Int] = []
        for round in 1...rounds {
            app.revealInContent(entry); entry.tap()
            XCTAssertTrue(app.buttons["detail-options"].waitForExistence(timeout: 15))
            steps(app)
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "Settle")], timeout: 2)
            swipeFromTheEdge(app)
            let back = app.buttons["library-controls"].waitForExistence(timeout: 8)
            print("Swipe \(round) \(back ? "went back" : "MISSED"): \(recorder.exists ? recorder.label : "nothing recorded")")
            if !back { missed.append(round); capture("Swipe-Back-Missed-\(round)"); app.returnToBrowsing() }
            XCTAssertTrue(app.buttons["library-controls"].waitForExistence(timeout: 15))
        }
        XCTAssertEqual(missed, [], "The left edge swipe goes back every time")
    }
    /// From the very edge and slowly, like a thumb: a fast drag that starts further in isn't an edge swipe.
    @MainActor private func swipeFromTheEdge(_ app: XCUIApplication) {
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: 1, dy: app.frame.height * 0.5))
            .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: app.frame.width * 0.8, dy: app.frame.height * 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    @MainActor func testInlineTrackingTabsToolbarEditingPlaybackAndSwipeBack() {
        let app = launch(extra: ["--ui-swipe-recorder"])
        let entry = app.buttons["library-entry-1"]
        app.revealInContent(entry); entry.tap()
        let options = app.buttons["detail-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["detail-actions"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.isHittable)
        let tabs = app.descendants(matching: .any).matching(identifier: "anime-detail-tabs").firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 10)); XCTAssertTrue(tabs.buttons["Episodes"].isSelected, "A series opens on its episodes")
        XCTAssertFalse(tabs.buttons["Read"].exists)
        tabs.buttons["Episodes"].tap()
        let searchEpisodes = app.buttons["chapter-search-button"]
        XCTAssertTrue(searchEpisodes.waitForExistence(timeout: 10))
        searchEpisodes.tap()
        let field = app.textFields["anime-episode-search"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        if app.keyboards.firstMatch.waitForExistence(timeout: 5) {
            // The page moves up after the keyboard has come in.
            let clear = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                !app.keyboards.firstMatch.exists || field.frame.maxY <= app.keyboards.firstMatch.frame.minY
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [clear], timeout: 15), .completed, "The keyboard leaves the search in view\n" + app.debugDescription)
        }
        app.openAnimeInfo()
        let aired = app.descendants(matching: .any).matching(identifier: "detail-episodes-aired").firstMatch
        app.revealInContent(aired)
        // A finger on "…" opens its menu while the page is scrolled. (`isHittable`
        // says no here, although the button is there and answers.)
        options.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["watch-in-vidhub"].waitForExistence(timeout: 10), "The bar's buttons work while the page is scrolled\n" + app.debugDescription)
        app.dismissAnimeActions()
        XCTAssertTrue(app.buttons["watch-in-vidhub"].waitForNonExistence(timeout: 10))
        XCTAssertEqual(aired.label, "Aired: 17/26")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "detail-episodes-dubbed").firstMatch.label, "Dubbed 15. English dub schedule")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "detail-episodes-watched").firstMatch.label, "Watched: 16")
        app.openAnimeActions(); app.buttons["detail-edit-entry"].tap()
        XCTAssertTrue(app.textFields["tracking-episode-input"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["tracking-episode-input"].value as? String, "16")
        app.buttons["Cancel"].tap()
        app.openAnimeActions(); app.buttons["watch-in-vidhub"].tap()
        XCTAssertTrue(app.textFields["playback-episode-number"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["playback-episode-number"].value as? String, "17")
        app.enterPlaybackEpisode(2); app.buttons["playback-episode-go"].tap()
        let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '2'"), object: app.textFields["playback-episode-number"])
        XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 15), .completed)
        app.buttons["Done"].tap()
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            // Not `isHittable`: it says no while the page is scrolled (see above).
            XCTAssertTrue(options.waitForExistence(timeout: 10))
            capture("Detail-Inline-Tracking-Landscape")
            XCUIDevice.shared.orientation = .portrait
            app.returnToBrowsing()
        } else {
            // A swipe that starts while the sheet is still closing goes to the sheet.
            XCTAssertTrue(app.textFields["playback-episode-number"].waitForNonExistence(timeout: 10))
            XCTAssertTrue(options.waitForExistence(timeout: 10))
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "Settle")], timeout: 1)
            // A slow Mac can miss the first edge touch, so one more is allowed; the log says which one worked.
            for attempt in 1...2 {
                swipeFromTheEdge(app)
                if app.buttons["library-controls"].waitForExistence(timeout: 10) { print("Swipe back worked on attempt \(attempt)"); break }
                let recorder = app.descendants(matching: .any).matching(identifier: "swipe-recorder").firstMatch
                print("Swipe \(attempt) MISSED: \(recorder.exists ? recorder.label : "nothing recorded")")
                capture("Detail-After-Swipe-\(attempt)")
            }
        }
        XCTAssertTrue(app.buttons["library-controls"].waitForExistence(timeout: 10), "The left edge swipe goes back\n" + app.debugDescription)
        app.revealInContent(entry)
        assertStillAtSixteen(entry)
    }

    // The series page has to keep answering after the episode player closes. The
    // three ways differ in one step each, so a freeze names the step behind it.
    @MainActor func testPageAnswersAfterChoosingAnEpisodeAndClosingThePlayer() { closePlayer(info: true, episode: 2) }
    @MainActor func testPageAnswersAfterClosingThePlayerUntouched() { closePlayer(info: true, episode: nil) }
    @MainActor func testEpisodeListAnswersAfterChoosingAnEpisodeAndClosingThePlayer() { closePlayer(info: false, episode: 2) }
    @MainActor private func closePlayer(info: Bool, episode: Int?) {
        let app = launch()
        let entry = app.buttons["library-entry-1"]
        app.revealInContent(entry); entry.tap()
        let options = app.buttons["detail-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 15))
        if info {
            app.openAnimeInfo()
            app.revealInContent(app.descendants(matching: .any).matching(identifier: "detail-episodes-aired").firstMatch)
        }
        for round in 1...2 {
            options.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let watch = app.buttons["watch-in-vidhub"]
            XCTAssertTrue(watch.waitForExistence(timeout: 15), "The page answers in round \(round)"); watch.tap()
            XCTAssertTrue(app.textFields["playback-episode-number"].waitForExistence(timeout: 15))
            if let episode { app.enterPlaybackEpisode(episode); app.buttons["playback-episode-go"].tap() }
            app.buttons["Done"].tap()
            XCTAssertTrue(app.textFields["playback-episode-number"].waitForNonExistence(timeout: 15), "The player closes in round \(round)")
        }
        XCTAssertTrue(options.waitForExistence(timeout: 10))
    }

    @MainActor func testFindMangaActionOpensExistingSourceSearchAndRetainsAnimeProgress() {
        let app = launch(extra: ["--ui-webtoon-preview", "--ui-webtoon-session", UUID().uuidString])
        let entry = app.buttons["library-entry-1"]
        app.revealInContent(entry); entry.tap()
        app.openAnimeActions(); app.buttons["detail-find-manga"].tap()
        let search = app.textFields["manga-search-title"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        XCTAssertTrue((search.value as? String)?.contains("The Archivist") == true)
        XCTAssertTrue(app.buttons["manga-search-source-preview-en"].waitForExistence(timeout: 15))
        capture("Detail-To-Manga-Source-Search")
        app.returnToBrowsing()
        XCTAssertTrue(app.buttons["detail-options"].waitForExistence(timeout: 10))
        app.returnToBrowsing(); app.revealInContent(entry)
        assertStillAtSixteen(entry)
    }

    @MainActor private func launch(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-library-design-preview", "--ui-library-detail-preview",
            "--ui-playback-preview", "--ui-reset-content-preferences"] + extra
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 25)); app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 15))
        return app
    }
    /// A row counts episodes; a cover says what is next, as long as there is room.
    @MainActor private func assertStillAtSixteen(_ entry: XCUIElement) {
        XCTAssertTrue(["Watched 16/26", "Episode 17", "1 behind"].contains { entry.label.contains($0) }, entry.label)
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Library-Detail-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
