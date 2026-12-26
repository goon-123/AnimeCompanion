import XCTest
@testable import AnimeCore

final class ExploreLayoutTests: XCTestCase {
    func testPlainAndRankedTrendingKeepIndependentVisibilityOnExploreAndHome() {
        for surface in [ExploreSurface.anime, .discovery, .grid] {
            var value = ExplorePreferences(surface: surface)
            // Anime shows the Top 10 and leaves the plain list out until it is asked for.
            XCTAssertEqual(value.visible.contains(.catalog(.trending)), surface != .anime)
            XCTAssertTrue(value.visible.contains(.catalog(.topTen)))
            value.setVisible(.catalog(.trending), true)
            value.setVisible(.catalog(.topTen), false)
            let restored = ExplorePreferences(surface: surface, saved: value.saved)
            XCTAssertTrue(restored.visible.contains(.catalog(.trending)))
            XCTAssertFalse(restored.visible.contains(.catalog(.topTen)))
        }
        var home = HomePreferences()
        XCTAssertFalse(home.visible.contains(.trendingAnime))
        XCTAssertFalse(home.visible.contains(.trendingAnimePlain))
        home.setVisible(.trendingAnimePlain, true)
        XCTAssertTrue(HomePreferences(saved: home.saved).visible.contains(.trendingAnimePlain))
        XCTAssertFalse(HomePreferences(saved: home.saved).visible.contains(.trendingAnime))
    }

    func testCollectionSizesPersistIndependentlyAcrossRowsAndExploreDesigns() {
        var value = ExplorePreferences(surface: .anime)
        XCTAssertEqual(value.cardSize(for: .studios), .small)
        XCTAssertEqual(value.cardSize(for: .animeGenres), .small)
        value.setCardSize(.large, for: .studios)
        value.setCardSize(.medium, for: .animeGenres)
        value.setCardSize(.large, for: .trending)
        let restored = ExplorePreferences(surface: .anime, saved: value.saved)
        XCTAssertEqual(restored.cardSize(for: .studios), .large)
        XCTAssertEqual(restored.cardSize(for: .animeGenres), .medium)
        XCTAssertEqual(restored.cardSize(for: .trending), .small)
        XCTAssertEqual(ExplorePreferences(surface: .discovery).cardSize(for: .studios), .small)
        let malformed = #"{"order":[],"hidden":[],"cardSizes":{"studios":"future","animeGenres":"large","trending":"large"}}"#
        let bounded = ExplorePreferences(surface: .anime, saved: malformed)
        XCTAssertEqual(bounded.cardSize(for: .studios), .small)
        XCTAssertEqual(bounded.cardSize(for: .animeGenres), .large)
        XCTAssertEqual(bounded.cardSize(for: .trending), .small)
    }

    func testOldRankedTrendingChoiceMigratesOnceWithoutMovingSavedRows() {
        let legacy = #"{"order":["catalog.topAnime","catalog.trending","catalog.seasonal"],"hidden":["catalog.trending"]}"#
        var value = ExplorePreferences(surface: .anime, saved: legacy)
        XCTAssertEqual(Array(value.order.prefix(4)), [.catalog(.topAnime), .catalog(.trending), .catalog(.topTen), .catalog(.seasonal)])
        XCTAssertFalse(value.visible.contains(.catalog(.topTen)))
        value.setVisible(.catalog(.trending), true)
        let restored = ExplorePreferences(surface: .anime, saved: value.saved)
        XCTAssertEqual(restored.order, value.order)
        XCTAssertFalse(restored.visible.contains(.catalog(.topTen)))
        XCTAssertTrue(restored.visible.contains(.catalog(.trending)))
        XCTAssertEqual(restored.order.filter { $0 == .catalog(.topTen) }.count, 1)
    }

    func testWidgetCanSitBetweenCatalogRowsAndKeepIndependentOptionsAfterRelaunch() {
        var home = HomePreferences()
        home.setCount(10, for: .watching)
        home.setLayout(.compact, for: .news)
        let homeSaved = home.saved
        var explore = ExplorePreferences(surface: .anime)
        explore.addWidget(.watching, copying: home)
        explore.addWidget(.news, copying: home)
        let position = explore.order.firstIndex(of: .widget(.watching))!
        explore.move(fromOffsets: IndexSet(integer: position), toOffset: 2)
        explore.setVisible(.catalog(.trending), false)
        explore.widgetOptions.setCount(3, for: .watching)
        let restored = ExplorePreferences(surface: .anime, saved: explore.saved)
        XCTAssertEqual(restored.order[2], .widget(.watching))
        XCTAssertEqual(restored.widgetOptions.count(for: .watching), 3)
        XCTAssertEqual(restored.widgetOptions.layout(for: .news), .compact)
        XCTAssertFalse(restored.visible.contains(.catalog(.trending)))
        XCTAssertEqual(restored, explore)
        XCTAssertEqual(home.saved, homeSaved)
        XCTAssertFalse(ExplorePreferences(surface: .discovery).hasWidgets)
        XCTAssertEqual(Set(ExploreSurface.allCases.map(\.storageKey)).count, 6)
        XCTAssertFalse(ExploreSurface.allCases.map(\.storageKey).contains(HomePreferences.storageKey))
    }
    func testHideAllRetainsAddedWidgetsAndUnhidingDoesNotMoveThemOrOverwriteOptions() {
        var explore = ExplorePreferences(surface: .discovery)
        explore.addWidget(.weekly, copying: HomePreferences())
        explore.move(.widget(.weekly), by: -1)
        let order = explore.order
        explore.setAllVisible(false)
        var restored = ExplorePreferences(surface: .discovery, saved: explore.saved)
        XCTAssertTrue(restored.visible.isEmpty)
        restored.addWidget(.weekly, copying: HomePreferences())
        XCTAssertEqual(restored.order, order)
        XCTAssertEqual(restored.visible, [.widget(.weekly)])
        restored.setAllVisible(true)
        XCTAssertEqual(restored.visible, order)
        XCTAssertFalse(restored.order.contains(.widget(.community)))
    }
    func testCorruptDuplicateForeignAndFutureRowsDoNotDisplaceValidRows() {
        let saved = #"{"order":["catalog.topAnime","widget.weekly","catalog.topAnime","catalog.genres","catalog.unknown","widget.unknown"],"hidden":["widget.weekly","widget.unknown","catalog.genres"]}"#
        let restored = ExplorePreferences(surface: .anime, saved: saved)
        XCTAssertEqual(Array(restored.order.prefix(2)), [.catalog(.topAnime), .widget(.weekly)])
        XCTAssertEqual(restored.hidden, [.widget(.weekly)])
        XCTAssertEqual(restored.order.count, ExploreSurface.anime.catalog.count + 1)
        for value in ["", "{broken", String(repeating: "a", count: 65_537)] {
            XCTAssertEqual(ExplorePreferences(surface: .anime, saved: value).visible, ExploreSurface.anime.defaultRows)
        }
    }
    func testMultipleMovesUseOriginalIndicesAndHiddenNeighborsAreSkipped() {
        var value = ExplorePreferences(surface: .anime)
        let original = value.order
        value.move(fromOffsets: IndexSet([0, 2]), toOffset: original.count)
        XCTAssertEqual(Array(value.order.suffix(2)), [original[0], original[2]])
        value.setVisible(value.order[1], false)
        let nextVisible = value.visible[1]
        value.move(nextVisible, by: -1)
        XCTAssertEqual(value.visible.first, nextVisible)
        let before = value
        value.move(fromOffsets: IndexSet(integer: 999), toOffset: 0)
        value.move(fromOffsets: IndexSet(integer: 0), toOffset: -1)
        XCTAssertEqual(value, before)
    }
    func testHomeShortcutChoicesAreCopiedAndThenStayIndependent() {
        var home = HomePreferences()
        home.setShortcuts([.community, .news])
        var explore = ExplorePreferences(surface: .grid)
        explore.addWidget(.featureLinks, copying: home)
        XCTAssertEqual(explore.widgetOptions.shortcuts, home.shortcuts)
        explore.widgetOptions.setShortcuts([.library, .news])
        explore.setVisible(.widget(.featureLinks), false)
        explore.addWidget(.featureLinks, copying: home)
        XCTAssertEqual(explore.widgetOptions.shortcuts[0], .library)
        XCTAssertEqual(home.shortcuts[0], .community)
    }
    func testPhonePagesStartInTheirOwnOrderAndKeepNoFeeds() {
        let reading = ExplorePreferences(surface: .phoneReading)
        XCTAssertEqual(reading.visible, [.formats, .stacks, .yourReading, .personal, .readingTrending, .newReleases, .popular, .topReading, .rising, .recentlyAdded, .gems, .genres].map(ExploreRow.catalog))
        XCTAssertEqual(reading.hidden, [])
        // Its lists are tabs in one place; formats and genres stay apart.
        XCTAssertEqual(reading.blocks(feeds: []).map(\.shelves), [[], [], [], [], [.trending, .newReleases, .popular, .topRated, .rising, .recentlyAdded, .hiddenGems], []])
        let anime = ExplorePreferences(surface: .phoneAnime)
        XCTAssertEqual(anime.visible, [.catalog(.spotlight), .catalog(.animeFormats), .catalog(.topTen), .catalog(.seasonal), .widget(.seasonCountdown), .catalog(.upcoming), .catalog(.topAnime),
                                       .catalog(.animeGenres), .catalog(.studios)])
        for surface in [ExploreSurface.phoneAnime, .phoneReading] {
            var value = ExplorePreferences(surface: surface)
            value.pinFeed(UUID())
            XCTAssertTrue(value.feeds.isEmpty)
            value.move(.catalog(surface.catalog[0]), by: 1)
            value.setVisible(.catalog(surface.catalog[1]), false)
            XCTAssertEqual(ExplorePreferences(surface: surface, saved: value.saved), value)
        }
        XCTAssertEqual(ExploreSurface.phoneReading.title(.catalog(.topReading)), "Top rated")
        XCTAssertTrue(anime.showsPicture); XCTAssertFalse(reading.showsPicture)
        // Build 245 saved the anime page without a picture. It's back on top, and can be turned off.
        let without = #"{"version":3,"order":["catalog.topTen","catalog.animeFormats"],"hidden":["catalog.studios"]}"#
        var kept = ExplorePreferences(surface: .phoneAnime, saved: without)
        XCTAssertEqual(Array(kept.order.prefix(3)), [.catalog(.spotlight), .catalog(.topTen), .catalog(.animeFormats)])
        XCTAssertTrue(kept.showsPicture)
        kept.setVisible(.catalog(.spotlight), false)
        XCTAssertFalse(ExplorePreferences(surface: .phoneAnime, saved: kept.saved).showsPicture)
        XCTAssertEqual(ExploreSurface.reading.title(.catalog(.topReading)), "Top rated reads")
    }
    func testAnArrangedIPhonePageGathersItsListsIntoTabsOnce() {
        // Build 248: a row for each list, two of them left out, one moved and one hidden.
        let earlier = #"{"version":3,"order":["catalog.popular","catalog.formats","catalog.personal","catalog.stacks","catalog.yourReading","catalog.newReleases","catalog.recentlyAdded","catalog.topReading","catalog.readingTrending","catalog.rising","catalog.gems","catalog.genres"],"hidden":["catalog.gems","catalog.newReleases","catalog.rising"]}"#
        var page = ExplorePreferences(surface: .phoneReading, saved: earlier)
        XCTAssertEqual(page.order, [.readingTrending, .newReleases, .popular, .topReading, .rising, .recentlyAdded, .gems, .formats, .personal, .stacks, .yourReading, .genres].map(ExploreRow.catalog))
        XCTAssertEqual(page.hidden, [.catalog(.newReleases)])
        XCTAssertEqual(page.blocks(feeds: []).first?.shelves, [.trending, .popular, .topRated, .rising, .recentlyAdded, .hiddenGems])
        // What is arranged from here on stays.
        page.setVisible(.catalog(.rising), false); page.move(.catalog(.gems), by: 3)
        XCTAssertEqual(ExplorePreferences(surface: .phoneReading, saved: page.saved), page)
        // Someone who left every list out keeps it that way.
        let none = #"{"version":3,"order":["catalog.formats","catalog.popular"],"hidden":["catalog.gems","catalog.newReleases","catalog.popular","catalog.readingTrending","catalog.recentlyAdded","catalog.rising","catalog.topReading"]}"#
        XCTAssertTrue(ExplorePreferences(surface: .phoneReading, saved: none).blocks(feeds: []).allSatisfy(\.shelves.isEmpty))
    }
    func testPhonePagesTakeAddedWidgetsAndHiddenRowsFromTheSharedOnes() {
        XCTAssertNil(ExplorePreferences.phone(.phoneReading, from: ExplorePreferences(surface: .reading)))
        XCTAssertNil(ExplorePreferences.phone(.phoneAnime, from: ExplorePreferences(surface: .anime)))
        var home = HomePreferences(); home.setLayout(.compact, for: .news)
        var reading = ExplorePreferences(surface: .reading)
        reading.addWidget(.news, copying: home)
        reading.setVisible(.catalog(.stacks), false)
        reading.pinFeed(UUID())
        let phone = ExplorePreferences.phone(.phoneReading, from: reading)
        XCTAssertEqual(phone?.order.last, .widget(.news))
        XCTAssertEqual(phone?.widgetOptions.layout(for: .news), .compact)
        XCTAssertEqual(phone?.hidden, [.catalog(.stacks)])
        XCTAssertEqual(phone?.feeds, [])
        var anime = ExplorePreferences(surface: .anime)
        anime.setVisible(.widget(.seasonCountdown), false)
        anime.setVisible(.catalog(.spotlight), false)
        anime.setCardSize(.large, for: .studios)
        let shows = ExplorePreferences.phone(.phoneAnime, from: anime)
        XCTAssertEqual(shows?.visible.contains(.widget(.seasonCountdown)), false)
        XCTAssertEqual(shows?.cardSize(for: .studios), .large)
        XCTAssertEqual(shows?.showsPicture, false)
        XCTAssertEqual(anime, ExplorePreferences(surface: .anime, saved: anime.saved))
    }
}
