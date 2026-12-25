import XCTest
import UIKit

final class ImmersivePlaybackTests: XCTestCase {
    @MainActor
    func testExploreFeaturedArtworkIsFullBleedAndPages() throws {
        guard !XCUIApplication.isPhone else { throw XCTSkip("Explore has no picture on iPhone") }
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        // Another test may have left a different Explore design.
        app.launchArguments = ["--ui-reset-content-preferences"]; app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        app.openExploreControl("explore-display-options")
        let balanced = app.switches["explore-featured-balanced"]
        for _ in 0..<12 where !balanced.isHittable { app.contentSurface.swipeUp() }
        XCTAssertTrue(balanced.isHittable)
        let fill = app.switches["explore-featured-fill-screen"]
        app.flip(fill, to: "1")
        app.flip(balanced, to: "0")
        app.buttons["Done"].tap()
        let carousel = app.descendants(matching: .any).matching(identifier: "explore-picture").firstMatch
        XCTAssertTrue(carousel.waitForExistence(timeout: 60))
        let pane = app.scrollViews["explore-scroll"]
        // The artwork may reach past both edges, never stop short of them.
        XCTAssertLessThanOrEqual(carousel.frame.minX, pane.frame.minX + 2)
        XCTAssertGreaterThanOrEqual(carousel.frame.maxX, pane.frame.maxX - 2)
        XCTAssertGreaterThan(carousel.frame.height, pane.frame.height * (UIDevice.current.userInterfaceIdiom == .pad ? 0.4 : 0.6))
        XCTAssertFalse(app.navigationBars["Explore"].isHittable)
        XCTAssertEqual(carousel.frame.minY, pane.frame.minY, accuracy: 3)
        capture("Full-Bleed-Explore-First")
        let page = app.buttons["explore-picture-cover-1"]
        for _ in 0..<4 where !page.isHittable { app.contentSurface.swipeUp() }
        XCTAssertTrue(page.isHittable); page.tap()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: page)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 10), .completed)
        // Return to the top to inspect the complete poster and its tinted page.
        app.contentSurface.swipeDown()
        capture("Full-Bleed-Explore-Second")
        app.contentSurface.swipeUp()
        capture("Poster-Tinted-Explore-Shelves")
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            app.contentSurface.swipeDown()
            XCTAssertEqual(carousel.frame.width, pane.frame.width, accuracy: 2)
            capture("Full-Bleed-Explore-Landscape")
            XCUIDevice.shared.orientation = .portrait
        }
        app.openExploreControl("explore-display-options")
        for _ in 0..<12 where !balanced.isHittable { app.contentSurface.swipeUp() }
        if balanced.value as? String == "0" { balanced.tap() }
        app.buttons["Done"].tap()
    }

    @MainActor
    func testSourcesAutoloadAndOneTapLaunchesWithoutConfirmation() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-library-preview", "--ui-playback-preview", "--ui-reset-content-preferences"]
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        app.appTab("My Library").tap()
        let entry = app.buttons["library-entry-1"]
        XCTAssertTrue(entry.waitForExistence(timeout: 60)); entry.tap()
        app.openAnimeActions()
        let watch = app.buttons["watch-in-vidhub"]
        XCTAssertTrue(watch.waitForExistence(timeout: 45))
        for _ in 0..<8 where !watch.isHittable { app.contentSurface.swipeUp() }
        XCTAssertTrue(watch.isHittable); watch.tap()
        let source = app.buttons["playback-source-0"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["find-playback-sources"].exists)
        XCTAssertEqual(app.textFields["playback-episode-number"].value as? String, "9")
        capture("Autoloaded-Sources")
        source.tap()
        XCTAssertTrue(app.staticTexts["Preview launch · Episode 9"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Selected source"].exists)
        XCTAssertFalse(app.buttons["launch-vidhub"].exists)
        let field = app.textFields["playback-episode-number"]
        app.enterPlaybackEpisode(10)
        XCTAssertEqual(field.value as? String, "10")
        app.buttons["playback-episode-go"].tap()
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "anilist:1:10.json"), object: source)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 10), .completed)
        source.tap()
        XCTAssertTrue(app.staticTexts["Preview launch · Episode 10"].waitForExistence(timeout: 10))
        capture("One-Tap-Player-Launch")
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "AnimeCompanion-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

