import XCTest
import UIKit

/// Short offline checks for Explore controls and the cinematic series destinations.
final class ExploreWidgetFixUITests: XCTestCase {
    @MainActor func testSeriesOpensEpisodesFirstAndCommentsHaveTwoDestinations() {
        let app = launch()
        app.revealInContent(app.pictureTitle(1)); app.pictureTitle(1).tap()
        let comments = app.buttons["detail-floating-comments"]
        XCTAssertTrue(comments.waitForExistence(timeout: 15))
        capture("Series-Cinematic-Header")
        let moreInfo = app.buttons["More Info"]
        for _ in 0..<8 {
            if moreInfo.exists && moreInfo.isHittable { break }
            app.scrollViews["anime-detail-scroll"].swipeUp()
        }
        XCTAssertTrue(moreInfo.isHittable)
        XCTAssertTrue(app.buttons["Episodes"].isSelected, "Episodes must be the initial tab")
        moreInfo.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "series-info-tab").firstMatch.waitForExistence(timeout: 10))
        capture("Series-More-Info")
        comments.tap()
        let tabs = app.segmentedControls["series-community-tabs"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        XCTAssertTrue(tabs.buttons["Series Reviews"].exists)
        XCTAssertTrue(tabs.buttons["Episode Comments"].exists)
        capture("Series-Reviews-And-Comments")
    }
    @MainActor func testAddWidgetAndShortcutNavigationStayEnabledWhileReordering() {
        let app = launch()
        openCustomizer(app)
        let add = app.buttons["explore-add-widgets"]
        XCTAssertTrue(add.isEnabled, "Reorder mode must not disable adding widgets")
        XCTAssertTrue(add.isHittable); add.tap()
        XCTAssertTrue(app.navigationBars["Add widgets"].waitForExistence(timeout: 10))
        let quickAccess = app.buttons["explore-add-featureLinks"]
        XCTAssertTrue(quickAccess.waitForExistence(timeout: 10)); XCTAssertTrue(quickAccess.isEnabled)
        quickAccess.tap()
        XCTAssertFalse(quickAccess.exists, "The added widget should become a checkmark")
        app.navigationBars["Add widgets"].buttons.firstMatch.tap()
        let shortcuts = app.buttons["explore-widget-shortcuts"]
        revealInEditor(shortcuts, app)
        XCTAssertTrue(shortcuts.isEnabled); shortcuts.tap()
        XCTAssertTrue(app.navigationBars["Shortcuts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "home-shortcut-calendar").firstMatch.exists)
        capture("Explore-Shortcut-Picker-Enabled")
        app.navigationBars["Shortcuts"].buttons.firstMatch.tap()
        app.navigationBars["Customize Explore"].buttons["Done"].tap()

        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }
        app.launch()
        XCTAssertTrue(app.buttons["explore-customize"].waitForExistence(timeout: 20))
        openCustomizer(app)
        let toggle = app.switches["explore-visible-widget.featureLinks"]
        revealInEditor(toggle, app)
        XCTAssertEqual(toggle.value as? String, "1", "The added widget must survive relaunch")
        capture("Explore-Added-Widget-Persisted")
    }

    @MainActor func testSpotlightHasNoTopGapAndHiddenSpotlightKeepsRowsBelowTheHeader() throws {
        guard !XCUIApplication.isPhone else { throw XCTSkip("Explore has no picture on iPhone") }
        let app = launch()
        assertNoSpotlightGap(app)
        capture("Explore-Spotlight-No-Top-Gap")
        openCustomizer(app)
        let spotlight = app.switches["explore-visible-catalog.spotlight"]
        setSpotlight(spotlight, to: "0")
        app.navigationBars["Customize Explore"].buttons["Done"].tap()
        // The season, dub and genre chips come first, then the rows.
        let first = app.buttons["explore-season"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let header = element("explore-media-switch", app)
        // The editor may still be sliding away.
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: first)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 8), .completed,
                       "First chip \(first.frame), header \(header.frame), page \(app.scrollViews["explore-scroll"].frame)\n" + app.debugDescription)
        XCTAssertGreaterThanOrEqual(first.frame.minY, header.frame.maxY - 1,
            "Without the picture the page starts below the fixed header")
        XCTAssertFalse(element("explore-picture", app).exists)
        capture("Explore-Hidden-Spotlight-Safe-Header")
        openCustomizer(app)
        setSpotlight(spotlight, to: "1")
        app.navigationBars["Customize Explore"].buttons["Done"].tap()
        assertNoSpotlightGap(app)
    }
    /// The outer element covers the whole row, where a tap may do nothing; the
    /// switch itself is inside it.
    @MainActor private func setSpotlight(_ spotlight: XCUIElement, to value: String) {
        XCTAssertTrue(spotlight.waitForExistence(timeout: 10))
        (spotlight.descendants(matching: .switch).allElementsBoundByIndex.last ?? spotlight).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: spotlight)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed,
                       "Spotlight's switch must turn to \(value). Frame \(spotlight.frame)\n" + XCUIApplication().debugDescription)
    }

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-catalog-loading-preview", "--ui-reset-content-preferences"]
        app.launch()
        XCTAssertTrue(app.buttons["explore-customize"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.pictureTitle(1).waitForExistence(timeout: 25))
        return app
    }
    @MainActor private func openCustomizer(_ app: XCUIApplication) {
        app.buttons["explore-customize"].tap()
        app.tapMenuItem("Customize Explore")
        XCTAssertTrue(app.navigationBars["Customize Explore"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["explore-add-widgets"].exists)
    }
    @MainActor private func assertNoSpotlightGap(_ app: XCUIApplication) {
        let picture = element("explore-picture", app)
        XCTAssertTrue(picture.waitForExistence(timeout: 15))
        let header = element("explore-media-switch", app)
        XCTAssertGreaterThan(picture.frame.height, 300)
        XCTAssertLessThanOrEqual(picture.frame.minY, header.frame.maxY + 1,
            "The picture must touch or extend behind the fixed header")
    }
    @MainActor private func element(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    @MainActor private func revealInEditor(_ item: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<8 {
            if item.exists && item.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(item.exists); XCTAssertTrue(item.isHittable)
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
