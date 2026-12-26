import XCTest

final class SeriesTitleScrollUITests: XCTestCase {
    @MainActor func testMangaBakaTitleHidesDownAndReappearsOnReverseScroll() {
        let app = launch(["--ui-customization-preview", "--ui-unified-preview"])
        XCTAssertTrue(app.waitForExplore(timeout: 20)); app.openStorySearch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15)); field.tap(); field.typeText("harbor\n")
        let series = app.buttons["explore-story-mangabaka:73"]
        app.revealInContent(series); series.tap()
        checkTitle("mangabaka-navigation-title", scroll: "mangabaka-detail-scroll", app: app)
    }

    @MainActor func testInstalledSourceSeriesUsesTheSameTitleBehavior() throws {
        try XCTSkipUnless(XCUIApplication.isPhone, "The sample series fits on an iPad without scrolling")
        let app = launch(["--ui-webtoon-preview", "--ui-webtoon-session", UUID().uuidString])
        app.openMangaCollection("sources")
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 15)); source.tap()
        let series = app.buttons["manga-title-0"]
        XCTAssertTrue(series.waitForExistence(timeout: 15)); series.tap()
        checkTitle("manga-navigation-title", scroll: "manga-title-detail", app: app)
    }

    @MainActor private func checkTitle(_ identifier: String, scroll: String, app: XCUIApplication) {
        let title = app.staticTexts[identifier]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        let content = app.scrollViews[scroll]
        XCTAssertTrue(content.waitForExistence(timeout: 15))
        content.swipeUp()
        waitFor(title, visible: false)
        content.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: content.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        waitFor(title, visible: true)
    }
    @MainActor private func waitFor(_ title: XCUIElement, visible: Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (title.exists && title.isHittable) == visible
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }
    @MainActor private func launch(_ extra: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-reset-content-preferences"] + extra
        app.launch()
        return app
    }
}
