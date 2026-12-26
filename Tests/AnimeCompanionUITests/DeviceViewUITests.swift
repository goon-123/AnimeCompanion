import XCTest
import UIKit

/// Settings can show the other device's pages, and My Library has its own choice.
final class DeviceViewUITests: XCTestCase {
    @MainActor
    func testEachDeviceCanShowTheOtherOnesPages() {
        let app = launch()
        let phone = XCUIApplication.isPhone
        choose(phone ? "iPad" : "iPhone", app)
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 20) || app.buttons["library-controls"].waitForExistence(timeout: 5), app.debugDescription)
        checkPages(phoneView: !phone, app)
        choose(phone ? "iPhone" : "iPad", app)
        app.appTab("My Library").tap()
        XCTAssertEqual(element(app, "library-shelves").waitForExistence(timeout: 10), phone)
    }

    @MainActor
    func testMyLibraryChangesItsLayoutAlone() {
        let app = launch()
        let phone = XCUIApplication.isPhone
        app.appTab("My Library").tap()
        XCTAssertEqual(element(app, "library-shelves").waitForExistence(timeout: 15), phone)
        app.buttons["library-controls"].tap()
        XCTAssertTrue(app.buttons["library-controls-done"].waitForExistence(timeout: 10), app.debugDescription)
        if phone {
            let look = app.buttons["library-look"]
            XCTAssertTrue(look.waitForExistence(timeout: 10), app.debugDescription); look.tap()
            app.tapMenuItem("Wall of covers (iPad)")
        } else {
            let look = app.buttons["library-look-shelves"]
            app.revealInContent(look); look.tap()
        }
        let shelves = element(app, "library-shelves")
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == %@", NSNumber(value: !phone)), object: shelves)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 15), .completed, app.debugDescription)
        capture("Library-Look")
        // Explore still belongs to this device.
        app.appTab("Explore").tap(); openManga(app)
        XCTAssertEqual(app.staticTexts["What will you read?"].waitForExistence(timeout: 10), phone)
    }

    /// Manga & Novels shows the other device's page alone, and comes back.
    @MainActor
    func testMangaPageChangesItsStyleAlone() {
        let app = launch(), phone = XCUIApplication.isPhone
        app.appTab("Explore").tap(); openManga(app)
        let formats = app.staticTexts["What will you read?"], picture = element(app, "reading-spotlight")
        XCTAssertTrue((phone ? formats : picture).waitForExistence(timeout: 20), app.debugDescription)
        style(phone ? "iPad" : "iPhone", app)
        XCTAssertTrue((phone ? picture : formats).waitForExistence(timeout: 20), app.debugDescription)
        settle(); capture("Manga-Style-Other")
        app.revealInContent(app.buttons["explore-list-rising"]); capture("Manga-Style-Other-Lists")
        // My Library still belongs to this device.
        app.appTab("My Library").tap()
        XCTAssertEqual(element(app, "library-shelves").waitForExistence(timeout: 10), phone)
        app.appTab("Explore").tap()
        style(phone ? "iPhone" : "iPad", app)
        XCTAssertTrue((phone ? formats : picture).waitForExistence(timeout: 20), app.debugDescription)
        settle(); capture("Manga-Style-Own")
    }

    /// iPad's manga page has the sources as icons, and feeds inside For you.
    @MainActor
    func testIPadsMangaPageHasSourcesAndFeedsLikeIPhone() throws {
        guard !XCUIApplication.isPhone else { throw XCTSkip("iPhone's page has its own test") }
        let app = launch()
        app.appTab("Explore").tap(); openManga(app)
        XCTAssertTrue(element(app, "reading-spotlight").waitForExistence(timeout: 20), app.debugDescription)
        capture("iPad-Manga-Picture")
        let new = app.buttons["explore-new-feed"]
        app.revealInContent(new); capture("iPad-Manga-For-You")
        let sources = app.buttons["explore-reading-sources"]
        app.revealInContent(sources); capture("iPad-Manga-Sources")
        XCTAssertTrue(app.buttons["explore-reading-search"].exists && app.buttons["explore-open-saved-library"].exists, app.debugDescription)
        app.revealInContent(new); new.tap()
        XCTAssertTrue(app.buttons["discovery-feed-save"].waitForExistence(timeout: 15), app.debugDescription)
    }

    // MARK: Helpers

    @MainActor private func checkPages(phoneView: Bool, _ app: XCUIApplication) {
        let name = phoneView ? "iPhone-View" : "iPad-View"
        app.appTab("Home").tap(); settle(); capture(name + "-Home")
        app.appTab("Explore").tap(); settle(); capture(name + "-Anime")
        openManga(app)
        XCTAssertEqual(app.staticTexts["What will you read?"].waitForExistence(timeout: 10), phoneView, app.debugDescription)
        settle(); capture(name + "-Manga")
        app.appTab("My Library").tap()
        XCTAssertEqual(element(app, "library-shelves").waitForExistence(timeout: 10), phoneView, app.debugDescription)
        settle(); capture(name + "-Library")
    }
    @MainActor private func style(_ name: String, _ app: XCUIApplication) {
        let options = app.buttons["explore-customize"]
        XCTAssertTrue(options.waitForExistence(timeout: 10), app.debugDescription); options.tap()
        app.tapMenuItem("Page style"); app.tapMenuItem(name)
    }
    @MainActor private func openManga(_ app: XCUIApplication) {
        let written = app.buttons["explore-media-written"]
        XCTAssertTrue(written.waitForExistence(timeout: 20), app.debugDescription); written.tap()
    }
    @MainActor private func choose(_ view: String, _ app: XCUIApplication) {
        app.appTab("My Library").tap()
        app.openLibrarySettings()
        app.revealSettingsDestination("settings-ipad-layout")
        let row = app.buttons["settings-ipad-layout"]
        app.revealInContent(row); XCTAssertTrue(row.waitForExistence(timeout: 10)); row.tap()
        let choice = element(app, "settings-device-view").buttons[view]
        XCTAssertTrue(choice.waitForExistence(timeout: 10), app.debugDescription); choice.tap()
        capture("Settings-" + view)
        app.navigationBars["iPhone & iPad view"].buttons["Appearance & layout"].tap()
        app.navigationBars["Appearance & layout"].buttons["Settings"].tap()
        app.navigationBars["Settings"].buttons["Done"].tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.navigationBars["Settings"])
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)
    }
    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-classic-explore",
                               "--ui-redesign-preview", "--ui-tour-preview", "--ui-redesign-dark"]
        app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 30), app.debugDescription)
        return app
    }
    @MainActor private func settle() { _ = XCTWaiter.wait(for: [XCTestExpectation(description: "Settle")], timeout: 1.5) }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
