import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AnimeCore

final class DefaultLayoutTests: XCTestCase {
    func testHomeShipsWithRequestedSectionsAndCatchUpShortcut() {
        let value = HomePreferences()
        XCTAssertEqual(value.visible, [.greeting, .watching, .reading, .welcome, .syncStatus, .featureLinks,
            .weekly, .nextEpisode, .newChapters, .tonightPick, .news, .community, .activity, .libraryStats])
        XCTAssertEqual(value.pictures, [.watching, .reading])
        XCTAssertEqual(value.style(for: .weekly), .grid); XCTAssertEqual(value.style(for: .featureLinks), .carousel)
        XCTAssertEqual(value.shortcuts, [.calendar, .catchUp, .news, .reading, .community, .sourcesPlayback, .recommendations, .settings])
        XCTAssertEqual(HomePreferences(saved: value.saved), value)
    }
    func testOldDefaultShortcutsUpgradeWithoutReplacingCustomizedSlots() {
        let stock = HomePreferences(saved: #"{"version":4,"order":["greeting"],"hidden":[],"shortcuts":["calendar","airing","news"]}"#)
        XCTAssertEqual(stock.shortcuts.prefix(3), [.calendar, .catchUp, .news])
        let custom = HomePreferences(saved: #"{"version":4,"order":["reading","greeting"],"hidden":["search"],"shortcuts":["community","airing","news"]}"#)
        XCTAssertEqual(custom.shortcuts.prefix(3), [.community, .airing, .news])
        var explicitAiring = HomePreferences()
        explicitAiring.setShortcuts([.calendar, .airing, .news])
        XCTAssertEqual(HomePreferences(saved: explicitAiring.saved).shortcuts, [.calendar, .airing, .news])
    }
    func testRemovedCinematicSpotlightCannotReturnThroughOldSavedLayouts() {
        let old = HomePreferences(saved: #"{"version":4,"order":["greeting","cinematicSpotlight","search"],"hidden":["news"]}"#)
        XCTAssertFalse(old.saved.contains("cinematicSpotlight"))
        XCTAssertTrue(old.hidden.contains(.news))
        let explore = ExplorePreferences(surface: .anime, saved: #"{"order":["widget.cinematicSpotlight","catalog.trending"],"hidden":[]}"#)
        XCTAssertFalse(explore.saved.contains("cinematicSpotlight"))
    }
    func testAnimeShipsWithItsPictureTheCountdownAndTheTopTenFirst() {
        let value = ExplorePreferences(surface: .anime)
        XCTAssertEqual(value.visible, [.catalog(.spotlight), .widget(.seasonCountdown), .catalog(.topTen), .catalog(.seasonal), .catalog(.upcoming),
            .catalog(.previousSeason), .catalog(.topAnime), .catalog(.studios), .catalog(.animeGenres)])
        XCTAssertEqual(value.widgetOptions.layout(for: .seasonCountdown), .compact)
        XCTAssertEqual(value.hidden, [.catalog(.trending)])
        XCTAssertTrue(value.showsPicture)
        XCTAssertEqual(ExplorePreferences(surface: .anime, saved: value.saved), value)
    }
    func testTheDefaultOfEarlierBuildsBecomesTodaysAndAnArrangedPageStays() throws {
        func saved(_ order: [String], hidden: [String], version: Int = 2) throws -> String {
            let data = try JSONSerialization.data(withJSONObject: ["version": version, "order": order, "hidden": hidden] as [String: Any])
            return String(decoding: data, as: UTF8.self)
        }
        let order = ["catalog.spotlight", "catalog.trending", "catalog.topTen", "catalog.seasonal", "catalog.previousSeason", "catalog.topAnime",
                     "widget.seasonCountdown", "catalog.upcoming", "catalog.studios", "catalog.animeGenres"]
        let hidden = ["catalog.topTen", "catalog.studios", "catalog.animeGenres"]
        XCTAssertEqual(ExplorePreferences(surface: .anime, saved: try saved(order, hidden: hidden)), ExplorePreferences(surface: .anime))
        // One row hidden, or one row moved, is an arrangement of someone's own.
        let less = ExplorePreferences(surface: .anime, saved: try saved(order, hidden: hidden + ["catalog.upcoming"]))
        XCTAssertEqual(less.order.map(\.id), order)
        XCTAssertFalse(less.visible.contains(.catalog(.upcoming)))
        XCTAssertFalse(less.visible.contains(.catalog(.topTen)))
        XCTAssertTrue(less.visible.contains(.catalog(.trending)))
        // Saved by this version, the same rows are what was chosen now.
        XCTAssertEqual(ExplorePreferences(surface: .anime, saved: try saved(order, hidden: hidden, version: 3)).order.map(\.id), order)
        // Reading: nobody changed the order, but two feeds were pinned to it.
        let first = UUID(), second = UUID()
        var rows = ExploreSurface.reading.catalog.map { ExploreRow.catalog($0).id }
        rows.insert(contentsOf: ["feed." + first.uuidString, "feed." + second.uuidString], at: 2)
        let reading = ExplorePreferences(surface: .reading, saved: try saved(rows, hidden: []))
        XCTAssertEqual(reading.order.filter { $0.feedID == nil }, ExploreSurface.reading.defaultOrder)
        XCTAssertEqual(Set(reading.order.compactMap(\.feedID)), [first, second])
        XCTAssertTrue(reading.hidden.isEmpty)
    }
    func testReadingListsNextToEachOtherShareOnePlace() {
        var value = ExplorePreferences(surface: .reading)
        XCTAssertEqual(value.blocks(feeds: []).map { $0.rows.map(\.id) }, [
            ["catalog.personal"], ["catalog.yourReading"],
            ["catalog.rising", "catalog.popular", "catalog.topReading", "catalog.newReleases", "catalog.recentlyAdded", "catalog.gems", "catalog.readingTrending"],
            ["catalog.stacks"], ["catalog.formats", "catalog.genres"]])
        XCTAssertEqual(value.blocks(feeds: [])[2].shelves, [.rising, .popular, .topRated, .newReleases, .recentlyAdded, .hiddenGems, .trending])
        // A hidden list drops its tab.
        value.setVisible(.catalog(.popular), false)
        XCTAssertEqual(value.blocks(feeds: [])[2].shelves.first, .rising)
        XCTAssertFalse(value.blocks(feeds: [])[2].shelves.contains(.popular))
        // A block moves with everything in it, and hidden rows stay where they are.
        let lists = value.blocks(feeds: [])[2]
        value.move(lists, by: 1, feeds: [])
        XCTAssertEqual(value.blocks(feeds: []).map { $0.rows.first?.id }, ["catalog.personal", "catalog.yourReading", "catalog.stacks", "catalog.rising", "catalog.formats"])
        value.move(value.blocks(feeds: [])[3], by: -2, feeds: [])
        XCTAssertEqual(value.blocks(feeds: []).map { $0.rows.first?.id }, ["catalog.personal", "catalog.rising", "catalog.yourReading", "catalog.stacks", "catalog.formats"])
        XCTAssertEqual(Set(value.order), Set(ExploreSurface.reading.defaultOrder))
        // Nothing happens past either end.
        let before = value
        value.move(value.blocks(feeds: [])[0], by: -1, feeds: [])
        XCTAssertEqual(value, before)
        XCTAssertEqual(ExplorePreferences(surface: .reading, saved: value.saved), value)
    }
    func testAPinnedFeedStandsBetweenTheListsItWasPlacedBetween() {
        let feed = UUID()
        var value = ExplorePreferences(surface: .reading)
        value.pinFeed(feed)
        XCTAssertTrue(value.blocks(feeds: [feed]).contains(ExploreBlock([.feed(feed)])))
        XCTAssertFalse(value.blocks(feeds: []).contains(ExploreBlock([.feed(feed)])))
        value.setVisible(.catalog(.spotlight), false)
        XCTAssertFalse(value.showsPicture)
    }
    func testUntouchedAnimeStockLayoutUpgradesWhileCustomLayoutsStaySaved() {
        let ids = ExploreSurface.anime.catalog.map { ExploreRow.catalog($0).id }
        let data = try! JSONSerialization.data(withJSONObject: ["order": ids, "hidden": [String]()])
        let stock = ExplorePreferences(surface: .anime, saved: String(decoding: data, as: UTF8.self))
        XCTAssertEqual(stock.visible, ExploreSurface.anime.defaultRows)
        var custom = stock
        custom.setVisible(.catalog(.studios), true)
        custom.setVisible(.catalog(.trending), false)
        custom.setCardSize(.large, for: .studios)
        custom.move(.catalog(.topAnime), by: -1)
        let reopened = ExplorePreferences(surface: .anime, saved: custom.saved)
        XCTAssertEqual(reopened, custom)
        custom.setAllVisible(false)
        XCTAssertTrue(ExplorePreferences(surface: .anime, saved: custom.saved).visible.isEmpty)
    }
    func testCommunityExposesOnlyAniListAndMigratesRemovedDestinations() {
        XCTAssertEqual(CommunityFilter.feedCases, [.season, .myShows])
        XCTAssertEqual(CommunityFilter.general.feedFilter, .season)
        XCTAssertEqual(CommunityFilter.episodes.feedFilter, .season)
        XCTAssertEqual(CommunityDestination.allCases, [.aniList])
        XCTAssertEqual(CommunityDestination(preference: "reddit"), .aniList)
        XCTAssertEqual(CommunityDestination(preference: "myAnimeList"), .aniList)
        XCTAssertNil(CommunityDestination.aniList.websiteURL)
        XCTAssertEqual(CommunityDestination(preference: "fapservice"), .aniList)
    }
    func testCommunityCachesAreScopedByShowsAndAdultPreferences() {
        XCTAssertNotEqual(HomeCommunityClient.cacheKey(mediaIDs: [1], includeAdult: false), HomeCommunityClient.cacheKey(mediaIDs: [2], includeAdult: false))
        XCTAssertNotEqual(HomeCommunityClient.cacheKey(mediaIDs: [1], includeAdult: false), HomeCommunityClient.cacheKey(mediaIDs: [1], includeAdult: true))
        XCTAssertEqual(HomeCommunityClient.cacheKey(mediaIDs: [2, 1, 2], includeAdult: false), HomeCommunityClient.cacheKey(mediaIDs: [1, 2], includeAdult: false))
    }
    func testEmptyCommunityScopeDoesNotRequestGeneralAnime() async throws {
        let client = HomeCommunityClient(api: AniListClient(transport: NeverCommunityTransport(), minimumRequestInterval: 0), cache: HomeContentCache(directory: nil))
        let result = try await client.feed(mediaIDs: [], includeAdult: false)
        XCTAssertTrue(result.value.threads.isEmpty)
        XCTAssertFalse(result.value.hasNextPage)
    }
}

private struct NeverCommunityTransport: HTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { XCTFail("Empty scope must not request the general feed"); throw URLError(.badURL) }
}
