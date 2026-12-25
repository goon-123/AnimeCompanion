import XCTest
import UIKit

final class MetadataTrackingUITests: XCTestCase {
    @MainActor
    func testAdultSettingPersistsAndHidesExistingLibraryEntries() throws {
        let app = launchPreview()
        defer { reset(app) }
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 45))
        XCTAssertFalse(app.buttons["library-entry-990001"].exists)
        setAdult(true, app: app)
        XCTAssertTrue(app.buttons["library-entry-990001"].waitForExistence(timeout: 15))
        app.terminate(); app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }; app.launch()
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-990001"].waitForExistence(timeout: 45))
        setAdult(false, app: app)
        XCTAssertFalse(app.buttons["library-entry-990001"].exists)
        XCTAssertTrue(app.buttons["library-entry-1"].exists)
    }
    @MainActor
    func testAniListOnlyDetailsKeepProgressAndNativeEditor() throws {
        let app = launchPreview()
        defer { reset(app) }
        openCowboy(app)
        XCTAssertFalse(app.segmentedControls["metadata-source-picker"].exists)
        XCTAssertFalse(app.buttons["LiveChart.me"].exists)
        app.openAnimeActions(); app.buttons["detail-edit-entry"].tap()
        XCTAssertTrue(app.textFields["tracking-episode-input"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.textFields["tracking-episode-input"].value as? String, "8")
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        capture("Tracking-Editor")
        app.buttons["Cancel"].tap()
        assertWatchedEight(app)
    }
    @MainActor
    func testInvalidEpisodeIsRejectedWithoutChangingConfirmedProgress() throws {
        let app = launchPreview()
        defer { reset(app) }
        openCowboy(app)
        app.openAnimeActions(); app.buttons["detail-edit-entry"].tap()
        let input = app.textFields["tracking-episode-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 15)); input.tap()
        input.typeText(XCUIKeyboardKey.delete.rawValue + "999")
        app.buttons["tracking-save"].tap()
        XCTAssertTrue(app.staticTexts["Enter an episode number within this anime’s AniList episode total."].waitForExistence(timeout: 10))
        capture("Invalid-Episode-Preserves-Progress")
        app.buttons["Cancel"].tap()
        assertWatchedEight(app)
    }
    /// The series page counts the episodes in More Info.
    @MainActor private func assertWatchedEight(_ app: XCUIApplication) {
        app.openAnimeInfo()
        let watched = app.descendants(matching: .any).matching(identifier: "detail-episodes-watched").firstMatch
        app.revealInContent(watched); XCTAssertEqual(watched.label, "Watched: 8")
    }
    @MainActor private func launchPreview() -> XCUIApplication {
        continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-library-preview", "--ui-content-preview", "--ui-reset-content-preferences"]
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 30))
        return app
    }
    @MainActor private func openCowboy(_ app: XCUIApplication) {
        app.appTab("My Library").tap()
        let entry = app.buttons["library-entry-1"]
        XCTAssertTrue(entry.waitForExistence(timeout: 45)); reveal(entry, app: app); entry.tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 45))
    }
    @MainActor private func setAdult(_ enabled: Bool, app: XCUIApplication) {
        app.openLibrarySettings()
        app.revealSettingsDestination("settings-browsing")
        let browsing = app.buttons["settings-browsing"]; XCTAssertTrue(browsing.waitForExistence(timeout: 10)); app.revealInContent(browsing); browsing.tap()
        let toggle = app.switches["settings-adult-content"]
        reveal(toggle, app: app)
        if (toggle.value as? String == "1") != enabled {
            (toggle.descendants(matching: .switch).allElementsBoundByIndex.last ?? toggle).tap()
        }
        capture(enabled ? "Adult-Setting-Enabled" : "Adult-Setting-Disabled")
        app.closeSettings()
    }
    @MainActor private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        let scroll = app.contentSurface
        for _ in 0..<20 {
            let bounds = scroll.frame, bar = app.navigationBars.firstMatch
            if element.isHittable, element.frame.midY > max(bounds.minY, bar.exists ? bar.frame.maxY : 0) + 20,
               element.frame.midY < bounds.maxY - 65 { return }
            let backwards = element.exists && element.frame.height > 0 && element.frame.midY < bounds.midY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? 0.35 : 0.75))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? 0.70 : 0.40))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTAssertTrue(element.isHittable)
    }
    @MainActor private func reset(_ app: XCUIApplication) {
        app.terminate(); app.launchArguments = ["--ui-reset-content-preferences"]; app.launch(); app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Metadata-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
