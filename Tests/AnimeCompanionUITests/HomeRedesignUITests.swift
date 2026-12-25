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

    /// A widget's settings open over Edit Home; Back returns to the list.
    @MainActor private func back(from title: String, in app: XCUIApplication) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 10), app.debugDescription)
        bar.buttons.firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), app.debugDescription)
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
        tap(app.buttons["home-remove-news"], in: app)
        XCTAssertTrue(app.buttons["home-remove-news"].waitForNonExistence(timeout: 5))
        // Further up the list, which only keeps the rows near the screen.
        app.revealInContent(app.buttons["home-settings-watching"], upward: false); app.buttons["home-settings-watching"].tap()
        XCTAssertTrue(app.navigationBars["Continue watching"].waitForExistence(timeout: 10), app.debugDescription)
        let list = app.buttons["home-style-list"]
        reveal(style: list, in: app); list.tap()
        XCTAssertTrue(list.isSelected)
        capture("Widget-Settings")
        back(from: "Continue watching", in: app)
        app.buttons["home-finish-editing"].tap()
        app.revealInContent(app.buttons["home-watch-1"])

        relaunch(app)
        app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-finish-editing"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home-remove-news"].exists, "A removed widget stays removed")
        tap(app.buttons["home-settings-watching"], in: app)
        reveal(style: app.buttons["home-style-list"], in: app)
        XCTAssertTrue(app.buttons["home-style-list"].isSelected, "The style survives a relaunch")
    }

    /// Classic shows a cover for each day and lists the day tapped; Day by day is the other choice.
    @MainActor func testWeeklyCalendarListsADayInBothDesigns() {
        let app = launch()
        // A day, not the card: a card itself never counts as reachable.
        let sunday = app.buttons["home-week-1"], saturday = app.buttons["home-week-7"]
        app.revealInContent(sunday)
        sunday.tap(); XCTAssertTrue(sunday.isSelected)
        saturday.tap(); XCTAssertTrue(saturday.isSelected); XCTAssertFalse(sunday.isSelected)
        capture("Weekly-Classic")
        app.buttons["home-customize"].tap()
        tap(app.buttons["home-settings-weekly"], in: app)
        let classic = app.buttons["home-style-grid"], daily = app.buttons["home-style-featured"]
        reveal(style: daily, in: app)
        XCTAssertEqual(classic.label, "Classic"); XCTAssertTrue(classic.isSelected, "Classic is what Home starts with")
        daily.tap(); XCTAssertTrue(daily.isSelected)
        capture("Weekly-Styles")
        back(from: "Airing this week", in: app)
        app.buttons["home-finish-editing"].tap()
        app.revealInContent(sunday)
        sunday.tap(); XCTAssertTrue(sunday.isSelected); XCTAssertFalse(saturday.isSelected)
        capture("Weekly-Day-By-Day")
    }

    @MainActor func testGalleryPreviewsAStyleBeforeAddingTheWidget() {
        let app = launch()
        app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-finish-editing"].waitForExistence(timeout: 5))
        tap(app.buttons["home-gallery-open"], in: app)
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
        back(from: "Catch up", in: app)
        // An open search hides the way back.
        if app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Cancel"].firstMatch.tap() }
        back(from: "Add widgets", in: app)
        app.revealInContent(app.buttons["home-remove-catchUp"])
    }

    @MainActor func testShortcutsAreOneWidgetThatCanBeRearranged() {
        let app = launch()
        let settings = app.buttons["home-open-settings"]
        app.revealInContent(settings)
        XCTAssertTrue(app.buttons["home-open-schedule"].exists, "Calendar and the companion's buttons share a widget")
        XCTAssertTrue(app.buttons["home-sources"].exists)
        app.buttons["home-customize"].tap()
        tap(app.buttons["home-settings-featureLinks"], in: app)
        let manage = app.buttons["home-manage-shortcuts"]
        app.revealInContent(manage); manage.tap()
        let history = app.buttons["home-shortcut-add-readingHistory"]
        XCTAssertTrue(app.navigationBars["Shortcuts"].waitForExistence(timeout: 10))
        app.revealInContent(history); history.tap()
        XCTAssertTrue(history.waitForNonExistence(timeout: 5), "An added shortcut leaves the list of others")
        capture("Shortcuts")
        back(from: "Shortcuts", in: app); back(from: "Quick access", in: app)
        app.buttons["home-finish-editing"].tap()
        relaunch(app)
        app.revealInContent(app.buttons["home-open-readingHistory"])
    }

    @MainActor func testSearchStaysInTheHeaderWhileThePageScrolls() {
        let app = launch()
        let search = app.buttons["home-toolbar-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10)); XCTAssertTrue(search.isHittable)
        app.scrollViews["home-dashboard"].swipeUp()
        XCTAssertTrue(search.isHittable, app.debugDescription)
        capture("Home-Scrolled"); search.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor func testIPadPlacesSmallWidgetsSideBySideUnlessSingleColumn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Phones use one column")
        let app = launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        // The last seven days share a row with the widget before them.
        let numbers = element(app, "home-widget-libraryStats"), week = element(app, "home-widget-activity")
        let page = app.scrollViews["home-dashboard"]
        for _ in 0..<14 where !(numbers.exists && numbers.frame.maxY < page.frame.maxY) { page.swipeUp() }
        XCTAssertTrue(week.exists, app.debugDescription)
        let half = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in week.frame.width < page.frame.width * 0.6 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [half], timeout: 10), .completed, app.debugDescription)
        capture("Home-iPad-Columns")
        app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-finish-editing"].waitForExistence(timeout: 5))
        let columns = element(app, "home-columns")
        tap(columns, in: app)
        app.buttons["Single column"].firstMatch.tap()
        app.buttons["home-finish-editing"].tap()
        let full = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in week.frame.width > page.frame.width * 0.8 && numbers.frame.minX == week.frame.minX }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [full], timeout: 10), .completed, app.debugDescription)
        capture("Home-iPad-Single-Column")
        XCUIDevice.shared.orientation = .portrait
    }
}
