import XCTest

final class SpotlightPolishUITests: XCTestCase {
    @MainActor func testThePictureComesRoundAtBothEndsAndShowsOfficialLogos() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-phase2-preview", "--ui-catalog-loading-preview", "--ui-reset-content-preferences", "--ui-redesign-preview", "--ui-redesign-dark", "--ui-spotlight-polish"]
        app.launch()
        let explore = app.appTab("Explore")
        XCTAssertTrue(explore.waitForExistence(timeout: 25)); explore.tap()
        let picture = app.descendants(matching: .any).matching(identifier: "explore-picture").firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 25), app.debugDescription)
        let title = app.descendants(matching: .any).matching(identifier: "featured-title-1").firstMatch
        // iPhone joins the logo's value into the button; iPad leaves it on the logo.
        let logo = title.descendants(matching: .any).matching(NSPredicate(format: "value == 'Logo'")).firstMatch
        let logoReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            title.exists && ((title.value as? String)?.contains("Logo") == true || logo.exists)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [logoReady], timeout: 20), .completed, "The official logo stands in for the name\n" + app.debugDescription)
        let watch = app.buttons["featured-watch-1"]
        XCTAssertTrue(watch.isHittable, app.debugDescription)
        let baseline = watch.frame
        capture("Spotlight-Logo", app)
        // First -> previous must be the last, then last -> next the first.
        for round in 1...2 {
            picture.swipeRight()
            assertShown(5, app)
            capture("Spotlight-Backward-\(round)", app)
            picture.swipeLeft()
            assertShown(1, app)
            capture("Spotlight-Forward-\(round)", app)
        }
        XCTAssertEqual(watch.frame.minY, baseline.minY, accuracy: 1, "The page itself stays where it was")
        XCTAssertEqual(watch.frame.width, baseline.width, accuracy: 1)
        XCTAssertEqual(app.buttons.matching(identifier: "featured-details-1").count, 1)
        XCTAssertTrue(app.buttons["featured-add-library-1"].isHittable)
    }
    /// A title's small cover is ringed, and its own buttons are the ones to tap.
    @MainActor private func assertShown(_ id: Int, _ app: XCUIApplication) {
        let cover = app.buttons["explore-picture-cover-\(id - 1)"], dots = app.descendants(matching: .any).matching(identifier: "explore-picture-dots").firstMatch
        // iPhone has dots under the picture, iPad small covers.
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            XCUIApplication.isPhone ? dots.exists && (dots.value as? String ?? "").hasPrefix("\(id) of ") : cover.exists && cover.isSelected
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 15), .completed, "Title \(id) must be the one shown\n" + app.debugDescription)
        let open = app.buttons["featured-details-\(id)"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isHittable == true"), object: open)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, app.debugDescription)
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
