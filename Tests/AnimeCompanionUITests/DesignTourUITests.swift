import XCTest
import UIKit

/// Opens the pages with made-up titles and drawn covers and keeps a picture of
/// each. Run it with `show_screens` (docs/ci.md) to look at a design without a phone.
final class DesignTourUITests: XCTestCase {
    @MainActor private func launch(dark: Bool = true, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-classic-explore",
                               "--ui-redesign-preview", "--ui-news-preview", "--ui-webtoon-preview", "--ui-tracking-preview", "--ui-tour-preview"]
            + (dark ? ["--ui-redesign-dark"] : []) + extra
        app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 30), app.debugDescription)
        return app
    }
    @MainActor private func capture(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = title; attachment.lifetime = .keepAlways; add(attachment)
    }
    /// A picture of the page as it opens, then one per screen further down.
    @MainActor private func scroll(_ app: XCUIApplication, _ title: String, screens: Int) {
        wait(2); capture("\(title)-1")
        for index in 2..<(screens + 2) where index <= screens {
            // Slow enough that the page stops where the finger does, so nothing is skipped.
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.14))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 500, thenHoldForDuration: 0.6)
            wait(1.2); capture("\(title)-\(index)")
        }
    }
    @MainActor private func wait(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "Settle")], timeout: seconds)
    }

    @MainActor func testHome() {
        let app = launch()
        scroll(app, "Home", screens: 6)
    }
    @MainActor func testHomeInLight() {
        let app = launch(dark: false)
        scroll(app, "Home-Light", screens: 3)
    }
    @MainActor func testEditHome() {
        let app = launch()
        app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-finish-editing"].waitForExistence(timeout: 10), app.debugDescription)
        scroll(app, "Edit-Home", screens: 4)
        let gallery = app.buttons["home-gallery-open"]
        for _ in 0..<4 where !gallery.isHittable { app.swipeDown() }
        guard gallery.isHittable else { return }
        gallery.tap(); wait(1.5); capture("Edit-Home-Gallery")
    }

    // MARK: Explore

    @MainActor func testExploreAnime() {
        let app = launch()
        app.appTab("Explore").tap()
        XCTAssertTrue(app.buttons["explore-media-anime"].waitForExistence(timeout: 20), app.debugDescription)
        scroll(app, "Explore-Anime", screens: 6)
    }
    /// Making a feed on iPhone, on one page.
    @MainActor func testNewFeedForm() throws {
        guard XCUIApplication.isPhone else { throw XCTSkip("iPad has its own feed editor") }
        let app = launch()
        app.appTab("Explore").tap()
        app.openMangaExplore()
        let new = app.buttons["explore-new-feed"]
        app.revealInContent(new); capture("Explore-For-You"); new.tap()
        XCTAssertTrue(app.buttons["discovery-feed-save"].waitForExistence(timeout: 15), app.debugDescription)
        wait(2); capture("New-Feed")
        let genre = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'discovery-feed-genre-'")).firstMatch
        if genre.exists { genre.tap(); wait(2); capture("New-Feed-Genre") }
        let form = app.scrollViews["discovery-feed-form"]
        form.swipeUp(); wait(1); capture("New-Feed-2"); form.swipeUp(); wait(1); capture("New-Feed-3")
    }
    @MainActor func testExploreManga() {
        let app = launch()
        app.appTab("Explore").tap()
        let written = app.buttons["explore-media-written"]
        XCTAssertTrue(written.waitForExistence(timeout: 20), app.debugDescription)
        written.tap()
        scroll(app, "Explore-Manga", screens: 7)
    }
    @MainActor func testExploreInLight() {
        let app = launch(dark: false)
        app.appTab("Explore").tap()
        XCTAssertTrue(app.buttons["explore-media-anime"].waitForExistence(timeout: 20), app.debugDescription)
        scroll(app, "Explore-Light", screens: 2)
        app.buttons["explore-customize"].tap(); wait(1); capture("Explore-Light-Menu")
    }

    // MARK: My Library

    @MainActor private func library(_ section: String, dark: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = launch(dark: dark, extra: extra)
        app.appTab("My Library").tap()
        let menu = app.librarySection
        XCTAssertTrue(menu.waitForExistence(timeout: 20), app.debugDescription)
        if XCUIApplication.isPhone {
            app.openLibrarySection(["all": "All", "anime": "Anime", "written": "Manga & Novels", "saved": "Local"][section] ?? "All")
            return app
        }
        menu.tap(); wait(1)
        if section == "anime" { capture("Library-Sections") }
        let choice = app.buttons["library-section-" + section]
        XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription); choice.tap()
        return app
    }
    @MainActor private func controls(_ app: XCUIApplication, _ title: String, screens: Int = 2) {
        app.buttons["library-controls"].tap()
        XCTAssertTrue(app.buttons["library-controls-done"].waitForExistence(timeout: 10), app.debugDescription)
        scroll(app, title, screens: screens)
        app.buttons["library-controls-done"].tap(); wait(1)
    }
    @MainActor func testLibraryAll() {
        let app = library("all")
        scroll(app, "Library-All", screens: 2)
        app.openLibraryList("combined-library-status-all"); wait(1.5); capture("Library-All-Everything")
        controls(app, "Library-All-Controls")
    }
    @MainActor func testLibraryAnime() {
        let app = library("anime")
        scroll(app, "Library-Anime", screens: 2)
        controls(app, "Library-Anime-Controls", screens: 3)
        let search = app.openLibrarySearch()
        search.tap(); wait(1.5); capture("Library-Anime-Search")
    }
    @MainActor func testLibraryManga() {
        let app = library("written")
        scroll(app, "Library-Manga", screens: 2)
        controls(app, "Library-Manga-Controls")
        app.chooseLibraryLayout("Grid"); wait(1.5); capture("Library-Manga-Covers")
        app.chooseLibraryLayout("List"); wait(1.5); capture("Library-Manga-List")
    }
    @MainActor func testLibraryLocal() {
        let app = library("saved")
        scroll(app, "Library-Local", screens: 2)
        controls(app, "Library-Local-Controls", screens: 3)
        if XCUIApplication.isPhone { app.openLibraryList("saved-category-all"); wait(1); capture("Library-Local-All-Series") }
        app.buttons["saved-series-select"].tap(); wait(1)
        for index in [0, 1] {
            let title = app.buttons["manga-saved-title-\(index)"]
            if title.exists && title.isHittable { title.tap() }
        }
        wait(1); capture("Library-Local-Selecting")
    }
    @MainActor func testLibraryInLight() {
        let app = library("all", dark: false)
        scroll(app, "Library-Light", screens: 1)
        controls(app, "Library-Light-Controls", screens: 1)
        app.openLibrarySection("Local"); wait(2); capture("Library-Light-Local")
    }
    @MainActor func testSources() throws {
        guard XCUIApplication.isPhone else { throw XCTSkip("iPad keeps the pages with tabs") }
        let app = launch()
        app.openMangaCollection("sources")
        XCTAssertTrue(app.buttons["manga-sources-manage"].waitForExistence(timeout: 15), app.debugDescription)
        wait(2); capture("Sources")
        app.buttons["manga-sources-manage"].tap(); scroll(app, "Sources-Manage", screens: 2)
        app.returnToBrowsing(); wait(1)
        app.buttons["manga-sources-add"].tap(); wait(2); capture("Sources-Add")
    }

    // MARK: Downloads

    @MainActor func testDownloads() {
        let app = launch()
        app.appTab("Downloads").tap()
        XCTAssertTrue(app.buttons["downloads-options"].waitForExistence(timeout: 20), app.debugDescription)
        scroll(app, "Downloads", screens: 3)
        app.appTab("Downloads").tap(); wait(1)
        app.buttons["downloads-filter-offline"].tap(); wait(1.5); capture("Downloads-Offline")
        app.buttons["downloads-search-open"].tap()
        let field = app.textFields["downloads-search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.typeText("mkv"); wait(1); capture("Downloads-Search")
    }
}
