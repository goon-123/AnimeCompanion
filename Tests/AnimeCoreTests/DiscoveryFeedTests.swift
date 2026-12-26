import XCTest
@testable import AnimeCore

final class DiscoveryFeedTests: XCTestCase {
    private func series(_ id: Int, title: String = "Story", rating: String = "safe") throws -> MangaBakaSeries {
        try JSONDecoder().decode(MangaBakaSeries.self,
            from: Data("{\"id\":\(id),\"title\":\"\(title)\",\"content_rating\":\"\(rating)\"}".utf8))
    }
    private var query: MangaBakaQuery {
        MangaBakaQuery(shelf: .topRated, format: .manhwa, status: "releasing",
            genres: [MangaBakaGenre(value: "action", label: "Action")],
            tags: [MangaBakaTag(id: 12, name: "cultivation", path: "Theme > cultivation")],
            excludedTags: [MangaBakaTag(id: 40, name: "harem", path: "Theme > harem")],
            contentRatings: [.safe, .suggestive])
    }

    func testASuggestedNameIsNumberedWhenAFeedHasIt() {
        let query = DiscoveryFeedQuery(MangaBakaQuery(genres: [.init(value: "action", label: "Action")]))
        var feeds = DiscoveryFeeds()
        XCTAssertEqual(feeds.unusedName("Action"), "Action")
        feeds.add(DiscoveryFeed(name: "", query: query))
        XCTAssertEqual(feeds.unusedName("Action"), "Action 2")
        feeds.add(DiscoveryFeed(name: "Action 2", query: query))
        XCTAssertEqual(feeds.unusedName("Action"), "Action 3")
        let long = String(repeating: "a", count: DiscoveryFeed.nameLimit)
        feeds.add(DiscoveryFeed(name: long, query: query))
        XCTAssertEqual(feeds.unusedName(long).count, DiscoveryFeed.nameLimit)
        XCTAssertTrue(feeds.unusedName(long).hasSuffix(" 2"))
    }
    func testAFeedKeepsEveryFilterExclusionAndSort() throws {
        let feed = DiscoveryFeed(name: "", symbol: "bolt.fill", accent: .orange, query: .init(query), style: .featured, excludeLibrary: true)
        let restored = try XCTUnwrap(DiscoveryFeeds(saved: DiscoveryFeeds(items: [feed]).saved)[feed.id])
        let live = restored.query.query
        XCTAssertEqual(live.shelf, .topRated)
        XCTAssertEqual(live.format, .manhwa)
        XCTAssertEqual(live.status, "releasing")
        XCTAssertEqual(live.genres.map(\.value), ["action"])
        XCTAssertEqual(live.tags.map(\.id), [12])
        XCTAssertEqual(live.excludedTags.map(\.id), [40])
        XCTAssertEqual(live.contentRatings, [.safe, .suggestive])
        XCTAssertEqual(restored.style, .featured)
        XCTAssertEqual(restored.accent, .orange)
        XCTAssertTrue(restored.excludeLibrary)
        // The same request as the search it was saved from.
        XCTAssertEqual(MangaBakaClient.browseURL(live, page: 1, limit: 18, contentFilter: .init()),
                       MangaBakaClient.browseURL(query, page: 1, limit: 18, contentFilter: .init()))
        // An empty name gets a readable one from the filters.
        XCTAssertEqual(restored.name, "Action & Cultivation Manhwa")
        XCTAssertEqual(restored.query.chips.last, "Not Harem")
    }

    func testFeedsCanBeDuplicatedReorderedFavoritedAndDeleted() throws {
        var feeds = DiscoveryFeeds()
        let a = DiscoveryFeed(name: "Alpha", query: .init(MangaBakaQuery()))
        let b = DiscoveryFeed(name: "Beta", query: .init(MangaBakaQuery(shelf: .trending)))
        let c = DiscoveryFeed(name: "Gamma", query: .init(MangaBakaQuery(shelf: .newReleases)))
        XCTAssertTrue(feeds.add(a)); XCTAssertTrue(feeds.add(b)); XCTAssertTrue(feeds.add(c))
        XCTAssertFalse(feeds.add(a), "The same feed is not added twice")
        let copy = try XCTUnwrap(feeds.duplicate(a.id))
        XCTAssertEqual(feeds.items.map(\.name), ["Alpha", "Alpha copy", "Beta", "Gamma"])
        XCTAssertEqual(copy.query, a.query)
        XCTAssertNotEqual(copy.id, a.id)
        XCTAssertEqual(try XCTUnwrap(feeds.duplicate(a.id)).name, "Alpha copy 2")
        feeds.remove(copy.id)
        feeds.setFavorite(c.id, true)
        XCTAssertEqual(feeds.arranged.map(\.name), ["Gamma", "Alpha", "Alpha copy 2", "Beta"])
        // Moving within the non-favorites leaves the favorite where it is.
        feeds.move(favorites: false, fromOffsets: [2], toOffset: 0)
        XCTAssertEqual(feeds.arranged.map(\.name), ["Gamma", "Beta", "Alpha", "Alpha copy 2"])
        var renamed = try XCTUnwrap(feeds[b.id]); renamed.name = "  Weekly hits  "
        feeds.update(renamed)
        XCTAssertEqual(feeds[b.id]?.name, "Weekly hits")
        XCTAssertEqual(DiscoveryFeeds(saved: feeds.saved), feeds)
    }

    func testAFeedFromANewerAppStillLoads() throws {
        let json = #"[{"id":"7D2C6B4E-8E7A-4B1C-9F0A-2B3C4D5E6F70","name":"Later","symbol":"not.a.symbol","accent":"plaid","style":"hologram","query":{"shelf":"futureShelf","text":"","genres":[],"tags":[],"excludedTags":[],"contentRatings":["safe","new"]}}]"#
        let feed = try XCTUnwrap(DiscoveryFeeds(saved: json).items.first)
        XCTAssertEqual(feed.symbol, "sparkles")
        XCTAssertEqual(feed.accent, .mint)
        XCTAssertEqual(feed.style, .carousel)
        XCTAssertEqual(feed.query.query.shelf, .popular)
        XCTAssertEqual(feed.query.query.contentRatings, [.safe])
        XCTAssertTrue(DiscoveryFeeds(saved: "not json").items.isEmpty)
    }

    func testResultsRespectContentSettingsAndCanLeaveOutTheLibrary() throws {
        let feed = DiscoveryFeed(name: "Mine", query: .init(MangaBakaQuery()), excludeLibrary: true)
        let items = [try series(1, title: "Blue Lantern"), try series(2, title: "Red Harbor"), try series(3, title: "Night Market", rating: "pornographic"),
                     try series(2, title: "Red Harbor"), try series(4, title: "Shoujo Days")]
        let library = DiscoveryLibrary(ids: [1], titles: ["Shôjo Days"])
        let shown = DiscoveryFeedResults.visible(items, feed: feed, contentFilter: .init(), library: library)
        XCTAssertEqual(shown.map(\.id), [2], "Saved by ID, mature, duplicate and saved by title are left out")
        var keep = feed; keep.excludeLibrary = false
        XCTAssertEqual(DiscoveryFeedResults.visible(items, feed: keep, contentFilter: .init(), library: library).map(\.id), [1, 2, 4])
    }

    func testSnapshotsMarkNewSeriesAndAreKeptPerFeed() throws {
        XCTAssertEqual(DiscoveryFeedSnapshot.fresh([5, 6, 7], previous: [6, 7]), [5])
        XCTAssertEqual(DiscoveryFeedSnapshot.fresh([5, 6], previous: nil), [], "A first load has nothing new to point out")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = DiscoveryFeedCache(directory: directory)
        let id = UUID(), other = UUID()
        let data = Data(#"{"data":[{"id":9,"title":"Cached","content_rating":"safe"}]}"#.utf8)
        try cache.save(.init(feedID: id, signature: "s", date: Date(), data: data, fresh: [9]))
        try cache.save(.init(feedID: other, signature: "s", date: Date(), data: data, fresh: []))
        XCTAssertEqual(try XCTUnwrap(cache.load(id)).series().map(\.id), [9])
        cache.prune(keeping: [id])
        XCTAssertNotNil(cache.load(id))
        XCTAssertNil(cache.load(other))
        // The signature ignores the date, so cached new releases survive midnight.
        let feedQuery = DiscoveryFeedQuery(MangaBakaQuery(shelf: .newReleases))
        XCTAssertEqual(feedQuery.signature(contentFilter: .init(), limit: 18), feedQuery.signature(contentFilter: .init(), limit: 18))
        XCTAssertNotEqual(feedQuery.signature(contentFilter: .init(), limit: 18),
                          feedQuery.signature(contentFilter: .legacy(includeAdult: true), limit: 18))
    }

    func testFeedsPinToHomeAndExploreIndependently() {
        let id = UUID(), second = UUID()
        var home = HomePreferences()
        home.pinFeed(id); home.pinFeed(second)
        let slots = home.visibleSlots(feeds: [id, second])
        XCTAssertEqual(Array(slots.suffix(3)), [.section(.libraryStats), .feed(id), .feed(second)], "New pins end Home, in order")
        home.move(.feed(second), before: .section(.greeting))
        var restored = HomePreferences(saved: home.saved)
        XCTAssertEqual(restored.visibleSlots(feeds: [id, second]).first, .feed(second))
        XCTAssertEqual(restored.order, HomePreferences().order, "Widgets keep their order")
        // Reordering widgets alone leaves feeds where they are.
        var widgets = restored.order
        widgets.insert(widgets.removeFirst(), at: 2)
        restored.order = widgets
        XCTAssertEqual(restored.order[2], HomePreferences().order[0])
        XCTAssertEqual(restored.slots.first, .feed(second))
        XCTAssertEqual(restored.visibleSlots(feeds: [id]).contains(.feed(second)), false, "A deleted feed isn't shown")
        restored.unpinFeed(second)
        XCTAssertEqual(HomePreferences(saved: restored.saved).feeds, [id])
        restored.setAllVisible(false)
        XCTAssertTrue(restored.feeds.isEmpty)

        var explore = ExplorePreferences(surface: .reading)
        explore.pinFeed(id)
        let rows = ExplorePreferences(surface: .reading, saved: explore.saved).visible(feeds: [id])
        XCTAssertEqual(rows[rows.firstIndex(of: .catalog(.yourReading))! + 1], .feed(id))
        explore.setVisible(.feed(id), false)
        XCTAssertTrue(explore.feeds.isEmpty, "Hiding a feed row unpins it")
        var anime = ExplorePreferences(surface: .anime)
        anime.pinFeed(id)
        XCTAssertTrue(anime.feeds.isEmpty, "The anime catalog has no manga feeds")
        XCTAssertTrue(DeviceSyncPreferences.keys.contains(DiscoveryFeeds.storageKey))
    }

    func testOlderHomeFilesStillOpen() {
        let old = #"{"hidden":["welcome"],"order":["search","greeting"],"version":5}"#
        let value = HomePreferences(saved: old)
        XCTAssertEqual(Array(value.order.prefix(2)), [.search, .greeting])
        XCTAssertTrue(value.feeds.isEmpty)
        XCTAssertFalse(value.saved.contains("slots"), "Nothing new is written until a feed is pinned")
    }
}
