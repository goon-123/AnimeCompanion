import XCTest

final class AppearanceNavigationUITests: XCTestCase {
    @MainActor func testChangingAppearanceKeepsTheSettingsPage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-reset-content-preferences", "--ui-redesign-preview", "--ui-unified-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 25))
        app.buttons["home-actions"].tap()
        app.buttons["Settings"].firstMatch.tap()
        openAppearance(app)

        for color in ["rose", "ocean"] {
            let button = app.buttons["theme-accent-" + color]
            app.revealInContent(button, upward: false)
            button.tap()
            assertAppearanceVisible(app)
            XCTAssertTrue(button.isSelected, "The selected accent must update without navigating away")
        }
        // Both normal and searched directory entries use this same saved route.
        app.navigationBars["Appearance & layout"].buttons["Settings"].tap()
        openAppearance(app)
        XCTAssertTrue(app.buttons["theme-accent-ocean"].isSelected)

        let canvas = app.descendants(matching: .any).matching(identifier: "theme-canvas").firstMatch
        app.revealInContent(canvas); canvas.tap()
        app.buttons["Midnight"].firstMatch.tap()
        assertAppearanceVisible(app)

        let scheme = app.segmentedControls["appearance-scheme"]
        app.revealInContent(scheme, upward: false)
        for mode in ["Light", "Dark", "System"] {
            scheme.buttons[mode].tap()
            assertAppearanceVisible(app)
            XCTAssertTrue(scheme.buttons[mode].isSelected)
        }
        let reset = app.buttons["theme-reset"]
        app.revealInContent(reset); reset.tap()
        assertAppearanceVisible(app)
        app.revealInContent(app.buttons["theme-accent-violet"], upward: false)
        XCTAssertTrue(app.buttons["theme-accent-violet"].isSelected)

        app.navigationBars["Appearance & layout"].buttons["Settings"].tap()
        app.navigationBars["Settings"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 10))
        app.buttons["dock-tab-explore"].tap()
        XCTAssertTrue(app.buttons["dock-tab-explore"].isSelected)
        app.buttons["dock-tab-home"].tap()
        XCTAssertTrue(app.buttons["dock-tab-home"].isSelected)
    }

    @MainActor private func openAppearance(_ app: XCUIApplication) {
        let row = app.buttons["settings-personalization"]
        app.revealInContent(row); row.tap()
        assertAppearanceVisible(app)
    }
    @MainActor private func assertAppearanceVisible(_ app: XCUIApplication) {
        let bar = app.navigationBars["Appearance & layout"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertTrue(bar.isHittable, "Changing a visual preference must keep the Appearance page open")
    }
}
