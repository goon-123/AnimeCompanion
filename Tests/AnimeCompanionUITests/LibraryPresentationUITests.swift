import XCTest
import UIKit

/// Owned long-title and unknown-total fixtures; no real sessions or library writes.
final class LibraryPresentationUITests: XCTestCase {
    @MainActor func testListAndGridKeepProgressGenresAndSavedLayoutInDark() { listAndGridKeepProgressGenresAndSavedLayout("dark") }
    @MainActor func testListAndGridKeepProgressGenresAndSavedLayoutInLight() { listAndGridKeepProgressGenresAndSavedLayout("light") }
    /// One test for each appearance: both together pass ten minutes on a slow Mac.
    @MainActor private func listAndGridKeepProgressGenresAndSavedLayout(_ appearance: String) {
        let app = launch(extra: ["-appearance.scheme.v1", appearance])
        let entry = app.buttons["library-entry-1"]
        for layout in ["List", "Grid"] {
            app.chooseLibraryLayout(layout)
            app.revealInContent(entry)
            XCTAssertTrue(entry.label.contains("The Archivist Who Woke Up in Another World"))
            app.assertLibraryProgress(1, watched: 8, of: 26, layout: layout)
            XCTAssertFalse(app.buttons["library-watch-1"].exists)
            XCTAssertFalse(app.buttons["library-next-1"].exists)
            assertInsideLibrary(entry, app: app)
            capture("\(appearance)-\(layout)")
            if layout == "List" {
                let genres = app.descendants(matching: .any).matching(identifier: "library-genres-1").firstMatch
                app.revealInContent(genres)
                XCTAssertTrue(genres.buttons["genre-1-Action"].isHittable)
                XCTAssertTrue(genres.buttons["genre-1-Sci-Fi"].exists)
                // The full-height artwork remains part of the detail
                // target; genre buttons remain independently tappable.
                entry.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.85)).tap()
                XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 15))
                app.returnToBrowsing()
                XCTAssertTrue(entry.waitForExistence(timeout: 10))
            }
        }
        // Opening a card must still navigate to details, without changing progress.
        entry.tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 15))
        app.returnToBrowsing()
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        app.assertLibraryProgress(1, watched: 8, of: 26, layout: "Grid")
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }
        app.launch(); app.appTab("My Library").tap()
        app.assertLibraryLayout("Grid")
        app.terminate()
    }

    @MainActor func testProfileButtonStaysInsideHeaderAndOpensAccountSwitcher() {
        let app = launch()
        let profile = app.buttons["account-switcher"]
        // The page's name stands over the list; covers go up to the screen's edge instead.
        let title = app.staticTexts["My Library"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(profile.frame.width, 44)
        XCTAssertGreaterThanOrEqual(profile.frame.height, 44)
        if title.exists { XCTAssertFalse(profile.frame.intersects(title.frame)) }
        XCTAssertFalse(profile.frame.intersects(app.buttons["library-controls"].frame))
        capture("Header-Profile")
        profile.tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["account-switch-anilist"].exists)
        app.navigationBars["Accounts"].buttons["Done"].tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(profile.isHittable)
            if title.exists { XCTAssertFalse(profile.frame.intersects(title.frame)) }
            capture("Header-Profile-Landscape")
            XCUIDevice.shared.orientation = .portrait
        }
    }

    @MainActor func testAccessibilityTextAndUnknownEpisodeTotalsStayWithinLibrary() {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let entry = app.buttons["library-entry-1"]
        for layout in ["Grid", "List"] {
            app.chooseLibraryLayout(layout)
            app.revealInContent(entry)
            app.assertLibraryProgress(1, watched: 8, of: 26, layout: layout)
            assertInsideLibrary(entry, app: app)
            capture("Accessibility-\(layout)")
        }
        let search = app.openLibrarySearch()
        search.tap(); search.typeText("Uncharted\n")
        let unknown = app.buttons["library-entry-990105"]
        XCTAssertTrue(unknown.waitForExistence(timeout: 10)); app.revealInContent(unknown)
        XCTAssertTrue(unknown.label.contains("Watched 2/?"))
        XCTAssertTrue(unknown.label.contains("Next: Ep 3"))
        assertInsideLibrary(unknown, app: app)
        capture("Accessibility-Unknown-Total")
    }

    @MainActor private func launch(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-library-design-preview", "--ui-reset-content-preferences"] + extra
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 25))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 15))
        return app
    }
    @MainActor private func assertInsideLibrary(_ element: XCUIElement, app: XCUIApplication) {
        let pane = app.scrollViews["library-scroll"].frame
        XCTAssertGreaterThanOrEqual(element.frame.minX, pane.minX)
        XCTAssertLessThanOrEqual(element.frame.maxX, pane.maxX)
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Library-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
