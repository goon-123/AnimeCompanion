import XCTest
import UIKit

/// Back always returns to the page a page was opened from, as it was left,
/// whichever tab or content type it started in.
final class NavigationContinuityUITests: XCTestCase {
    /// Reported: Explore, an anime, its adaptation on MangaBaka, "Find a reading
    /// source", Back. It landed on Manga Explore instead of the series page.
    @MainActor func testFindingASourceReturnsToTheSameSeriesPage() {
        let app = launch(["--ui-customization-preview", "--ui-unified-preview", "--ui-webtoon-preview"])
        XCTAssertTrue(app.buttons["unified-explore-search"].waitForExistence(timeout: 20))
        app.buttons["unified-explore-search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("harbor\n")
        let story = app.buttons["explore-story-anilist:1"]
        app.revealInContent(story); story.tap()
        XCTAssertTrue(app.scrollViews["anime-detail-scroll"].waitForExistence(timeout: 15))
        let moreInfo = app.buttons["More Info"].firstMatch
        app.revealInContent(moreInfo); moreInfo.tap()
        XCTAssertTrue(moreInfo.isSelected)
        let related = app.buttons["related-mangabaka-30073"]
        app.revealInContent(related)
        let relatedY = related.frame.minY
        related.tap()

        let page = app.scrollViews["mangabaka-detail-scroll"], find = app.buttons["mangabaka-read-now"]
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        let info = app.buttons["mangabaka-tab-More Info"]
        reveal(info, in: page); info.tap()
        XCTAssertTrue(info.isSelected)
        XCTAssertTrue(find.waitForExistence(timeout: 10)); XCTAssertTrue(find.isHittable, "The bar works from every tab")
        let infoY = info.frame.minY
        capture("Series-Before-Search")
        find.tap()
        let search = app.textFields["manga-search-title"]
        XCTAssertTrue(search.waitForExistence(timeout: 15), app.debugDescription)
        capture("Series-Source-Search")

        // One level deeper, then all the way back.
        app.buttons["manga-search-clear"].tap(); search.typeText("The Glass Harbor\n")
        let result = app.buttons["unified-source-title-preview-en-/series/0"]
        XCTAssertTrue(result.waitForExistence(timeout: 15)); result.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 15))
        back(app)
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertEqual(search.value as? String, "The Glass Harbor", "The search keeps its text")
        XCTAssertTrue(result.waitForExistence(timeout: 5), "The search keeps its results")
        back(app)
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Back returns to the MangaBaka series\n" + app.debugDescription)
        XCTAssertTrue(info.waitForExistence(timeout: 5)); XCTAssertTrue(info.isSelected, "The series keeps its tab")
        XCTAssertEqual(info.frame.minY, infoY, accuracy: 4, "The series keeps its scroll position")
        capture("Series-After-Search")
        back(app)
        XCTAssertTrue(app.scrollViews["anime-detail-scroll"].waitForExistence(timeout: 10))
        XCTAssertTrue(related.waitForExistence(timeout: 5))
        XCTAssertEqual(related.frame.minY, relatedY, accuracy: 4, "The anime keeps its scroll position")
        XCTAssertTrue(moreInfo.isSelected, "The anime keeps its tab")
        back(app)
        XCTAssertTrue(story.waitForExistence(timeout: 10), "The search it all started from is still there")
    }

    /// The search belongs to the series: Explore keeps showing Anime.
    @MainActor func testFindingMangaFromExploreKeepsTheAnimeSection() {
        let app = launch(["--ui-webtoon-preview"])
        XCTAssertTrue(app.waitForExplore())
        let media = app.buttons["explore-media-switch"]
        XCTAssertEqual(media.value as? String, "Anime")
        let entry = app.buttons["explore-shelf-entry-2"].firstMatch
        app.revealInContent(entry); entry.tap()
        app.openAnimeActions()
        let action = app.buttons["detail-find-manga"]
        app.revealInContent(action); action.tap()
        XCTAssertTrue(app.textFields["manga-search-title"].waitForExistence(timeout: 15))
        back(app)
        XCTAssertTrue(app.buttons["detail-options"].waitForExistence(timeout: 10), app.debugDescription)
        app.returnToBrowsing()
        XCTAssertTrue(media.waitForExistence(timeout: 10))
        XCTAssertEqual(media.value as? String, "Anime", "Explore keeps its section")
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
    }

    /// The same action from a library series returns to My Library's series.
    @MainActor func testFindingASourceFromALibrarySeriesStaysInMyLibrary() {
        let app = launch(["--ui-customization-preview", "--ui-webtoon-preview"])
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20)); app.appTab("My Library").tap()
        let picker = app.segmentedControls["library-media-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15)); picker.buttons.element(boundBy: 2).tap()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "The Archivist Who Woke Up")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 15), app.debugDescription); entry.tap()
        let page = app.scrollViews["mangabaka-detail-scroll"], find = app.buttons["mangabaka-read-now"]
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        XCTAssertTrue(find.waitForExistence(timeout: 10)); find.tap()
        XCTAssertTrue(app.textFields["manga-search-title"].waitForExistence(timeout: 15))
        back(app)
        XCTAssertTrue(page.waitForExistence(timeout: 10)); XCTAssertTrue(find.exists)
        back(app)
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "Back returns to My Library")
        XCTAssertTrue(picker.buttons.element(boundBy: 2).isSelected)
    }

    @MainActor private func back(_ app: XCUIApplication) { app.returnToBrowsing() }
    @MainActor private func reveal(_ element: XCUIElement, in page: XCUIElement) {
        for _ in 0..<12 {
            if element.exists, element.isHittable, element.frame.maxY < page.frame.maxY - 60, element.frame.minY > page.frame.minY + 110 { return }
            let up = element.exists && element.frame.minY < page.frame.midY
            let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.45 : 0.7))
            let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.65 : 0.45))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(element.isHittable, "Could not reveal \(element.identifier)")
    }
    @MainActor private func launch(_ extra: [String]) -> XCUIApplication {
        continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-webtoon-session", UUID().uuidString] + extra
        app.launch()
        return app
    }
    @MainActor private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "Continuity-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        image.lifetime = .keepAlways; add(image)
    }
}
