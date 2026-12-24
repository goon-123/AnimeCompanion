import XCTest
import UIKit

/// Home's editor, gallery and widget settings, and that what they save survives a relaunch.
final class HomeRedesignUITests: XCTestCase {
    @MainActor private func launch(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-redesign-preview"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 20), app.debugDescription)
        return app
    }
    @MainActor private func relaunch(_ app: XCUIApplication) {
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }
        app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 20), app.debugDescription)
    }
    @MainActor private func capture(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = title; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    @MainActor private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        app.revealInContent(element); element.tap()
    }

    /// The styles are a row that scrolls sideways; a phone shows two or three.
    @MainActor private func reveal(style: XCUIElement, in app: XCUIApplication) {
        let styles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home-style-'"))
        XCTAssertTrue(styles.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        app.revealInContent(styles.firstMatch)
        for _ in 0..<4 where !style.isHittable { styles.element(boundBy: 1).swipeLeft(velocity: .slow) }
        XCTAssertTrue(style.isHittable, "Could not reveal \(style.identifier)")
    }

    @MainActor func testWidgetSizeStyleAndRemovalSurviveARelaunch() {
        let app = launch()
        XCTAssertTrue(app.buttons["home-watch-1"].waitForExistence(timeout: 15), app.debugDescription)
        capture("Home-Default")
        app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-finish-editing"].waitForExistence(timeout: 5))
        capture("Home-Editing")
        tap(app.buttons["home-hide-news"], in: app)
        XCTAssertTrue(app.buttons["home-hide-news"].waitForNonExistence(timeout: 5))
        tap(app.buttons["home-configure-watching"], in: app)
        XCTAssertTrue(app.navigationBars["Continue watching"].waitForExistence(timeout: 10), app.debugDescription)
        let list = app.buttons["home-style-list"]
        reveal(style: list, in: app); list.tap()
        XCTAssertTrue(list.isSelected)
        capture("Widget-Settings")
        app.navigationBars["Continue watching"].buttons["Done"].tap()
        app.buttons["home-finish-editing"].tap()
        XCTAssertTrue(app.buttons["home-watch-1"].waitForExistence(timeout: 10), "The list style keeps the resume button\n" + app.debugDescription)

        relaunch(app)
        app.buttons["home-customize"].tap()
        XCTAssertFalse(app.buttons["home-hide-news"].exists, "A removed widget stays removed")
        tap(app.buttons["home-configure-watching"], in: app)
        reveal(style: app.buttons["home-style-list"], in: app)
        XCTAssertTrue(app.buttons["home-style-list"].isSelected, "The style survives a relaunch")
    }

    /// Day by day lists the day tapped; Classic, the first design, stays a choice.
    @MainActor func testWeeklyCalendarListsADayAndKeepsItsClassicDesign() {
        let app = launch()
        // A day, not the card: a card itself never counts as reachable.
        let sunday = app.buttons["home-week-1"], saturday = app.buttons["home-week-7"]
        app.revealInContent(sunday)
        sunday.tap(); XCTAssertTrue(sunday.isSelected)
        saturday.tap(); XCTAssertTrue(saturday.isSelected); XCTAssertFalse(sunday.isSelected)
        capture("Weekly-Day-By-Day")
        app.buttons["home-customize"].tap()
        tap(app.buttons["home-configure-weekly"], in: app)
        let classic = app.buttons["home-style-grid"], settings = app.navigationBars["Airing this week"]
        XCTAssertTrue(classic.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(classic.label, "Classic"); XCTAssertTrue(app.buttons["home-style-featured"].isSelected)
        classic.tap(); XCTAssertTrue(classic.isSelected)
        capture("Weekly-Styles")
        settings.buttons["Done"].tap()
        app.buttons["home-finish-editing"].tap()
        app.revealInContent(saturday)
        capture("Weekly-Classic")
        XCTAssertTrue(saturday.exists); XCTAssertFalse(saturday.isSelected, "Classic has no chosen day")
    }

    @MainActor func testGalleryPreviewsAStyleBeforeAddingTheWidget() {
        let app = launch()
        app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-add-widgets"].waitForExistence(timeout: 5)); app.buttons["home-add-widgets"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10)); capture("Widget-Gallery")
        search.tap(); search.typeText("catch up\n")
        let card = app.buttons["home-gallery-catchUp"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription); card.tap()
        let add = app.buttons["home-gallery-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["home-style-grid"].tap(); XCTAssertTrue(app.buttons["home-style-grid"].isSelected)
        capture("Widget-Gallery-Detail")
        add.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home-style-grid"].isSelected, "The chosen style is what was added")
        app.navigationBars["Catch up"].buttons.firstMatch.tap()
        // An open search can cover Done.
        let done = app.navigationBars["Add widgets"].buttons["Done"]
        if !done.waitForExistence(timeout: 3) || !done.isHittable { app.buttons["Cancel"].firstMatch.tap() }
        XCTAssertTrue(done.waitForExistence(timeout: 5)); done.tap()
        app.revealInContent(app.buttons["home-hide-catchUp"])
    }

    @MainActor func testShortcutsAreOneWidgetThatCanBeRearranged() {
        let app = launch()
        let settings = app.buttons["home-open-settings"]
        app.revealInContent(settings)
        XCTAssertTrue(app.buttons["home-open-schedule"].exists, "Calendar and the companion's buttons share a widget")
        XCTAssertTrue(app.buttons["home-sources"].exists)
        app.buttons["home-customize"].tap()
        tap(app.buttons["home-configure-featureLinks"], in: app)
        let manage = app.buttons["home-manage-shortcuts"]
        app.revealInContent(manage); manage.tap()
        let history = app.buttons["home-shortcut-add-readingHistory"]
        XCTAssertTrue(app.navigationBars["Shortcuts"].waitForExistence(timeout: 10))
        app.revealInContent(history); history.tap()
        XCTAssertTrue(history.waitForNonExistence(timeout: 5), "An added shortcut leaves the list of others")
        capture("Shortcuts")
        app.navigationBars["Shortcuts"].buttons.firstMatch.tap()
        app.navigationBars["Quick access"].buttons["Done"].tap()
        app.buttons["home-finish-editing"].tap()
        relaunch(app)
        app.revealInContent(app.buttons["home-open-readingHistory"])
    }

    @MainActor func testSearchStaysInTheBarAfterItScrollsAway() {
        let app = launch()
        XCTAssertTrue(app.buttons["home-search"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home-toolbar-search"].exists)
        app.scrollViews["home-dashboard"].swipeUp()
        let search = app.buttons["home-toolbar-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), app.debugDescription)
        capture("Home-Scrolled"); search.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor func testIPadPlacesSmallWidgetsSideBySideUnlessSingleColumn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Phones use one column")
        let app = launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        // Greeting and Search are neighbours, and both are small.
        let search = app.buttons["home-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        let page = app.scrollViews["home-dashboard"]
        let half = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in search.frame.width < page.frame.width * 0.6 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [half], timeout: 10), .completed, app.debugDescription)
        capture("Home-iPad-Columns")
        app.buttons["home-customize"].tap(); app.buttons["home-manage-widgets"].tap()
        let columns = element(app, "home-columns")
        XCTAssertTrue(columns.waitForExistence(timeout: 10), app.debugDescription); columns.tap()
        app.buttons["Single column"].firstMatch.tap()
        app.navigationBars["Customize Home"].buttons["Done"].tap()
        app.buttons["home-finish-editing"].tap()
        let full = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in search.frame.width > page.frame.width * 0.6 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [full], timeout: 10), .completed, app.debugDescription)
        capture("Home-iPad-Single-Column")
        XCUIDevice.shared.orientation = .portrait
    }
}
