import XCTest
import UIKit

/// Build 223's measurements and regressions, on owned fixtures only
/// (`PerformancePreview`): Explore's first frames, the feed editor's Tags step
/// from both ways in, Stacks paging, the titles-per-row button, and scrolling
/// costs for pages full of feeds and stacks.
///
/// The scrolling tests report XCTest metrics (hitch time ratio, frame rate,
/// CPU and memory) in the test log as `measured [...]` lines. Simulator
/// numbers are only comparable with other simulator runs.
final class StabilityAndPerformanceUITests: XCTestCase {
    // MARK: Explore's first frames

    /// While the catalog loads, a shelf shows card-sized placeholders under its
    /// header, never a bare header that cards later push down.
    @MainActor func testExploreShelvesNeverShowAHeaderWithoutCards() {
        let app = XCUIApplication()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        // Explore's catalog answers after 5 seconds.
        app.launchArguments = ["--ui-phase2-preview", "--ui-reset-content-preferences", "--ui-catalog-loading-preview", "--ui-classic-explore"]
        app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 15), app.debugDescription)
        let headers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'explore-category-'"))
        let placeholders = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'explore-shelf-loading-'"))
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'explore-shelf-entry-' OR identifier BEGINSWITH 'top-ten-'"))
        var bareHeaders = 0, samples = 0
        let started = Date()
        while Date().timeIntervalSince(started) < 3 {
            samples += 1
            if headers.count > 0 && placeholders.count == 0 && cards.count == 0 {
                bareHeaders += 1
                if bareHeaders == 1 { capture("Explore-Bare-Header", app) }
            }
        }
        XCTAssertEqual(bareHeaders, 0, "\(bareHeaders) of \(samples) samples showed shelf headers with nothing under them\n" + app.debugDescription)
        capture("Explore-Loading", app)
    }

    /// After a relaunch the saved catalog is on screen at once, though the
    /// network takes 5 seconds to answer.
    @MainActor func testExploreShowsTheSavedCatalogRightAfterARelaunch() {
        let app = XCUIApplication()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["--ui-phase2-preview", "--ui-reset-content-preferences", "--ui-catalog-loading-preview",
                               "--ui-classic-explore", "--ui-persist-explore-cache"]
        app.launch()
        // The picture on top is the first thing the catalog fills.
        let card = app.anyPictureTitle
        XCTAssertTrue(card.waitForExistence(timeout: 25), app.debugDescription)
        // The catalog is saved after it arrives.
        sleep(2)
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-content-preferences" }
        let relaunched = Date()
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 4), "The saved catalog shows before the network answers\n" + app.debugDescription)
        let seconds = Date().timeIntervalSince(relaunched)
        let note = XCTAttachment(string: String(format: "Saved catalog on screen %.2f s after relaunch", seconds))
        note.name = "Explore-Relaunch-Seconds"; note.lifetime = .keepAlways; add(note)
        capture("Explore-Relaunch", app)
    }

    // MARK: The feed editor

    /// Manga Explore → Create a discovery feed → Build one here: filters,
    /// genres and tags, search, select and deselect, and the editor stays open.
    @MainActor func testFeedEditorFromManagerKeepsItsDraftThroughTags() {
        let app = launchFeeds()
        app.openMangaExplore()
        app.openReadingTool("discovery-feeds-manage", menu: "Discovery feeds")
        XCTAssertTrue(element(app, "discovery-feeds-empty").waitForExistence(timeout: 10), app.debugDescription)
        let build = app.buttons["Build one here"]
        XCTAssertTrue(build.waitForExistence(timeout: 5)); build.tap()
        editTags(app, from: "Manager")
        XCTAssertTrue(app.buttons["discovery-feed-row-Tag Picks"].waitForExistence(timeout: 10),
                      "The new feed is listed without a relaunch\n" + app.debugDescription)
        capture("Manager-Saved", app)
    }

    /// Manga Discovery → Save as feed: the same editor and the same steps.
    @MainActor func testFeedEditorFromSearchKeepsItsDraftThroughTags() {
        let app = launchFeeds()
        app.openMangaExplore()
        app.openReadingTool("mangabaka-search", menu: "Search with filters")
        let save = app.buttons["discovery-save-feed"]
        XCTAssertTrue(save.waitForExistence(timeout: 15), app.debugDescription); save.tap()
        editTags(app, from: "Search")
        let shortcut = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Tag Picks")).firstMatch
        let bar = app.navigationBars["Most popular"]
        if bar.waitForExistence(timeout: 5) {
            bar.buttons.matching(NSPredicate(format: "identifier != 'ToggleSidebar'")).element(boundBy: 0).tap()
        }
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10), "The new feed is on Manga Explore without a relaunch\n" + app.debugDescription)
    }

    /// Name, then Genres, tags & status → Browse all → Tags: search, select two,
    /// deselect one, back, apply; the editor is still open with the draft, then save.
    @MainActor private func editTags(_ app: XCUIApplication, from entry: String) {
        let name = app.textFields["discovery-feed-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), app.debugDescription)
        // The screen under the sheet stays in the hierarchy: count what it
        // shows before editing, so only the editor's own chips are checked.
        let survivalTexts = app.staticTexts.matching(NSPredicate(format: "label == 'Survival'"))
        let survivalBehind = survivalTexts.count
        XCTAssertFalse(app.navigationBars["Most popular"].exists && entry == "Manager",
                       "Build one here doesn't also open Discovery\n" + app.debugDescription)
        if XCUIApplication.isPhone { revealInEditor(name, app) }
        name.tap()
        let clear = app.buttons["Clear name"]
        if clear.waitForExistence(timeout: 2) { clear.tap(); name.tap() }
        name.typeText("Tag Picks\n")
        // iPhone's form has the name near its end and the filters near its start.
        if XCUIApplication.isPhone { for _ in 0..<3 { app.scrollViews["discovery-feed-form"].swipeDown() } }

        let filters = app.buttons["discovery-feed-filters"]
        revealInEditor(filters, app); filters.tap()
        let browse = app.buttons["Browse all genres & tags"]
        XCTAssertTrue(browse.waitForExistence(timeout: 10), app.debugDescription); browse.tap()
        let tagsSegment = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tags'")).firstMatch
        XCTAssertTrue(tagsSegment.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(waitFor(NSPredicate(format: "label CONTAINS '480'"), tagsSegment, timeout: 15), "The taxonomy loads\n" + app.debugDescription)
        tagsSegment.tap()
        capture("\(entry)-Tags", app)
        // The tag picker lives inside the editor: while it shows, the editor is open.
        let picker = app.navigationBars["Choose genres & tags"]
        XCTAssertTrue(picker.waitForExistence(timeout: 3), "Tapping Tags keeps the editor open\n" + app.debugDescription)

        // 480 tags load lazily: find each through the search field, as a person would.
        // The picker's own field: on iPad the screen under the sheet has one too.
        if !picker.searchFields.firstMatch.exists { app.swipeDown() }
        let field = picker.searchFields.firstMatch.exists ? picker.searchFields.firstMatch
            : app.searchFields.element(boundBy: max(0, app.searchFields.count - 1))
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap(); field.typeText("Surviv")
        let survival = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Survival'")).firstMatch
        XCTAssertTrue(survival.waitForExistence(timeout: 10), "Tag search finds Survival\n" + app.debugDescription); survival.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "Time")
        let loop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Time Loop'")).firstMatch
        XCTAssertTrue(loop.waitForExistence(timeout: 10), "Tag search finds Time Loop\n" + app.debugDescription); loop.tap()
        capture("\(entry)-Tag-Search", app)
        XCTAssertTrue(picker.exists, "Searching tags keeps the editor open\n" + app.debugDescription)
        // The search bar's own Cancel, not a sheet's: the one level with the field.
        let cancels = app.buttons.matching(NSPredicate(format: "label == 'Cancel'")).allElementsBoundByIndex
        if let cancelSearch = cancels.first(where: { $0.isHittable && abs($0.frame.midY - field.frame.midY) < 40 }) { cancelSearch.tap() }

        // Back to the filters, where both tags are listed; remove Survival. The
        // picker's own back button: the screen under the sheet has a Back too.
        let back = picker.buttons.matching(NSPredicate(format: "label == 'Discovery filters' OR label == 'Back' OR label == 'Filters'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), app.debugDescription); back.tap()
        let remove = app.buttons["Remove Survival"]
        XCTAssertTrue(remove.waitForExistence(timeout: 10), "The filters list the chosen tags\n" + app.debugDescription)
        XCTAssertTrue(app.buttons["Remove Time Loop"].exists, app.debugDescription)
        remove.tap()
        XCTAssertFalse(app.buttons["Remove Survival"].exists)
        let apply = app.buttons.matching(NSPredicate(format: "identifier == 'discovery-filters-apply' OR label == 'Show results'")).firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 5), app.debugDescription); apply.tap()

        XCTAssertTrue(name.waitForExistence(timeout: 10), "The editor is still open\n" + app.debugDescription)
        XCTAssertEqual(name.value as? String, "Tag Picks", "The draft's name is kept")
        let chip = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Time Loop'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "The editor shows the chosen tag\n" + app.debugDescription)
        XCTAssertEqual(survivalTexts.count, survivalBehind, "The removed tag is gone from the editor\n" + app.debugDescription)
        capture("\(entry)-Editor-After-Tags", app)
        app.buttons["discovery-feed-save"].tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: name)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed, app.debugDescription)
    }

    // MARK: Stacks paging

    /// Trending's pages overlap; the browser lists each stack once, asks for
    /// each page once, and stops at the last page.
    @MainActor func testTrendingStacksPageWithoutRepeats() {
        let app = launchStacks(extra: ["--ui-stacks-paging"])
        openStacks(app)
        app.segmentedControls["stacks-shelf-picker"].buttons["Trending"].tap()
        XCTAssertTrue(app.buttons["stack-card-1000"].waitForExistence(timeout: 15), app.debugDescription)
        let browser = app.scrollViews["stacks-browser"].exists ? app.scrollViews["stacks-browser"] : app.scrollViews.firstMatch
        let count = app.staticTexts["stacks-count"]
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stack-card-'"))
        var repeatsOnScreen = 0
        for _ in 0..<40 {
            let shown = cards.allElementsBoundByIndex.map(\.identifier)
            repeatsOnScreen += shown.count - Set(shown).count
            if count.label == "65 stacks" && !app.activityIndicators.firstMatch.exists { break }
            browser.swipeUp(velocity: .fast)
        }
        capture("Stacks-Trending-End", app)
        XCTAssertEqual(repeatsOnScreen, 0, "No stack shows twice\n" + app.debugDescription)
        XCTAssertEqual(count.label, "65 stacks", "Every stack across the 4 pages, once\n" + app.debugDescription)
        let repeated = app.staticTexts["stacks-repeated-requests"]
        if repeated.exists { XCTAssertEqual(repeated.label, "Repeated requests: 0", "Each page is asked for once") }
        // Back to the top and down again: no more requests after the last page.
        for _ in 0..<3 { browser.swipeDown(velocity: .fast) }
        for _ in 0..<6 { browser.swipeUp(velocity: .fast) }
        XCTAssertEqual(count.label, "65 stacks")
        if repeated.exists { XCTAssertEqual(repeated.label, "Repeated requests: 0") }
    }

    // MARK: The titles-per-row button

    /// "Auto" stays on one line in the Stacks browser and Discovery, at the
    /// largest standard text size too.
    @MainActor func testTitlesPerRowButtonStaysOnOneLine() {
        for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryXXXL"] {
            let app = launchStacks(extra: ["-UIPreferredContentSizeCategoryName", size])
            openStacks(app)
            app.chooseLayout("Grid", in: "stacks-layout")
            let columns = app.buttons["stacks-columns"]
            XCTAssertTrue(columns.waitForExistence(timeout: 10), app.debugDescription)
            capture("Columns-Stacks-\(size)", app)
            let limit: CGFloat = size.hasSuffix("XXXL") ? 46 : 38
            XCTAssertLessThan(columns.frame.height, limit, "Titles per row is one line at \(size): \(columns.frame)")
            XCTAssertGreaterThanOrEqual(columns.frame.width, 44)
            app.terminate()
        }
    }

    // MARK: Scrolling costs

    /// Six pinned feeds with 24 series each, half leaving out a 400-series library.
    @MainActor func testScrollingMangaExploreWithFeeds() {
        let app = launchFeeds(extra: ["--ui-seed-feeds", "--ui-large-feeds", "--ui-large-reading-library"])
        app.openMangaExplore()
        let page = app.scrollViews["manga-explore-scroll"]
        XCTAssertTrue(page.waitForExistence(timeout: 15), app.debugDescription)
        // Load the feeds once, so the measurement is about scrolling.
        for _ in 0..<5 { page.swipeUp(velocity: .fast) }
        for _ in 0..<5 { page.swipeDown(velocity: .fast) }
        capture("Feeds-Explore", app)
        measureScrolling(page, app)
    }

    /// The same feeds on Home.
    @MainActor func testScrollingHomeWithFeeds() {
        let app = launchFeeds(extra: ["--ui-seed-feeds", "--ui-large-feeds", "--ui-large-reading-library"])
        let home = app.appTab("Home")
        if home.waitForExistence(timeout: 10) { home.tap() }
        let page = app.scrollViews["home-dashboard"]
        XCTAssertTrue(page.waitForExistence(timeout: 15), app.debugDescription)
        for _ in 0..<5 { page.swipeUp(velocity: .fast) }
        for _ in 0..<5 { page.swipeDown(velocity: .fast) }
        capture("Feeds-Home", app)
        measureScrolling(page, app)
    }

    /// One feed's full page, as a grid.
    @MainActor func testScrollingAFeedPage() {
        let app = launchFeeds(extra: ["--ui-seed-feeds", "--ui-large-feeds", "--ui-large-reading-library"])
        app.openMangaExplore()
        let shortcut = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Quiet Evenings")).firstMatch
        XCTAssertTrue(shortcut.waitForExistence(timeout: 15), app.debugDescription); shortcut.tap()
        XCTAssertTrue(element(app, "discovery-feed-title").waitForExistence(timeout: 15), app.debugDescription)
        let page = app.scrollViews.firstMatch
        for _ in 0..<3 { page.swipeUp(velocity: .fast) }
        for _ in 0..<3 { page.swipeDown(velocity: .fast) }
        capture("Feed-Page", app)
        measureScrolling(page, app)
    }

    /// Trending stacks, across all 4 pages.
    @MainActor func testScrollingTrendingStacks() {
        let app = launchStacks(extra: ["--ui-stacks-paging"])
        openStacks(app)
        app.segmentedControls["stacks-shelf-picker"].buttons["Trending"].tap()
        XCTAssertTrue(app.buttons["stack-card-1000"].waitForExistence(timeout: 15), app.debugDescription)
        let page = app.scrollViews["stacks-browser"].exists ? app.scrollViews["stacks-browser"] : app.scrollViews.firstMatch
        for _ in 0..<12 { page.swipeUp(velocity: .fast) }
        for _ in 0..<12 { page.swipeDown(velocity: .fast) }
        measureScrolling(page, app)
    }

    /// Five fast swipes down the page, measured, then back to the top unmeasured.
    @MainActor private func measureScrolling(_ page: XCUIElement, _ app: XCUIApplication) {
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStop]
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTCPUMetric(application: app),
                          XCTMemoryMetric(application: app)], options: options) {
            for _ in 0..<5 { page.swipeUp(velocity: .fast) }
            stopMeasuring()
            for _ in 0..<5 { page.swipeDown(velocity: .fast) }
        }
    }

    // MARK: Helpers

    @MainActor private func launchFeeds(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview",
                               "--ui-unified-preview", "--ui-redesign-preview", "--ui-fresh-feeds-and-chapters",
                               "--ui-classic-explore", "--ui-taxonomy-preview"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["home-actions"].waitForExistence(timeout: 20) || app.waitForExplore(timeout: 5), app.debugDescription)
        return app
    }
    @MainActor private func launchStacks(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--ui-reset-content-preferences", "--ui-phase2-preview", "--ui-customization-preview",
                               "--ui-unified-preview", "--ui-webtoon-preview", "--ui-tracking-preview",
                               "--ui-webtoon-session", UUID().uuidString, "--ui-classic-explore"] + extra
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 25), app.debugDescription)
        return app
    }
    @MainActor private func openStacks(_ app: XCUIApplication) {
        app.openMangaExplore()
        let seeAll = app.buttons["explore-stacks-see-all"]
        let page = app.scrollViews["manga-explore-scroll"]
        XCTAssertTrue(page.waitForExistence(timeout: 15), app.debugDescription)
        for _ in 0..<16 where !(seeAll.exists && seeAll.isHittable) {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)), withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTAssertTrue(seeAll.isHittable, app.debugDescription); seeAll.tap()
        XCTAssertTrue(app.segmentedControls["stacks-shelf-picker"].waitForExistence(timeout: 15), app.debugDescription)
    }
    /// Short drags below the editor's bar, so lazy sections appear without overshooting.
    @MainActor private func revealInEditor(_ item: XCUIElement, _ app: XCUIApplication) {
        let bar = app.navigationBars.containing(.button, identifier: "discovery-feed-save").firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<12 where !(item.exists && item.isHittable) {
            let top = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
            // What the feed finds stays on top of iPhone's form, so drag below it.
            let phone = XCUIApplication.isPhone
            top.withOffset(CGVector(dx: 0, dy: phone ? 520 : 300)).press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: phone ? 300 : 40)))
        }
        XCTAssertTrue(item.waitForExistence(timeout: 2) && item.isHittable, "Could not reveal \(item.identifier)\n" + app.debugDescription)
    }
    @MainActor private func waitFor(_ predicate: NSPredicate, _ item: XCUIElement, timeout: TimeInterval) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: item)], timeout: timeout) == .completed
    }
    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }
    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Build223-\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")-\(name)"
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
