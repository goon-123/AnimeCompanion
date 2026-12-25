import XCTest
import UIKit

final class NativeVisualGalleryUITests: XCTestCase {
    @MainActor func testCompleteNativeGalleryPagesAndImageViewerOnPhoneAndTablet() {
        let app = launch()
        app.appTab("News").tap()
        let visuals = app.buttons["news-open-visuals"]
        XCTAssertTrue(visuals.waitForExistence(timeout: 10)); visuals.tap()
        let title = app.buttons["anime-visual-1"]
        XCTAssertTrue(title.waitForExistence(timeout: 15)); title.tap()
        waitForLabel("8 images", on: app.staticTexts["visuals-image-count"])
        XCTAssertEqual(app.webViews.count, 0)
        for (index, name) in ["Roxy", "Sylphiette", "Rudeus", "Eris"].enumerated() {
            let card = app.buttons["visual-card-liveChart-\(index)"]
            app.revealInContent(card)
            XCTAssertTrue(card.label.contains(name))
        }
        capture("Character-Visuals", app)
        let first = app.buttons["visual-card-liveChart-0"]
        app.revealInContent(first, upward: false); first.tap()
        waitForLabel("1 of 8", on: app.staticTexts["expanded-image-position"])
        XCTAssertEqual(app.staticTexts["expanded-image-caption"].label, "Roxy")
        XCTAssertFalse(app.buttons["expanded-image-previous"].isEnabled)
        app.buttons["expanded-image-next"].tap()
        waitForLabel("2 of 8", on: app.staticTexts["expanded-image-position"])
        XCTAssertEqual(app.staticTexts["expanded-image-caption"].label, "Sylphiette")
        let viewer = app.descendants(matching: .any).matching(identifier: "expanded-anime-image").firstMatch
        viewer.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45)).press(forDuration: 0.05,
            thenDragTo: viewer.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45)))
        waitForLabel("3 of 8", on: app.staticTexts["expanded-image-position"])
        let enlarged = app.images["Rudeus"]
        XCTAssertTrue(enlarged.waitForExistence(timeout: 10))
        enlarged.pinch(withScale: 2, velocity: 1)
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Zoomed in"), object: enlarged)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 5), .completed)
        enlarged.swipeLeft()
        waitForLabel("3 of 8", on: app.staticTexts["expanded-image-position"])
        enlarged.doubleTap()
        let fitted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Fit to screen"), object: enlarged)
        XCTAssertEqual(XCTWaiter.wait(for: [fitted], timeout: 5), .completed)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            waitForLabel("3 of 8", on: app.staticTexts["expanded-image-position"])
        }
        capture("Native-Viewer", app)
        XCUIDevice.shared.orientation = .portrait
        // Pulling the picture down closes the viewer.
        let close = app.buttons["Close enlarged image"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        viewer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05,
            thenDragTo: viewer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed, "A pull down closes the viewer\n" + app.debugDescription)
        let details = app.buttons["visuals-anime-details"]
        app.revealInContent(details, upward: false); details.tap()
        XCTAssertTrue(app.scrollViews["anime-detail-scroll"].waitForExistence(timeout: 10))
    }
    @MainActor func testDeniedLiveChartKeepsAniListArtworkAndCanRefresh() {
        let app = launch(denied: true)
        app.appTab("My Library").tap()
        let title = app.buttons["library-entry-1"]
        app.revealInContent(title); title.tap()
        app.openAnimeInfo()
        let visuals = app.buttons["Open full artwork gallery"]
        app.revealInContent(visuals); visuals.tap()
        waitForLabel("2 images", on: app.staticTexts["visuals-image-count"])
        XCTAssertTrue(app.staticTexts["visuals-notice"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["visuals-notice"].label.contains("LiveChart is temporarily limiting"))
        let refresh = app.buttons["visuals-refresh"]
        app.revealInContent(refresh); refresh.tap()
        XCTAssertTrue(refresh.waitForExistence(timeout: 10))
        waitForLabel("2 images", on: app.staticTexts["visuals-image-count"])
        XCTAssertFalse(app.buttons["visual-card-myAnimeList-0"].exists)
        XCTAssertTrue(app.buttons["visual-card-aniList-0"].exists)
        XCTAssertEqual(app.webViews.count, 0)
        capture("LiveChart-Unavailable", app)
    }
    @MainActor private func launch(denied: Bool = false) -> XCUIApplication {
        continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-reset-content-preferences", "--ui-catalog-loading-preview", "--ui-visuals-preview"]
        if denied { app.launchArguments.append("--ui-visuals-denied") }
        app.launch(); XCTAssertTrue(app.waitForExplore(timeout: 15))
        return app
    }
    @MainActor private func waitForLabel(_ value: String, on element: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Gallery-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        image.lifetime = .keepAlways; add(image)
    }
}
