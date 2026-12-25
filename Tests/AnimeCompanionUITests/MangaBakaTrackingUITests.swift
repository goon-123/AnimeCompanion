import XCTest
import UIKit

/// Saved series linked to MangaBaka: what's tracked, adding to the list, and
/// opening a series' source from its MangaBaka page. Owned fixtures only: The
/// Glass Harbor is Reading and Orbit Runner Completed in the preview list;
/// Lanterns After Rain is linked but not in it.
final class MangaBakaTrackingUITests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview",
                               "--ui-webtoon-preview", "--ui-tracking-preview", "--ui-webtoon-session", UUID().uuidString]
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 25))
        app.openMangaCollection("saved")
        return app
    }
    @MainActor private func card(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'manga-saved-title-' AND label BEGINSWITH %@", title)).firstMatch
    }
    @MainActor private func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval = 20) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed,
                       "Expected “\(text)” in “\(element.exists ? element.label : "missing element")”\n")
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Tracking-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }

    /// A link alone isn't tracking: each card says whether its series is in the list.
    @MainActor func testSavedSeriesTellLinkedFromTracked() {
        let app = launch()
        let harbor = card(app, "The Glass Harbor"), orbit = card(app, "Orbit Runner"), lanterns = card(app, "Lanterns After Rain")
        XCTAssertTrue(harbor.waitForExistence(timeout: 20), app.debugDescription)
        waitForLabel(harbor, containing: "Reading in your MangaBaka list")
        waitForLabel(orbit, containing: "Completed in your MangaBaka list")
        waitForLabel(lanterns, containing: "not in your list")
        let notice = app.buttons["saved-series-tracking-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "A linked series missing from the list must be pointed out")
        XCTAssertTrue(notice.label.contains("1 linked series"))
        capture("Saved-Linked-And-Tracked", app)

        // The filter shows only linked series that aren't in the list.
        if XCUIApplication.isPhone {
            app.revealLibraryControl("saved-filter").tap()
            app.tapMenuItem("Linked, not in list (1)")
        } else { app.revealLibraryControl("saved-filter-Linked, not in list").tap() }
        app.closeLibraryControls()
        XCTAssertTrue(lanterns.waitForExistence(timeout: 10))
        XCTAssertFalse(harbor.exists); XCTAssertFalse(orbit.exists)
        capture("Saved-Filter-Not-In-List", app)
    }

    /// Only the series the person picks are added, after a preview and a confirmation.
    @MainActor func testCheckAddsOnlyTheChosenSeries() {
        let app = launch()
        let notice = app.buttons["saved-series-tracking-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 25), app.debugDescription); notice.tap()
        let candidate = app.buttons["tracking-candidate-76"]
        XCTAssertTrue(candidate.waitForExistence(timeout: 20), app.debugDescription)
        let missing = app.descendants(matching: .any)["tracking-summary-missing"]
        XCTAssertTrue(missing.waitForExistence(timeout: 5)); XCTAssertTrue(missing.label.contains("1"), missing.label)
        let add = app.buttons["tracking-add-selected"]
        XCTAssertFalse(add.isEnabled, "Nothing is added until a series is chosen")
        candidate.tap()
        waitForLabel(candidate, containing: "Will add as Plan to read", timeout: 5)
        capture("Check-Preview", app)
        XCTAssertTrue(add.isEnabled); add.tap()
        let confirm = app.buttons["Add 1 to MangaBaka"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Adding must ask first\n" + app.debugDescription)
        capture("Check-Confirm", app)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["tracking-result-added"].waitForExistence(timeout: 20), app.debugDescription)
        waitForLabel(candidate, containing: "Added as Plan to read")
        XCTAssertTrue(app.descendants(matching: .any)["tracking-summary-tracked"].label.contains("3"))
        capture("Check-Added", app)
        app.buttons["Done"].firstMatch.tap()
        waitForLabel(card(app, "Lanterns After Rain"), containing: "Plan to read in your MangaBaka list")
        XCTAssertFalse(app.buttons["saved-series-tracking-notice"].exists, "Nothing is left to add")
    }

    /// A linked series' source card opens the sources sheet, which has all the
    /// card offers. "Open [source] page" there opens the source on top, and
    /// Back returns to the series page, then to Saved.
    @MainActor func testOpeningTheSourceFromALinkedSeriesKeepsBackInOrder() {
        let app = launch()
        let harbor = card(app, "The Glass Harbor")
        XCTAssertTrue(harbor.waitForExistence(timeout: 20), app.debugDescription); harbor.tap()
        let series = app.scrollViews["mangabaka-detail-scroll"]
        XCTAssertTrue(series.waitForExistence(timeout: 20), app.debugDescription)
        app.revealInContent(app.buttons["manga-source-menu"])
        XCTAssertFalse(app.buttons["manga-linked-source-options"].exists, "The card itself is the only control")
        capture("Source-Card", app)
        app.openSourcesSheet()
        let open = app.revealSourcesRow("manga-open-source-page")
        XCTAssertTrue(open.label.hasPrefix("Open Glass House page"), open.label)
        capture("Sources-From-MangaBaka", app)
        open.tap()
        let title = app.staticTexts["manga-detail-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), "The source page must open\n" + app.debugDescription)
        XCTAssertTrue(title.isHittable, "The source page must be on top, not under the series page")
        XCTAssertFalse(series.exists && series.isHittable, "The series page must not cover the source page")
        capture("Source-On-Top", app)

        // The bookmark in the source page's bar says it's tracked too.
        waitForLabel(app.buttons["series-manage"], containing: "Reading", timeout: 10)
        XCTAssertTrue(app.buttons["manga-read"].isHittable)
        XCTAssertFalse(app.buttons["manga-open-mangabaka"].exists, "Back already leads to the MangaBaka page it was opened from")
        capture("Source-Bar", app)

        app.navigationBars.buttons.firstMatch.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: title)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 10), .completed, "Back must leave the source page")
        XCTAssertTrue(series.waitForExistence(timeout: 10)); XCTAssertTrue(series.isHittable, "Back must return to the series page")
        capture("Back-To-Series", app)

        // Removing the link asks first, then the page offers to link again.
        app.openSourcesSheet()
        app.revealSourcesRow("manga-remove-source-link").tap()
        let confirm = app.buttons["Remove link"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription)
        capture("Remove-Source-Link", app)
        confirm.tap()
        XCTAssertTrue(app.buttons["manga-find-source-link"].waitForExistence(timeout: 15), "The page must offer another source\n" + app.debugDescription)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(card(app, "The Glass Harbor").waitForExistence(timeout: 10), "Back again must return to Saved")
        XCTAssertFalse(app.staticTexts["manga-detail-title"].exists, "No source page may be left underneath")
    }

    /// A source's catalog marks the titles linked to MangaBaka, and a linked
    /// title's page has a button that leads there.
    @MainActor func testSourceCatalogMarksLinkedSeriesAndTheirPageLeadsToMangaBaka() {
        let app = launch()
        app.openMangaCollection("sources")
        let first = app.buttons["manga-title-0"]
        if !first.waitForExistence(timeout: 3) {
            let source = app.buttons["manga-source-preview-en"]
            XCTAssertTrue(source.waitForExistence(timeout: 20), app.debugDescription); source.tap()
        }
        XCTAssertTrue(first.waitForExistence(timeout: 20), app.debugDescription)
        let title = { (name: String) in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'manga-title-' AND label BEGINSWITH %@", name)).firstMatch }
        waitForLabel(title("The Glass Harbor"), containing: "saved, linked to MangaBaka")
        let other = title("A Map of Tomorrow")
        app.revealInContent(other)
        XCTAssertFalse(other.label.contains("linked"), other.label)
        capture("Catalog-Marks", app)
        app.revealInContent(first, upward: false); title("The Glass Harbor").tap()
        let manage = app.buttons["manga-source-menu"], page = app.buttons["manga-open-mangabaka"]
        XCTAssertTrue(page.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(manage.label.hasPrefix("Manage source"), "One source needs no name: " + manage.label)
        capture("Linked-Source-Page", app)
        page.tap()
        XCTAssertTrue(app.scrollViews["mangabaka-detail-scroll"].waitForExistence(timeout: 20), app.debugDescription)
    }

    /// Read and the status stay in one bar on every tab, and the source card
    /// opens the sources sheet.
    @MainActor func testLinkedSeriesKeepsOneBarForReadingAndStatus() {
        let app = launch()
        let harbor = card(app, "The Glass Harbor")
        XCTAssertTrue(harbor.waitForExistence(timeout: 20), app.debugDescription); harbor.tap()
        let read = app.buttons["manga-read"], manage = app.buttons["series-manage"]
        XCTAssertTrue(read.waitForExistence(timeout: 20), app.debugDescription)
        waitForLabel(manage, containing: "Reading")
        capture("Linked-Series", app)
        let info = app.buttons["mangabaka-tab-More Info"]
        app.revealInContent(info); info.tap()
        XCTAssertTrue(read.isHittable && manage.isHittable, "The bar stays on every tab")
        manage.tap()
        capture("Manage-Menu", app)
        let paused = app.buttons["Paused"].firstMatch
        XCTAssertTrue(paused.waitForExistence(timeout: 10), app.debugDescription); paused.tap()
        waitForLabel(manage, containing: "Paused")

        app.buttons["mangabaka-tab-Read"].tap()
        let source = app.buttons["manga-source-menu"]
        app.revealInContent(source)
        XCTAssertEqual(app.buttons.matching(identifier: "manga-source-menu").count, 1, "One source control")
        capture("Source-Card", app)
        source.tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["linked-sources-done"].tap()
        XCTAssertTrue(read.waitForExistence(timeout: 10)); XCTAssertTrue(read.isHittable)
    }

    /// Linking is enough: a finished chapter reaches MangaBaka with nothing to
    /// switch on, and a series missing from the list is added as Reading.
    @MainActor func testFinishingAChapterUpdatesMangaBakaByItself() {
        let app = launch()
        let lanterns = card(app, "Lanterns After Rain")
        XCTAssertTrue(lanterns.waitForExistence(timeout: 20), app.debugDescription); lanterns.tap()
        let read = app.buttons["manga-read"], manage = app.buttons["series-manage"]
        XCTAssertTrue(read.waitForExistence(timeout: 20), app.debugDescription)
        waitForLabel(manage, containing: "not in your list")
        read.tap()
        XCTAssertTrue(app.images["webtoon-page-image-0"].waitForExistence(timeout: 20), app.debugDescription)
        if !app.buttons["webtoon-actions"].exists { app.scrollViews["webtoon-canvas"].tap() }
        app.buttons["webtoon-actions"].tap()
        let finish = app.buttons["Mark read & next chapter"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10), app.debugDescription); finish.tap()
        let sent = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'MangaBaka · Chapter'")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 20), app.debugDescription)
        capture("Sent-While-Reading", app)
        if !app.buttons["webtoon-close"].exists { app.scrollViews["webtoon-canvas"].tap() }
        app.buttons["webtoon-close"].tap()
        waitForLabel(manage, containing: "Reading")
        capture("Added-By-Reading", app)
    }
}
