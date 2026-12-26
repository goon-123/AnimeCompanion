import XCTest
import UIKit

/// The pages that come in several designs, and the way back to the earlier one.
final class PageDesignsUITests: XCTestCase {
    @MainActor
    func testSourcePageKeepsItsSearchOnScreenInEveryNewDesign() {
        let app = launchSource()
        if !XCUIApplication.isPhone { pickInSettings("Source header", app) }
        let field = app.textFields["floating-search-field"], columns = app.buttons["manga-source-columns"]
        XCTAssertTrue(element(app, "manga-source-header").waitForExistence(timeout: 10), app.debugDescription)
        for id in ["manga-source-filters", "manga-source-website", "manga-source-settings", "manga-source-pin"] { XCTAssertTrue(app.buttons[id].isHittable, id) }
        let rest = field.frame.minY
        XCTAssertGreaterThanOrEqual(app.buttons["manga-title-0"].frame.minY, field.frame.maxY, "Search must not cover the first cards")
        capture("Source-Header")

        // The bar goes up with the page, then stays under the source's name.
        for _ in 0..<2 { app.scrollViews["manga-source-catalog"].swipeUp() }
        settle()
        XCTAssertTrue(field.isHittable, app.debugDescription); XCTAssertLessThan(field.frame.minY, rest - 60)
        XCTAssertGreaterThanOrEqual(field.frame.minY, app.navigationBars.firstMatch.frame.maxY - 4)
        capture("Source-Header-Scrolled")
        XCTAssertTrue(columns.isHittable); columns.tap()
        let two = app.buttons["manga-source-column-option-2"]
        XCTAssertTrue(two.waitForExistence(timeout: 5), app.debugDescription); two.tap()
        settle(); capture("Source-Header-Two-Across")
        field.tap(); field.typeText("Glass\n")
        let title = app.buttons["manga-title-0"]
        let found = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Glass'"), object: title)
        XCTAssertEqual(XCTWaiter.wait(for: [found], timeout: 15), .completed, app.debugDescription)
        XCTAssertTrue(app.buttons["manga-source-mode-search"].exists)
        settle(); capture("Source-Header-Search")
        app.buttons["floating-search-clear"].tap()

        for (style, name) in [("Clean", "Clean"), ("New and popular", "Mixed")] {
            app.buttons["source-page-options"].tap()
            app.tapMenuItem("Page style"); app.tapMenuItem(style)
            XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.buttons["manga-title-0"].waitForExistence(timeout: 15), app.debugDescription)
            XCTAssertTrue(app.buttons["manga-source-filters"].isHittable, style)
            settle(); capture("Source-" + name)
            for _ in 0..<2 { app.scrollViews["manga-source-catalog"].swipeUp() }
            settle(); XCTAssertTrue(field.isHittable, style); capture("Source-\(name)-Scrolled")
            for _ in 0..<4 { app.scrollViews["manga-source-catalog"].swipeDown() }
        }

        // The earlier page has the choice in the source's settings.
        app.buttons["source-page-options"].tap()
        app.tapMenuItem("Page style"); app.tapMenuItem("Earlier page")
        XCTAssertTrue(app.buttons["manga-source-website"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["source-page-options"].exists)
        capture("Source-Earlier")
        pickInSettings("Source header", app)
        XCTAssertTrue(element(app, "manga-source-header").waitForExistence(timeout: 10), app.debugDescription)
    }

    @MainActor
    func testSeasonTilesInEveryDesignOpenTheirSeason() throws {
        guard XCUIApplication.isPhone else { throw XCTSkip("The tiles are on the iPhone's page") }
        let app = launchTour()
        app.appTab("Explore").tap()
        let seasons = app.buttons["Seasons"], winter = app.buttons["explore-season-winter"]
        app.revealInContent(seasons)
        XCTAssertTrue(app.buttons["explore-kind-tv"].exists, "The kinds of shows come first")
        seasons.tap()
        for (style, name) in [("With covers", "Covers"), ("This season first", "Current"), ("Season colors", "Colors")] {
            chooseSeasons(style, app)
            // The lower row is only there once it is near the screen.
            for id in ["winter", "spring", "summer", "fall"] {
                let tile = app.buttons["explore-season-" + id]
                app.revealInContent(tile); XCTAssertTrue(tile.exists, "\(style) \(id)")
            }
            settle(); capture("Seasons-" + name)
        }
        app.revealInContent(winter); winter.tap()
        let page = app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH 'Winter'")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15), app.debugDescription)
        page.buttons.firstMatch.tap()
        chooseSeasons("No season tiles", app)
        app.revealInContent(app.buttons["explore-kind-tv"])
        XCTAssertFalse(seasons.exists); XCTAssertFalse(winter.exists)
        capture("Seasons-None")
    }

    @MainActor
    func testMangaOnHomesPictureInEveryDesign() throws {
        guard XCUIApplication.isPhone else { throw XCTSkip("Wide pages stand the cover beside the text") }
        let app = launchTour()
        let book = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home-series-'")).firstMatch
        let covers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home-picture-cover-'"))
        for index in 0..<covers.count where !(book.exists && book.isHittable) {
            let cover = covers.element(boundBy: index)
            if cover.isHittable { cover.tap(); settle() }
        }
        XCTAssertTrue(book.isHittable, app.debugDescription)
        capture("Home-Cover")
        for (style, name) in [("Cover beside the text", "Beside"), ("Full screen", "Full"), ("Sharp cover", "Cover-Again")] {
            app.buttons["home-actions"].tap()
            app.tapMenuItem("Manga on the picture"); app.tapMenuItem(style)
            settle(); XCTAssertTrue(book.isHittable, style); capture("Home-" + name)
        }
    }

    @MainActor
    func testSettingsHasEveryDesignOnOnePage() {
        let app = launchTour()
        app.appTab("My Library").tap()
        app.openLibrarySettings()
        app.revealSettingsDestination("settings-page-designs")
        let row = app.buttons["settings-page-designs"]
        app.revealInContent(row); XCTAssertTrue(row.waitForExistence(timeout: 10)); row.tap()
        for id in ["settings-source-look", "settings-season-tiles", "settings-home-picture"] {
            XCTAssertTrue(element(app, id).waitForExistence(timeout: 10), id + app.debugDescription)
        }
        capture("Page-Designs")
    }

    // MARK: Helpers

    @MainActor private func chooseSeasons(_ style: String, _ app: XCUIApplication) {
        let options = app.buttons["explore-customize"]
        for _ in 0..<4 where !options.isHittable { app.swipeDown() }
        options.tap(); app.tapMenuItem("Season tiles"); app.tapMenuItem(style)
    }
    @MainActor private func pickInSettings(_ style: String, _ app: XCUIApplication) {
        app.buttons["manga-source-settings"].tap()
        let picker = element(app, "settings-source-look")
        XCTAssertTrue(picker.waitForExistence(timeout: 15), app.debugDescription); picker.tap()
        app.tapMenuItem(style)
        app.buttons["source-settings-cancel"].tap()
    }
    @MainActor private func launchSource() -> XCUIApplication {
        let app = start(["--ui-phase2-preview", "--ui-reset-content-preferences", "--ui-webtoon-preview", "--ui-manga-pagination",
                         "--ui-webtoon-session", UUID().uuidString])
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        app.openMangaCollection("sources")
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        XCTAssertTrue(app.buttons["manga-title-0"].waitForExistence(timeout: 20), app.debugDescription)
        return app
    }
    @MainActor private func launchTour() -> XCUIApplication {
        let app = start(["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-classic-explore",
                         "--ui-redesign-preview", "--ui-tour-preview", "--ui-redesign-dark"])
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 30), app.debugDescription)
        return app
    }
    @MainActor private func start(_ arguments: [String]) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = arguments; app.launch()
        return app
    }
    @MainActor private func settle() { _ = XCTWaiter.wait(for: [XCTestExpectation(description: "Settle")], timeout: 1.5) }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
