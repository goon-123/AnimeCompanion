import XCTest
import UIKit

final class LibraryCustomizationUITests: XCTestCase {
    @MainActor private func launch(failedPage: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview",
            "--ui-webtoon-preview", "--ui-webtoon-session", UUID().uuidString]
        if failedPage { app.launchArguments.append("--ui-webtoon-failed-page") }
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        return app
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor private func tapWhenVisible(_ item: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 {
            if item.exists && item.isHittable { break }
            // Settings is a centered sheet on iPad. Swiping the whole app can
            // miss the sheet entirely, and offscreen Form rows are virtualized.
            if app.collectionViews.count > 0 { app.collectionViews.element(boundBy: app.collectionViews.count - 1).swipeUp() }
            else { app.swipeUp() }
        }
        XCTAssertTrue(item.waitForExistence(timeout: 5)); XCTAssertTrue(item.isHittable)
        if item.elementType == .switch {
            let oldValue = item.value as? String
            // SwiftUI exposes a row-sized accessibility Switch containing the
            // actual UISwitch. A trailing row coordinate can hit the reorder
            // handle instead, so use the innermost native control's bounds.
            let control = item.descendants(matching: .switch).allElementsBoundByIndex.last ?? item
            control.tap()
            if item.value as? String == oldValue {
                capture("Unchanged-Switch-" + item.identifier, app)
                let hierarchy = XCTAttachment(string: app.debugDescription)
                hierarchy.name = "Unchanged switch hierarchy"; hierarchy.lifetime = .keepAlways; add(hierarchy)
            }
        }
        else { item.tap() }
    }
    @MainActor func testCombinedGridCoverLayoutAndSourceSearchWithMangaTabHidden() {
        let app = launch()
        XCTAssertFalse(app.appTab("Manga").exists)
        app.appTab("My Library").tap()
        let picker = app.segmentedControls["library-media-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        XCTAssertTrue(picker.buttons["All"].isSelected)
        let search = app.textFields["combined-library-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        capture("Combined-Library-Grid", app)
        search.tap(); search.typeText("Archivist\n")
        let entry = app.buttons["combined-entry-mangabaka:73"]
        tapWhenVisible(entry, in: app)
        let cover = app.buttons["mangabaka-series-cover"], title = app.staticTexts["mangabaka-series-title"]
        XCTAssertTrue(cover.waitForExistence(timeout: 15)); XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertGreaterThanOrEqual(cover.frame.width, 100)
        if app.frame.width < 650 {
            XCTAssertGreaterThan(title.frame.minX, cover.frame.maxX)
            XCTAssertLessThan(cover.frame.width, 180)
        } else { XCTAssertGreaterThan(title.frame.minX, cover.frame.maxX) }
        capture("Series-Compact-Cover", app)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(cover.waitForExistence(timeout: 10)); capture("Series-Wide-Cover", app)
            XCUIDevice.shared.orientation = .portrait
        }
        let source = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Find a reading source")).firstMatch
        tapWhenVisible(source, in: app)
        XCTAssertTrue(app.textFields["manga-search-title"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.appTab("Manga").exists, "A source handoff must keep the Manga tab hidden")
        capture("Reading-Source-Without-Manga-Tab", app)
    }
    @MainActor func testReadingGridListAndTabChangesPersistWithoutDismissingSettingsEarly() {
        let app = launch()
        app.appTab("My Library").tap()
        let media = app.segmentedControls["library-media-picker"]
        // Often the first launch on a new simulator, where a tap alone took a minute on iPad.
        XCTAssertTrue(media.waitForExistence(timeout: 60), app.debugDescription); media.buttons.element(boundBy: 2).tap()
        let layout = app.segmentedControls["reading-library-layout"]
        XCTAssertTrue(layout.waitForExistence(timeout: 15)); layout.buttons.element(boundBy: 0).tap()
        capture("Reading-Library-Grid", app)
        layout.buttons.element(boundBy: 1).tap(); capture("Reading-Library-List", app)
        app.buttons["Library options"].tap()
        let settings = app.buttons["Account & settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5)); settings.tap()
        tapWhenVisible(app.buttons["settings-personalization"], in: app)
        let titles = app.segmentedControls["card-title-placement"]
        let form = app.collectionViews.element(boundBy: app.collectionViews.count - 1)
        for _ in 0..<6 where !(titles.exists && titles.isHittable) { form.swipeUp() }
        XCTAssertTrue(titles.waitForExistence(timeout: 5), "Card titles must be in Appearance & layout")
        capture("Appearance-Card-Titles", app)
        for _ in 0..<6 where !app.buttons["settings-bottom-tabs"].isHittable { form.swipeDown() }
        tapWhenVisible(app.buttons["settings-bottom-tabs"], in: app)
        let explore = app.switches["tab-visible-explore"], library = app.switches["tab-visible-library"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        XCTAssertFalse(app.switches["tab-visible-manga"].exists)
        tapWhenVisible(explore, in: app); XCTAssertEqual(explore.value as? String, "0")
        tapWhenVisible(explore, in: app); XCTAssertEqual(explore.value as? String, "1")
        tapWhenVisible(library, in: app); XCTAssertEqual(library.value as? String, "0")
        XCTAssertTrue(app.navigationBars["Navigation"].exists, "Editing visibility must not tear down the Settings sheet")
        capture("Customize-Bottom-Tabs", app)
        app.navigationBars["Navigation"].buttons["Appearance & layout"].tap()
        app.navigationBars["Appearance & layout"].buttons["Settings"].tap()
        app.navigationBars["Settings"].buttons["Done"].tap()
        XCTAssertTrue(app.appTab("Explore").waitForExistence(timeout: 15)); XCTAssertFalse(app.appTab("My Library").exists)
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }
        app.launch()
        XCTAssertTrue(app.appTab("Explore").waitForExistence(timeout: 20)); XCTAssertFalse(app.appTab("My Library").exists)
        capture("Saved-Tab-Visibility", app)
    }
    @MainActor private func openReader(_ app: XCUIApplication) -> XCUIElement {
        app.openMangaCollection("sources")
        tapWhenVisible(app.buttons["manga-source-preview-en"], in: app)
        tapWhenVisible(app.buttons["manga-title-0"], in: app)
        tapWhenVisible(app.buttons["manga-read"], in: app)
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        return app.scrollViews["webtoon-canvas"]
    }
    @MainActor private func chapter(_ canvas: XCUIElement) -> String { canvas.value as? String ?? "" }
    @MainActor private func launchReader() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-customization-preview", "--ui-webtoon-preview",
                               "--ui-open-reader", "--ui-webtoon-session", UUID().uuidString]
        app.launch()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 30))
        return app
    }
    @MainActor func testNextStartsAtFirstPageAfterRevisitingChapter() {
        let app = launchReader()
        let canvas = app.scrollViews["webtoon-canvas"]
        let slider = app.sliders["webtoon-page-scrubber"]
        let counter = app.buttons["webtoon-go-to-page"]
        let next = app.buttons["webtoon-next-chapter"]
        func waitForChapter(_ number: Int, page: Int) {
            let chapter = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value ENDSWITH %@", "/chapter/\(number)"), object: canvas)
            let position = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "\(page) / 3"), object: counter)
            XCTAssertEqual(XCTWaiter.wait(for: [chapter, position], timeout: 15), .completed)
            XCTAssertTrue(app.images["webtoon-page-image-\(page - 1)"].waitForExistence(timeout: 10))
        }
        let firstY = app.images["webtoon-page-image-0"].frame.minY
        next.tap()
        waitForChapter(2, page: 1)
        slider.adjust(toNormalizedSliderPosition: 0.5)
        waitForChapter(2, page: 2)
        app.buttons["webtoon-previous-chapter"].tap()
        waitForChapter(1, page: 1)
        slider.adjust(toNormalizedSliderPosition: 0.5)
        waitForChapter(1, page: 2)
        next.tap()
        waitForChapter(2, page: 1)
        XCTAssertEqual(app.images["webtoon-page-image-0"].frame.minY, firstY, accuracy: 3)
    }
    @MainActor func testPresentedReaderHoldAndRelease() {
        let app = launchReader()
        let slider = app.sliders["webtoon-page-scrubber"]
        slider.adjust(toNormalizedSliderPosition: 0.5)
        let page = app.images["webtoon-page-image-1"]
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        let start = page.frame.minY
        app.scrollViews["webtoon-canvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            .press(forDuration: 2)
        let released = page.frame.minY
        XCTAssertGreaterThan(start - released, 12)
        let stopped = expectation(description: "Releasing the page stops scrolling")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            XCTAssertEqual(page.frame.minY, released, accuracy: 3)
            stopped.fulfill()
        }
        wait(for: [stopped], timeout: 5)
    }
    @MainActor func testAutoScrollAdvancesThroughPresentedReader() {
        let app = launchReader(), canvas = app.scrollViews["webtoon-canvas"]
        XCTAssertTrue(chapter(canvas).hasSuffix("/chapter/1"))
        app.sliders["webtoon-page-scrubber"].adjust(toNormalizedSliderPosition: 0.5)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["webtoon-scroll-speed"].waitForExistence(timeout: 20))
        app.buttons["webtoon-scroll-speed"].tap()
        // Right after coming back to the app, the first tap can land before the controls take touches.
        let four = app.buttons["4×"]
        if !four.waitForExistence(timeout: 5) { app.buttons["webtoon-scroll-speed"].tap() }
        XCTAssertTrue(four.waitForExistence(timeout: 5), app.debugDescription); four.tap()
        let toggle = app.buttons["webtoon-auto-scroll-toggle"]
        toggle.tap()
        let enteredNext = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value ENDSWITH %@", "/chapter/2"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [enteredNext], timeout: 25), .completed)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "A quick tap opens the controls")
        XCTAssertEqual(toggle.value as? String, "On")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "Off")
    }
    @MainActor func testScrollingCrossesChapterBoundaryInBothDirections() {
        let app = launchReader(), canvas = app.scrollViews["webtoon-canvas"]
        XCTAssertTrue(chapter(canvas).hasSuffix("/chapter/1"))
        swipeThrough("/chapter/2", canvas: canvas)
        XCTAssertFalse(app.buttons["webtoon-end-action"].exists)
        capture("Continuous-Chapter-2", app)
        for _ in 0..<10 where !chapter(canvas).hasSuffix("/chapter/1") { canvas.swipeDown(velocity: .slow) }
        XCTAssertTrue(chapter(canvas).hasSuffix("/chapter/1"), "The preceding chapter should still be above the current chapter")
        swipeThrough("/chapter/2", canvas: canvas)
        swipeThrough("/chapter/3", canvas: canvas)
    }
    @MainActor func testAnImageFailureLeavesTheNextChapterScrollable() {
        let app = launch(failedPage: true), canvas = openReader(app)
        swipeThrough("/chapter/2", canvas: canvas)
        XCTAssertFalse(app.buttons["webtoon-end-action"].exists)
        capture("Continuous-Chapter-After-Missing-Image", app)
    }
    @MainActor private func swipeThrough(_ chapterURL: String, canvas: XCUIElement) {
        for _ in 0..<20 where !chapter(canvas).hasSuffix(chapterURL) { canvas.swipeUp(velocity: .slow) }
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (canvas.value as? String ?? "").hasSuffix(chapterURL)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: 10), .completed)
    }
}
