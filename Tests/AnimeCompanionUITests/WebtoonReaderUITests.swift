import XCTest

final class WebtoonReaderUITests: XCTestCase {
    @MainActor
    func testShortReaderEdgeSwipeCancelsAndFullSwipeReturnsToChapters() {
        let app = launch()
        openFirstTitle(app)
        app.buttons["manga-read"].tap()
        let page = app.images["webtoon-page-image-0"]
        XCTAssertTrue(page.waitForExistence(timeout: 20))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        let short = start.withOffset(CGVector(dx: 45, dy: 0))
        start.press(forDuration: 0.1, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.scrollViews["webtoon-canvas"].exists)
    }

    @MainActor
    func testLibraryLinkIsAtTheTopAndReaderCanJumpToASpecificPage() {
        let app = launch()
        openFirstTitle(app)
        let link = app.buttons["manga-link-to-library"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        XCTAssertTrue(link.isHittable, "Library linking must be reachable before scrolling through chapters")
        app.buttons["manga-read"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        app.buttons["webtoon-go-to-page"].tap()
        let field = app.alerts["Go to page"].textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + "3")
        app.alerts["Go to page"].buttons["Go"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-2"].waitForExistence(timeout: 15))
        let jumped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "3 / 8"), object: app.buttons["webtoon-go-to-page"])
        XCTAssertEqual(XCTWaiter.wait(for: [jumped], timeout: 10), .completed)
        XCTAssertTrue(app.buttons["webtoon-actions"].exists)
    }
    @MainActor
    func testClearingHistoryRequiresConfirmationAndKeepsSavedMangaAndProgress() {
        let app = launch()
        openFirstTitle(app)
        app.buttons["manga-save-title"].tap(); app.confirmSave()
        app.buttons["manga-read"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        app.scrollViews["webtoon-canvas"].swipeUp()
        showControls(app); app.buttons["webtoon-close"].tap()
        let progress = app.staticTexts["manga-reading-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        let savedProgress = progress.label
        app.terminate(); app.launch(); app.openReadingHistory()
        let clear = app.buttons["manga-clear-history"]
        XCTAssertTrue(clear.waitForExistence(timeout: 10)); XCTAssertTrue(clear.isEnabled)
        clear.tap()
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
        else {
            // iPad action popovers omit Cancel and dismiss on an outside tap.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.18)).tap()
        }
        XCTAssertTrue(clear.isEnabled, "Cancel must keep history")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "The Glass Harbor")).firstMatch.exists,
                      "Dismissal must keep the history entry")
        clear.tap(); app.buttons["Clear history"].tap()
        XCTAssertTrue(app.staticTexts["No reading history yet"].waitForExistence(timeout: 10))
        XCTAssertFalse(clear.isEnabled)
        capture("Cleared-History", app)
        app.terminate(); app.launch(); app.openReadingHistory()
        XCTAssertTrue(app.staticTexts["No reading history yet"].waitForExistence(timeout: 10))
        app.openMangaCollection("saved")
        let saved = app.buttons["manga-saved-title-0"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10)); saved.tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 10)); XCTAssertEqual(progress.label, savedProgress)
        XCTAssertTrue(app.buttons["manga-save-title"].label.contains("Saved series"))
        capture("Cleared-History-Keeps-Progress", app)
    }
    @MainActor
    func testHoldScrollingStopsOnReleaseAndSpeedCanBeChanged() {
        let app = launch()
        openFirstTitle(app)
        app.buttons["manga-read"].tap()
        let image = app.images["webtoon-page-image-0"]
        XCTAssertTrue(image.waitForExistence(timeout: 20))
        let canvas = app.scrollViews["webtoon-canvas"]
        XCTAssertEqual(app.buttons["webtoon-scroll-speed"].value as? String, "1×")
        app.buttons["webtoon-scroll-slower"].tap()
        XCTAssertEqual(app.buttons["webtoon-scroll-speed"].value as? String, "0.75×")
        app.buttons["webtoon-scroll-faster"].tap(); app.buttons["webtoon-scroll-faster"].tap()
        XCTAssertEqual(app.buttons["webtoon-scroll-speed"].value as? String, "1.25×")
        let initial = image.frame.minY
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 2.4)
        let slowDistance = initial - image.frame.minY
        if slowDistance <= 8 { capture("Hold-Did-Not-Scroll", app) }
        XCTAssertGreaterThan(slowDistance, 8, "Holding a page must scroll it\n" + app.debugDescription)
        let released = image.frame.minY
        let stopped = expectation(description: "Releasing the hold stops motion")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            XCTAssertEqual(image.frame.minY, released, accuracy: 3)
            stopped.fulfill()
        }
        wait(for: [stopped], timeout: 3)
        // Sliding down while holding goes faster, without opening anything.
        let hold = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        hold.press(forDuration: 0.8, thenDragTo: hold.withOffset(CGVector(dx: 0, dy: 330)), withVelocity: .default, thenHoldForDuration: 0.6)
        capture("Hold-Faster", app)
        showControls(app)
        openReaderSettings(app)
        XCTAssertEqual(app.sliders["webtoon-hold-speed-slider"].value as? String, "10×", app.debugDescription)
        capture("Reader-Speed-Settings", app)
        // The speed is remembered in the next session.
        app.navigationBars["Webtoon reader"].buttons["Done"].tap()
        app.buttons["webtoon-close"].tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 10))
        app.terminate(); app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 15))
        app.openMangaCollection("sources")
        openFirstTitle(app); app.buttons["manga-read"].tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 20))
        showControls(app)
        openReaderSettings(app)
        XCTAssertEqual(app.sliders["webtoon-hold-speed-slider"].value as? String, "10×")
        // The sheet opens at half height, with the row just below the screen. A short drag
        // snaps back, so pull the sheet to full height first, then nudge the list if needed.
        let holdSwitch = app.switches["webtoon-hold-to-scroll"], bar = app.navigationBars["Webtoon reader"]
        let grip = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.4))
        grip.press(forDuration: 0.05, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: -320)), withVelocity: .default, thenHoldForDuration: 0.2)
        for _ in 0..<10 {
            let row = holdSwitch.frame, tooHigh = row.minY < bar.frame.maxY + 8
            if !tooHigh, row.maxY < app.frame.maxY - 40, holdSwitch.isHittable { break }
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 1)).withOffset(CGVector(dx: 0, dy: 110))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: tooHigh ? 90 : -90)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(holdSwitch.isHittable, app.debugDescription)
        holdSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: holdSwitch)
        XCTAssertEqual(XCTWaiter.wait(for: [off], timeout: 5), .completed, "The switch must turn off\n" + app.debugDescription)
        app.navigationBars["Webtoon reader"].buttons["Done"].tap()
        let shown = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "webtoon-page-image-")).firstMatch
        XCTAssertTrue(shown.waitForExistence(timeout: 10))
        let disabled = shown.frame.minY
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 1.4)
        XCTAssertEqual(shown.frame.minY, disabled, accuracy: 3)
        capture("Hold-Scroll-Controls", app)
    }
    /// Back works from the middle of the page; scrolling, a slanted drag and a
    /// short one don't close the reader.
    @MainActor
    func testSwipingRightAnywhereGoesBackWithoutDisturbingScrolling() {
        let app = launch()
        openFirstTitle(app)
        app.buttons["manga-read"].tap()
        let image = app.images["webtoon-page-image-0"], canvas = app.scrollViews["webtoon-canvas"]
        XCTAssertTrue(image.waitForExistence(timeout: 20))
        func point(_ x: Double, _ y: Double) -> XCUICoordinate { canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        let top = image.frame.minY
        point(0.4, 0.7).press(forDuration: 0.05, thenDragTo: point(0.5, 0.4), withVelocity: .default, thenHoldForDuration: 0.2)
        XCTAssertTrue(canvas.exists)
        XCTAssertLessThan(image.frame.minY, top - 60, "A slanted drag scrolls")
        point(0.5, 0.5).press(forDuration: 0.05, thenDragTo: point(0.62, 0.5), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(canvas.waitForExistence(timeout: 3), "A short swipe springs back")
        XCTAssertEqual(canvas.frame.minX, 0, accuracy: 1)
        // Zoomed in, the same drag moves the page.
        point(0.5, 0.5).doubleTap()
        point(0.4, 0.5).press(forDuration: 0.05, thenDragTo: point(0.9, 0.5), withVelocity: .default, thenHoldForDuration: 0.1)
        XCTAssertTrue(canvas.exists, "Zoomed pages pan instead of closing")
        point(0.5, 0.5).doubleTap()
        let settled = expectation(description: "Zooming back out"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { settled.fulfill() }
        wait(for: [settled], timeout: 3)
        point(0.45, 0.6).press(forDuration: 0.05, thenDragTo: point(0.95, 0.6), withVelocity: .default, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 10))
        XCTAssertTrue(canvas.waitForNonExistence(timeout: 5))
    }
    /// A touch, a drag and a sheet interrupt auto-scroll without turning it off.
    @MainActor
    func testAutoScrollWaitsForTouchesAndSheetsThenContinues() {
        let app = launch()
        openFirstTitle(app)
        app.buttons["manga-read"].tap()
        let canvas = app.scrollViews["webtoon-canvas"], toggle = app.buttons["webtoon-auto-scroll-toggle"]
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        showControls(app)
        app.buttons["webtoon-scroll-slower"].tap(); app.buttons["webtoon-scroll-slower"].tap()
        toggle.tap()
        XCTAssertTrue(moves(app), "Auto-scroll starts")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 1.2, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(moves(app), "Letting go continues")
        // Resting a finger is a pause, not a tap.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 0.3)
        XCTAssertFalse(toggle.waitForExistence(timeout: 1.5), "Pausing must not open the controls")
        XCTAssertTrue(moves(app), "A pause continues")
        showControls(app)
        XCTAssertEqual(toggle.value as? String, "On")
        XCTAssertFalse(moves(app), "It waits while the controls are open")
        app.buttons["webtoon-scroll-speed"].tap()
        XCTAssertTrue(app.buttons["0.75×"].waitForExistence(timeout: 5)); app.buttons["0.75×"].tap()
        XCTAssertFalse(moves(app), "The controls are still open")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(moves(app), "Putting the controls away continues")
        showControls(app)
        app.buttons["webtoon-settings"].tap()
        XCTAssertTrue(app.navigationBars["Webtoon reader"].waitForExistence(timeout: 10))
        app.navigationBars["Webtoon reader"].buttons["Done"].tap()
        XCTAssertTrue(moves(app), "Closing the sheet continues")
        showControls(app)
        XCTAssertEqual(toggle.value as? String, "On")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "Off")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertFalse(moves(app))
    }
    /// Whether the pages move on their own over a second and a half.
    @MainActor private func moves(_ app: XCUIApplication) -> Bool {
        let pages = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "webtoon-page-image-"))
        guard pages.firstMatch.waitForExistence(timeout: 10) else { return false }
        let id = pages.allElementsBoundByIndex.last?.identifier ?? "", before = app.images[id].frame.minY
        let pause = expectation(description: "Watch the page"); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { pause.fulfill() }
        wait(for: [pause], timeout: 5)
        guard app.images[id].exists else { return true }
        return before - app.images[id].frame.minY > 8
    }
    @MainActor private func openReaderSettings(_ app: XCUIApplication) {
        app.buttons["webtoon-settings"].tap()
        XCTAssertTrue(app.navigationBars["Webtoon reader"].waitForExistence(timeout: 10))
        for _ in 0..<4 where !(app.sliders["webtoon-hold-speed-slider"].exists && app.switches["webtoon-hold-to-scroll"].exists) { app.swipeUp(velocity: .slow) }
    }
    @MainActor
    func testChapterRuntimeErrorIdentifiesSourceAndCanRetry() {
        let app = launch(chapterFailure: true)
        openFirstTitle(app)
        app.buttons["manga-read"].tap()
        let source = app.staticTexts["webtoon-error-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 15))
        XCTAssertEqual(source.label, "Glass House")
        let detail = app.staticTexts["webtoon-error-description"]
        XCTAssertTrue(detail.label.contains("kotlin.text.MatchGroupCollection"))
        XCTAssertTrue(app.buttons["webtoon-source-website"].exists)
        capture("Reader-Runtime-Error", app)
        app.buttons["Try again"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
    }
    @MainActor
    func testSourceSettingsSaveCancelResetAndRelaunch() {
        let app = launch()
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 15)); source.tap()
        openSourceSettings(app)
        app.buttons["source-setting-quality"].tap()
        let high = app.buttons["source-choice-high"]
        XCTAssertTrue(high.waitForExistence(timeout: 10)); high.tap()
        XCTAssertTrue(app.buttons["source-setting-quality"].label.contains("High"))
        let split = app.switches["source-setting-split"]
        XCTAssertTrue(split.waitForExistence(timeout: 10))
        split.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(split.value as? String, "1")
        capture("Source-Settings", app)
        app.buttons["source-settings-save"].tap()
        XCTAssertTrue(app.buttons["manga-title-0"].waitForExistence(timeout: 15))
        openSourceSettings(app)
        XCTAssertTrue(app.buttons["source-setting-quality"].label.contains("High"))
        XCTAssertEqual(app.switches["source-setting-split"].value as? String, "1")
        resetSourceSettings(app)
        app.buttons["source-settings-cancel"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 15))
        app.openMangaCollection("sources")
        XCTAssertTrue(source.waitForExistence(timeout: 15)); source.tap()
        openSourceSettings(app)
        XCTAssertTrue(app.buttons["source-setting-quality"].label.contains("High"))
        XCTAssertEqual(app.switches["source-setting-split"].value as? String, "1")
        resetSourceSettings(app)
        app.buttons["source-settings-save"].tap()
        openSourceSettings(app)
        XCTAssertTrue(app.buttons["source-setting-quality"].label.contains("Standard"))
        XCTAssertEqual(app.switches["source-setting-split"].value as? String, "0")
    }
    @MainActor
    func testCoverLibraryAndLongStripPositionSurviveRelaunch() {
        let app = launch()
        openFirstTitle(app)
        app.buttons["manga-save-title"].tap(); app.confirmSave()
        app.buttons["manga-read"].tap()
        let image = app.images["webtoon-page-image-0"]
        XCTAssertTrue(image.waitForExistence(timeout: 20))
        capture("Reader-Initial", app)
        let original = image.frame.minY
        let canvas = app.scrollViews["webtoon-canvas"]
        canvas.swipeUp()
        let scrolled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in image.frame.minY < original - 100 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [scrolled], timeout: 10), .completed)
        let expected = image.frame.minY
        showControls(app)
        app.buttons["webtoon-close"].tap()
        XCTAssertTrue(app.staticTexts["manga-reading-progress"].waitForExistence(timeout: 10))
        app.terminate(); app.launch()
        app.openMangaCollection("saved")
        let saved = app.buttons["manga-saved-title-0"]
        XCTAssertTrue(saved.waitForExistence(timeout: 15)); saved.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 15)); app.buttons["manga-read"].tap()
        XCTAssertTrue(image.waitForExistence(timeout: 20))
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(image.frame.minY - expected) < 130 && image.frame.minY < original - 50
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 15), .completed)
        capture("Reader-Restored-Strip-Position", app)
    }
    @MainActor
    func testFailedPageCanRetryAndReaderSettingsAndChapterPickerWork() {
        let app = launch(failure: true)
        openFirstTitle(app)
        app.buttons["manga-read"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        app.sliders["webtoon-page-scrubber"].adjust(toNormalizedSliderPosition: 5.0 / 7)
        let retry = app.buttons["webtoon-retry-5"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15)); retry.tap()
        XCTAssertTrue(app.images["webtoon-page-image-5"].waitForExistence(timeout: 20))
        let counter = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "6 / 8"),
            object: app.buttons["webtoon-go-to-page"])
        XCTAssertEqual(XCTWaiter.wait(for: [counter], timeout: 5), .completed)
        showControls(app)
        app.buttons["webtoon-settings"].tap()
        let padding = app.sliders["webtoon-side-padding"]
        XCTAssertTrue(padding.waitForExistence(timeout: 10)); padding.adjust(toNormalizedSliderPosition: 0.4)
        capture("Reader-Settings", app)
        app.navigationBars["Webtoon reader"].buttons["Done"].tap()
        app.buttons["webtoon-chapters"].tap()
        let chapter = app.buttons["webtoon-choose-chapter-1"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 10)); chapter.tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["webtoon-chapters"].label.contains("Chapter 2"))
        capture("Reader-Next-Chapter", app)
    }
    @MainActor
    func testFailedTargetDoesNotReplaceLastReadablePosition() {
        let app = launch(failure: true)
        openFirstTitle(app)
        app.buttons["manga-read"].tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20))
        app.sliders["webtoon-page-scrubber"].adjust(toNormalizedSliderPosition: 5.0 / 7)
        XCTAssertTrue(app.buttons["webtoon-retry-5"].waitForExistence(timeout: 15))
        showControls(app)
        app.buttons["webtoon-close"].tap()
        let position = app.staticTexts["manga-reading-progress"]
        XCTAssertTrue(position.waitForExistence(timeout: 10))
        XCTAssertTrue(position.label.contains("Page 1 of 8"))
    }
    /// Touch and hold on a saved series used to end the app. Its actions must
    /// show, Select must start selecting with the floating bar, and the link
    /// picker must open from the same menu.
    @MainActor
    func testSavedSeriesTouchAndHoldShowsItsActionsAndSelects() {
        let app = launch()
        // Saves from the title's header, which doesn't wait for chapters to load.
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        let title = app.buttons["manga-title-0"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), app.debugDescription); title.tap()
        let save = app.buttons["manga-save-title"]
        XCTAssertTrue(save.waitForExistence(timeout: 20), app.debugDescription)
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 20), .completed); save.tap(); app.confirmSave()
        let savedLabel = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Saved series'"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [savedLabel], timeout: 20), .completed, app.debugDescription)
        app.terminate(); app.launch()
        app.openMangaCollection("saved")
        let saved = app.buttons["manga-saved-title-0"]
        XCTAssertTrue(saved.waitForExistence(timeout: 20), app.debugDescription)
        capture("Saved-Before-Hold", app)
        saved.press(forDuration: 1.5)
        let remove = app.buttons["Remove from saved"]
        let shown = remove.waitForExistence(timeout: 10)
        XCTAssertEqual(app.state, .runningForeground, "Touch and hold must not end the app")
        XCTAssertTrue(shown, "Touch and hold must show the series actions\n" + app.debugDescription)
        capture("Saved-Context-Menu", app)
        app.buttons["Select series"].tap()
        let selecting = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Done'"), object: app.buttons["saved-series-select"])
        XCTAssertEqual(XCTWaiter.wait(for: [selecting], timeout: 10), .completed, "Select series must start selecting\n" + app.debugDescription)
        let done = app.buttons["saved-selection-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), "Select must show the floating selection bar\n" + app.debugDescription)
        XCTAssertFalse(app.buttons["saved-selection-link"].isEnabled, "One series can't be linked on its own")
        XCTAssertTrue(app.buttons["saved-selection-remove"].isEnabled)
        capture("Saved-Selecting", app)
        done.tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.press(forDuration: 1.5)
        let linkAction = app.buttons["Link with another series…"]
        XCTAssertTrue(linkAction.waitForExistence(timeout: 10)); linkAction.tap()
        XCTAssertTrue(app.navigationBars["Link a series"].waitForExistence(timeout: 10), "The link picker must open from the menu")
        capture("Saved-Link-Picker", app)
        app.navigationBars["Link a series"].buttons["Cancel"].tap()
        XCTAssertEqual(app.state, .runningForeground)
    }
    @MainActor private func launch(failure: Bool = false, chapterFailure: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-webtoon-preview", "--ui-webtoon-session", UUID().uuidString] + SavedSeriesView.everySeries + SavedSeriesView.everyCategory
        if failure { app.launchArguments.append("--ui-webtoon-failed-page") }
        if chapterFailure { app.launchArguments.append("--ui-webtoon-chapter-runtime-error") }
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 15))
        app.openMangaCollection("sources")
        return app
    }
    @MainActor private func openFirstTitle(_ app: XCUIApplication) {
        let source = app.buttons["manga-source-preview-en"]
        XCTAssertTrue(source.waitForExistence(timeout: 15)); source.tap()
        let title = app.buttons["manga-title-0"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        capture("Cover-Catalog", app); title.tap()
        XCTAssertTrue(app.buttons["manga-read"].waitForExistence(timeout: 15))
        capture("Title-And-Chapters", app)
    }
    @MainActor private func openSourceSettings(_ app: XCUIApplication) {
        let settings = app.buttons["manga-source-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15)); settings.tap()
        XCTAssertTrue(app.buttons["source-setting-quality"].waitForExistence(timeout: 15))
    }
    @MainActor private func resetSourceSettings(_ app: XCUIApplication) {
        let reset = app.buttons["source-settings-reset"]
        for _ in 0..<3 where !reset.isHittable { app.swipeUp() }
        XCTAssertTrue(reset.isHittable); reset.tap()
    }
    @MainActor private func showControls(_ app: XCUIApplication) {
        if !app.buttons["webtoon-close"].exists { app.scrollViews["webtoon-canvas"].tap() }
        XCTAssertTrue(app.buttons["webtoon-close"].waitForExistence(timeout: 5))
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "Webtoon-\(name)"; a.lifetime = .keepAlways; add(a)
    }
}
