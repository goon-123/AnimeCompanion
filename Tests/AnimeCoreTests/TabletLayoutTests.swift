import XCTest
@testable import AnimeCore

final class TabletLayoutTests: XCTestCase {
    func testSidebarDefaultRetainsEveryExplicitLegacyLayout() {
        XCTAssertEqual(TabletLayout(preference: nil), .fullWidth)
        XCTAssertEqual(TabletLayout(preference: "old-or-invalid"), .fullWidth)
        for layout in TabletLayout.allCases { XCTAssertEqual(TabletLayout(preference: layout.rawValue), layout) }
    }
    func testSplitBrowsingGetsMostOfTheWindowWithSensibleBounds() {
        XCTAssertEqual(TabletLayout.browseWidth(windowWidth: 1194), 716.4, accuracy: 0.01)
        XCTAssertEqual(TabletLayout.browseWidth(windowWidth: 1366), 819.6, accuracy: 0.01)
        XCTAssertEqual(TabletLayout.browseWidth(windowWidth: 834), 500.4, accuracy: 0.01)
        XCTAssertEqual(TabletLayout.browseWidth(windowWidth: 320), 480)
        XCTAssertEqual(TabletLayout.browseWidth(windowWidth: 10000), 820)
        for invalid in [Double.nan, .infinity, -.infinity, 0, -100] {
            XCTAssertEqual(TabletLayout.browseWidth(windowWidth: invalid), 560)
        }
    }
    func testSplitPosterDoesNotStretchThroughTheEntireTallWindow() {
        XCTAssertEqual(PosterLayout.featuredHeight(preferred: 680, viewportHeight: 1300, fillScreen: true, splitColumnWidth: 480), 720)
        XCTAssertEqual(PosterLayout.featuredHeight(preferred: 680, viewportHeight: 1300, fillScreen: false, splitColumnWidth: 400), 600)
        XCTAssertEqual(PosterLayout.featuredHeight(preferred: 680, viewportHeight: 1300, fillScreen: true), 1100)
        XCTAssertEqual(PosterLayout.featuredHeight(preferred: 680, viewportHeight: 800, fillScreen: true, splitColumnWidth: .nan), 752)
    }
    func testSplitDensityLeavesRoomForTitlesDubBadgesAndPosterActions() {
        XCTAssertEqual(PosterLayout.columns(requested: 4, availableWidth: 448, minimumWidth: 160), 2)
        XCTAssertEqual(PosterLayout.columns(requested: 4, availableWidth: 680, minimumWidth: 160), 4)
        XCTAssertEqual(PosterLayout.columns(requested: 4, availableWidth: 800), 4)
    }

    func testNavigationStartsAtTheTopAndOnlySideBySideCarriesOver() throws {
        let name = "tablet-layout-tests", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.removePersistentDomain(forName: name)
        XCTAssertEqual(TabletLayout.current(defaults), .fullWidth)
        defaults.set("sidebar", forKey: "display.ipad.layout")
        XCTAssertEqual(TabletLayout.current(defaults), .fullWidth)
        defaults.set("sideBySide", forKey: "display.ipad.layout")
        XCTAssertEqual(TabletLayout.current(defaults), .sideBySide)
        defaults.set("sidebar", forKey: TabletLayout.preferenceKey)
        XCTAssertEqual(TabletLayout.current(defaults), .sidebar)
    }

    func testEachDeviceStartsWithItsOwnViewAndCanUseTheOther() {
        XCTAssertEqual(DeviceView(saved: nil, isTablet: true), .tablet)
        XCTAssertEqual(DeviceView(saved: "junk", isTablet: false), .phone)
        XCTAssertEqual(DeviceView(saved: "phone", isTablet: true), .phone)
        XCTAssertEqual(DeviceView(saved: "tablet", isTablet: false), .tablet)
        XCTAssertTrue(LibraryLook(saved: nil).usesShelves(in: .phone)); XCTAssertFalse(LibraryLook(saved: nil).usesShelves(in: .tablet))
        XCTAssertTrue(LibraryLook(saved: "shelves").usesShelves(in: .tablet)); XCTAssertFalse(LibraryLook(saved: "wall").usesShelves(in: .phone))
        XCTAssertEqual(ReadingPageLook(saved: nil).shown(in: .phone), .phone); XCTAssertEqual(ReadingPageLook(saved: "junk").shown(in: .tablet), .tablet)
        XCTAssertEqual(ReadingPageLook(saved: "phone").shown(in: .tablet), .phone); XCTAssertEqual(ReadingPageLook(saved: "tablet").shown(in: .phone), .tablet)
        for key in [DeviceView.storageKey, LibraryLook.storageKey, ReadingPageLook.storageKey] { XCTAssertFalse(DeviceSyncPreferences.keys.contains(key), key) }
        XCTAssertTrue(DeviceSyncPreferences.keys.contains(TabletLayout.preferenceKey))
    }

    func testFeedsGatherInForYouOnTheIPadsMangaPage() {
        let first = UUID(), second = UUID()
        var page = ExplorePreferences(surface: .reading)
        page.setVisible(.catalog(.personal), false)
        page.gatherFeeds([]); XCTAssertFalse(page.visible.contains(.catalog(.personal)))
        page.gatherFeeds([first, second])
        XCTAssertEqual(page.feeds, [first, second]); XCTAssertTrue(page.visible.contains(.catalog(.personal)))
        XCTAssertTrue(ExploreSurface.reading.feedsInForYou); XCTAssertFalse(ExploreSurface.discovery.feedsInForYou)
        XCTAssertEqual(ExploreSurface.reading.title(.catalog(.personal)), "For you and feeds")
    }
}
