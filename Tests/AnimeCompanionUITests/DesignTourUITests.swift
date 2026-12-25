import XCTest
import UIKit

/// Opens the pages with made-up titles and drawn covers and keeps a picture of
/// each. Run it with `show_screens` (docs/ci.md) to look at a design without a phone.
final class DesignTourUITests: XCTestCase {
    @MainActor private func launch(dark: Bool = true, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview", "--ui-unified-preview", "--ui-classic-explore",
                               "--ui-redesign-preview", "--ui-news-preview", "--ui-webtoon-preview", "--ui-tracking-preview", "--ui-tour-preview"]
            + (dark ? ["--ui-redesign-dark"] : []) + extra
        app.launch()
        XCTAssertTrue(app.buttons["home-customize"].waitForExistence(timeout: 30), app.debugDescription)
        return app
    }
    @MainActor private func capture(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = title; attachment.lifetime = .keepAlways; add(attachment)
    }
    /// A picture of the page as it opens, then one per screen further down.
    @MainActor private func scroll(_ app: XCUIApplication, _ title: String, screens: Int) {
        wait(2); capture("\(title)-1")
        for index in 2..<(screens + 2) where index <= screens {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.16))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 900, thenHoldForDuration: 0.3)
            wait(1.2); capture("\(title)-\(index)")
        }
    }
    @MainActor private func wait(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "Settle")], timeout: seconds)
    }

    @MainActor func testHome() {
        let app = launch()
        scroll(app, "Home", screens: 6)
    }
    @MainActor func testHomeInLight() {
        let app = launch(dark: false)
        scroll(app, "Home-Light", screens: 3)
    }
    @MainActor func testEditHome() {
        let app = launch()
        app.buttons["home-customize"].tap()
        XCTAssertTrue(app.buttons["home-finish-editing"].waitForExistence(timeout: 10), app.debugDescription)
        scroll(app, "Edit-Home", screens: 4)
        let gallery = app.buttons["home-gallery-open"]
        for _ in 0..<4 where !gallery.isHittable { app.swipeDown() }
        guard gallery.isHittable else { return }
        gallery.tap(); wait(1.5); capture("Edit-Home-Gallery")
    }
}
