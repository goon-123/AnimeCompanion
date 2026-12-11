import XCTest
@testable import AnimeCore

final class LibraryCustomizationTests: XCTestCase {
    func testDefaultFocusesHomeExploreAndLibrary() {
        let value = AppTabPreferences()
        XCTAssertEqual(value.visible, [.home, .explore, .library])
        XCTAssertEqual(value.hidden, [.downloads]); XCTAssertEqual(value.selection(for: .manga), .explore)
        XCTAssertFalse(value.order.contains(.schedule)); XCTAssertFalse(value.order.contains(.news))
    }
    func testReorderHideAndRelaunchPreserveRemainingTabsAndHomeFallback() {
        var value = AppTabPreferences(order: [.news, .manga, .library, .explore, .schedule], hidden: [])
        value.setVisible(.manga, false); value.setVisible(.library, false)
        let reopened = AppTabPreferences(saved: value.saved)
        XCTAssertEqual(reopened, value); XCTAssertEqual(reopened.visible, [.home, .explore])
        XCTAssertEqual(reopened.selection(for: .library), .home)
        XCTAssertEqual(reopened.selection(for: .schedule), .home)
        XCTAssertEqual(reopened.selection(for: .news), .home)
        value.setVisible(.manga, true)
        XCTAssertEqual(value.visible, [.home, .explore])
    }
    func testLastTabCannotBeHiddenAndDamagedOrOlderPreferencesAreRepaired() {
        var value = AppTabPreferences(order: [.news], hidden: Set(AppTab.allCases.filter { $0 != .news }))
        value.setVisible(.home, false); XCTAssertEqual(value.visible, [.home])
        value.setVisible(.schedule, true); value.setVisible(.news, true)
        XCTAssertEqual(value.visible, [.home])
        let old = AppTabPreferences(saved: #"{"order":["news","news","retired-tab"],"hidden":["manga","retired-tab"]}"#)
        XCTAssertEqual(old.order, [.home, .explore, .library, .downloads])
        XCTAssertEqual(old.hidden, [.downloads])
        let hidden = AppTabPreferences(saved: #"{"order":[],"hidden":["explore","library","manga","schedule","news"]}"#)
        XCTAssertEqual(hidden.visible, [.home])
        XCTAssertEqual(AppTabPreferences(saved: "invalid"), AppTabPreferences())
    }
    func testAppendingChapterKeepsExistingPagesAndRestartsChapterPageNumbers() throws {
        var strip = WebtoonPageStrip()
        let first = SourceMangaChapter(url: "/one", name: "Chapter 1")
        let second = SourceMangaChapter(url: "/two", name: "Chapter 2")
        let a = SourceMangaImage(index: 19, imageURL: "https://owned.example/one")
        let b = SourceMangaImage(index: 3, imageURL: "https://owned.example/two")
        XCTAssertTrue(strip.append(first, pages: [a, a]))
        XCTAssertTrue(strip.append(second, pages: [b]))
        XCTAssertFalse(strip.append(second, pages: [b]))
        XCTAssertFalse(strip.append(.init(url: "/empty", name: "Empty"), pages: []))
        XCTAssertEqual(strip.pages, [a, a, b])
        XCTAssertEqual(strip.chapter(url: first.url)?.range, 0..<2)
        XCTAssertEqual(strip.chapter(at: 1)?.localPage(1), 1)
        let next = try XCTUnwrap(strip.chapter(at: 2))
        XCTAssertEqual(next.chapter, second)
        XCTAssertEqual(next.localPage(2), 0)
        XCTAssertNil(strip.chapter(at: 3))
    }
    func testLegacyReaderSettingsKeepOtherPreferences() throws {
        let bytes = Data(#"{"autoLoadNextChapter":false,"autoScrollSpeed":120,"holdToScroll":false}"#.utf8)
        let old = try JSONDecoder().decode(WebtoonPreferences.self, from: bytes)
        XCTAssertEqual(old.autoScrollSpeed, 120)
        XCTAssertFalse(old.holdToScroll)
    }
    private func anime(_ id: Int = 73, adult: Bool = false, status: String = "CURRENT") throws -> LibraryEntry {
        try JSONDecoder().decode(LibraryEntry.self, from: Data("{\"id\":\(id),\"mediaId\":\(id),\"status\":\"\(status)\",\"progress\":3,\"media\":{\"id\":\(id),\"title\":{\"english\":\"Harbor Anime\",\"romaji\":\"Owned alternate alias\"},\"isAdult\":\(adult)}}".utf8))
    }
    private func book(_ id: Int = 73, rating: String = "safe", state: String = "reading") throws -> MangaBakaLibraryEntry {
        try JSONDecoder().decode(MangaBakaLibraryEntry.self, from: Data("{\"series_id\":\(id),\"state\":\"\(state)\",\"progress_chapter\":4.5,\"series\":{\"id\":\(id),\"title\":\"Harbor Book\",\"content_rating\":\"\(rating)\",\"type\":\"novel\"}}".utf8))
    }
    func testCombinedLibraryKeepsProviderIdentitiesAndOriginalProgressUnits() throws {
        let watchedEntry = try anime(), readEntry = try book()
        let items = CombinedLibraryItem.merge(anime: [watchedEntry, watchedEntry], reading: [readEntry, readEntry], includeAdult: false)
        XCTAssertEqual(Set(items.map(\.id)), ["anilist:73", "mangabaka:73"])
        XCTAssertEqual(items.count, 2, "An adaptation and its original book are independent entries")
        for item in items {
            switch item { case .anime(let value): XCTAssertEqual(value.progressValue, 3)
            case .reading(let value): XCTAssertEqual(value.chapter, 4.5) }
        }
    }
    func testCombinedStatusAndAliasSearchComposeAndMatureContentIsFilteredImmediately() throws {
        let watched = try [anime(), anime(74, status: "PLANNING"), anime(75, adult: true)]
        let books = try [book(), book(74, rating: "erotica"), book(75, state: "paused"), book(76, rating: "unknown")]
        let safe = CombinedLibraryItem.merge(anime: watched, reading: books, includeAdult: false, status: .active)
        XCTAssertEqual(Set(safe.map(\.id)), ["anilist:73", "mangabaka:73"])
        let mature = CombinedLibraryItem.merge(anime: watched, reading: books, includeAdult: true, status: .active)
        XCTAssertEqual(Set(mature.map(\.id)), ["anilist:73", "anilist:75", "mangabaka:73", "mangabaka:74", "mangabaka:76"])
        let alias = CombinedLibraryItem.merge(anime: watched, reading: books, includeAdult: false, query: "alternate alias", status: .planned)
        XCTAssertEqual(alias.map(\.id), ["anilist:74"])
        let paused = CombinedLibraryItem.merge(anime: watched, reading: books, includeAdult: false, status: .paused)
        XCTAssertEqual(paused.map(\.id), ["mangabaka:75"])
    }
}
