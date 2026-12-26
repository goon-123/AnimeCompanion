import XCTest
import UIKit

final class ExperienceRedesignUITests: XCTestCase {
    @MainActor private func launch(dark: Bool = false, largeText: Bool = false, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-redesign-preview"]
        app.launchArguments += extra
        if dark { app.launchArguments.append("--ui-redesign-dark") }
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 20))
        return app
    }
    @MainActor private func capture(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = title; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        app.revealInContent(element)
        XCTAssertTrue(element.isHittable); element.tap()
    }
    /// Picks a search scope and proves it was picked. On iPhone the row runs past
    /// the screen's edge, so bring the chip fully on screen first.
    @MainActor private func choose(_ scope: String, in app: XCUIApplication) {
        let chip = app.buttons["search-scope-" + scope]
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        for _ in 0..<4 where chip.frame.maxX > app.frame.maxX - 8 {
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.7, dy: chip.frame.midY))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -140, dy: 0)))
        }
        chip.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: chip)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed, "\(scope) wasn't selected at \(chip.frame)")
    }
    @MainActor func testHomeAndScopedSearchOpenTheExistingNativeDetails() {
        let app = launch()
        XCTAssertTrue(app.buttons["home-watch-1"].waitForExistence(timeout: 15))
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "companion-sidebar").firstMatch.exists)
        } else {
            XCTAssertTrue(app.tabBars.buttons["Home"].exists)
            XCTAssertFalse(app.tabBars.buttons["Schedule"].exists)
        }
        capture("Redesign-Home-Light")
        app.buttons["home-toolbar-search"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["search-scope-catalogs"].isSelected, "Home searches all catalogs")
        search.tap(); search.typeText("harbor\n")
        XCTAssertTrue(app.buttons["explore-story-anilist:1"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["explore-story-mangabaka:73"].waitForExistence(timeout: 15))
        capture("Redesign-Unified-Search")
        choose("manga", in: app)
        XCTAssertTrue(app.buttons["explore-story-mangabaka:73"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["explore-story-anilist:1"].waitForNonExistence(timeout: 5))
        choose("novels", in: app)
        let novel = app.buttons["explore-story-mangabaka:74"]
        XCTAssertTrue(novel.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["explore-story-mangabaka:73"].waitForNonExistence(timeout: 5))
        tap(novel, in: app)
        XCTAssertTrue(app.buttons["mangabaka-series-cover"].waitForExistence(timeout: 15))
        capture("Redesign-Novel-Detail")
        XCTAssertTrue(app.staticTexts["mangabaka-series-title"].exists)
    }
    @MainActor func testHomeSectionsPersistAndHiddenScheduleRemainsReachable() {
        let app = launch(dark: true)
        app.buttons["home-customize"].tap()
        let done = app.buttons["home-finish-editing"], reading = app.buttons["home-remove-reading"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        tap(reading, in: app)
        XCTAssertTrue(reading.waitForNonExistence(timeout: 5))
        done.tap()
        app.terminate(); app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }; app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 15)); app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-remove-watching"].waitForExistence(timeout: 5))
        XCTAssertFalse(reading.exists, "A widget taken off Home stays off")
        tap(app.buttons["home-restore"], in: app)
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Restore the default Home", "home-restore")).firstMatch.tap()
        app.revealInContent(reading, upward: false)
        done.tap()
        capture("Redesign-Home-Dark")
        tap(app.buttons["home-open-schedule"], in: app)
        XCTAssertTrue(app.buttons["schedule-week"].waitForExistence(timeout: 15))
        // iPad shortens the back button when its bar is full.
        app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Home", "Back"])).firstMatch.tap()
        tap(app.buttons["home-sources"], in: app)
        XCTAssertTrue(app.buttons["playback-settings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["seanime-settings"].exists)
        XCTAssertTrue(app.buttons["settings-torbox"].exists)
        capture("Redesign-Sources-Directory")
    }
    @MainActor func testSavedLibraryViewRestoresFiltersAndSurvivesRelaunch() {
        let app = launch()
        app.appTab("My Library").tap()
        app.revealLibraryControl("library-saved-views").tap(); app.buttons["library-save-view"].tap()
        // Its label goes on with what it remembers.
        let view = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Evening queue'")).firstMatch
        let alert = app.alerts["Save library view"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5)); alert.textFields.firstMatch.typeText("Evening queue"); alert.buttons["Save"].tap()
        XCTAssertTrue(view.waitForExistence(timeout: 5))
        app.navigationBars["Saved views"].buttons.firstMatch.tap(); app.closeLibraryControls()
        if XCUIApplication.isPhone { app.openLibraryList("combined-library-status-planned") }
        else {
        // The statuses are a row at the bottom that scrolls sideways.
        let planned = app.buttons["combined-library-status-planned"]
        XCTAssertTrue(planned.waitForExistence(timeout: 10))
        for _ in 0..<4 where !planned.isHittable {
            let row = app.coordinate(withNormalizedOffset: .zero), y = planned.frame.midY, width = app.frame.width
            row.withOffset(CGVector(dx: width * 0.7, dy: y)).press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: width * 0.4, dy: y)),
                                                                  withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        planned.tap(); XCTAssertTrue(planned.isSelected)
        }
        app.revealLibraryControl("library-saved-views").tap(); view.tap()
        if XCUIApplication.isPhone { XCTAssertTrue(app.navigationBars["In progress"].waitForExistence(timeout: 10), app.debugDescription) }
        else { XCTAssertTrue(app.buttons["combined-library-status-active"].isSelected) }
        capture("Redesign-Library-Saved-View")
        app.terminate(); app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }; app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 15)); app.appTab("My Library").tap()
        app.revealLibraryControl("library-saved-views").tap()
        XCTAssertTrue(view.waitForExistence(timeout: 5))
    }
    @MainActor func testSwitchingDestinationsKeepsSearchAndResults() {
        let app = launch()
        app.buttons["home-toolbar-search"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10)); search.tap(); search.typeText("harbor\n")
        XCTAssertTrue(app.buttons["explore-story-anilist:1"].waitForExistence(timeout: 15))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-controls"].waitForExistence(timeout: 10))
        app.appTab("Home").tap()
        XCTAssertTrue(search.waitForExistence(timeout: 10), "The search left open on Home must still be there\n" + app.debugDescription)
        XCTAssertTrue((search.value as? String ?? "").contains("harbor"))
        XCTAssertTrue(app.buttons["explore-story-anilist:1"].exists)
        capture("Redesign-Retained-Search")
    }
    @MainActor func testSearchingLibraryDuringHomeSyncCompletesEveryPage() {
        let app = launch(extra: ["--ui-library-controls-preview", "--ui-home-library-delay", "--ui-account-hidden-library"])
        // The sync takes 15 seconds; a slow launch can outlast its notice.
        let more = app.buttons["home-picture-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 25), app.debugDescription)
        XCTAssertFalse(app.appTab("My Library").exists)
        // It comes after the last small cover.
        let covers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home-picture-cover-'"))
        for _ in 0..<6 where !more.isHittable { covers.allElementsBoundByIndex.last { $0.isHittable }?.swipeLeft() }
        more.tap()
        let search = app.openLibrarySearch("combined-library-search")
        search.tap(); search.typeText("Zinnia\n")
        let lastPage = app.descendants(matching: .any).matching(identifier: "combined-entry-mangabaka:807").firstMatch
        XCTAssertTrue(lastPage.waitForExistence(timeout: 40), "The full library must finish without tapping Continue syncing after Home's first-page request")
        capture("Redesign-Library-After-Home-Sync")
    }
    @MainActor func testLargeTextAndIPadLandscapeKeepPrimaryActionsAvailable() {
        let app = launch(dark: true, largeText: true)
        capture("Redesign-Home-Large-Text")
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 10), .completed)
            capture("Redesign-iPad-Landscape-Large-Text")
        }
        XCTAssertTrue(app.buttons["home-customize"].exists)
        app.buttons["home-toolbar-search"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
    }
}
