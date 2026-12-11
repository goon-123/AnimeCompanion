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
    func testContinuationRequiresReadingIntentAndLoadedImagesAndOnlyAdvancesOnce() {
        var gate = WebtoonChapterContinuation(); gate.reset(chapter: "one")
        func claim(_ gate: inout WebtoonChapterContinuation, ready: Bool = true) -> Bool {
            gate.claim(chapter: "one", enabled: true, hasNext: true, atEnd: true, readingTailReady: ready, allowed: true, zoomed: false)
        }
        XCTAssertFalse(claim(&gate), "Layout and restored offsets must not auto-skip a short chapter")
        gate.didScroll(); XCTAssertFalse(claim(&gate, ready: false), "Unread pages ahead must prevent advancing")
        XCTAssertTrue(claim(&gate)); XCTAssertFalse(claim(&gate), "Repeated delegate callbacks must not skip multiple chapters")
        gate.reset(chapter: "two")
        XCTAssertFalse(claim(&gate), "An old chapter callback must not advance the new chapter")
        XCTAssertFalse(gate.claim(chapter: "two", enabled: true, hasNext: true, atEnd: true, readingTailReady: true, allowed: true, zoomed: false))
    }
    func testDisabledLastChapterZoomSheetsAndBackgroundDoNotConsumeContinuation() {
        var gate = WebtoonChapterContinuation(); gate.reset(chapter: "one"); gate.didScroll()
        for values in [(false, true, true, true, false), (true, false, true, true, false),
                       (true, true, false, true, false), (true, true, true, false, false), (true, true, true, true, true)] {
            XCTAssertFalse(gate.claim(chapter: "one", enabled: values.0, hasNext: values.1, atEnd: values.2,
                readingTailReady: true, allowed: values.3, zoomed: values.4))
        }
        XCTAssertTrue(gate.claim(chapter: "one", enabled: true, hasNext: true, atEnd: true, readingTailReady: true, allowed: true, zoomed: false))
    }
    func testContinuationIgnoresFailuresBehindViewportAndRequiresTheReadingTail() {
        let loaded: Set<Int> = [38, 39, 40, 41, 42, 43, 44, 45]
        XCTAssertTrue(WebtoonChapterContinuation.readingTailReady(from: 38, chapter: 0..<46, visible: 38...45,
            loaded: loaded, failures: [5]))
        XCTAssertFalse(WebtoonChapterContinuation.readingTailReady(from: 38, chapter: 0..<46, visible: 37...45,
            loaded: loaded, failures: [37]))
        XCTAssertFalse(WebtoonChapterContinuation.readingTailReady(from: 38, chapter: 0..<46, visible: 38...44,
            loaded: loaded.subtracting([45]), failures: []))
    }
    func testDisplayPageAtTopStartsAtTheFirstImage() {
        XCTAssertEqual(WebtoonReadingPosition.displayPage(top: 0, viewport: 250, maxScrollY: 300,
            offsets: [0, 100, 200, 300, 400], pages: 0..<4), 0)
    }
    func testDisplayPageInMiddleMovesBelowTheResumeAnchor() {
        let offsets: [CGFloat] = [0, 100, 200, 300, 400]
        XCTAssertEqual(WebtoonReadingPosition.displayPage(top: 150, viewport: 100, maxScrollY: 300,
            offsets: offsets, pages: 0..<4), 2)
        XCTAssertEqual(WebtoonReadingPosition.page(at: 150, offsets: offsets, pages: 0..<4), 1)
    }
    func testDisplayPageAtMaximumScrollShowsPage46AcrossShortCredits() {
        let fullPages: [CGFloat] = (0...39).map { index in CGFloat(index) * 100 }
        let credits: [CGFloat] = (1...7).map { index in 3900 + CGFloat(index) * 20 }
        let offsets = fullPages + credits
        let maxScroll = CGFloat(3850)
        XCTAssertEqual(WebtoonReadingPosition.page(at: maxScroll, offsets: offsets, pages: 0..<46), 38)
        XCTAssertEqual(WebtoonReadingPosition.displayPage(top: maxScroll, viewport: 370, maxScrollY: maxScroll,
            offsets: offsets, pages: 0..<46), 45)
    }
    func testDisplayPageInOnePageChapterStaysLocalToThatChapter() {
        XCTAssertEqual(WebtoonReadingPosition.displayPage(top: 800, viewport: 500, maxScrollY: 0,
            offsets: [0, 800, 1000], pages: 1..<2), 1)
    }
    func testFastAutoScrollExtendsReadAheadAndKeepsConcurrencyBounded() {
        XCTAssertEqual(WebtoonReadAhead.distance(viewport: 700, speed: 45), 2800)
        XCTAssertEqual(WebtoonReadAhead.distance(viewport: 700, speed: 480), 2800)
        XCTAssertEqual(WebtoonReadAhead.distance(viewport: 700, speed: 1200), 6000)
        XCTAssertEqual(WebtoonReadAhead.concurrentLoads, 5)
    }
    func testAutomaticNextDefaultsOnForOldSavedReaderSettingsAndSavesAnOptOut() throws {
        var old = try JSONDecoder().decode(WebtoonPreferences.self, from: Data(#"{"autoScrollSpeed":120,"holdToScroll":false}"#.utf8))
        XCTAssertTrue(old.autoLoadNextChapter); XCTAssertEqual(old.autoScrollSpeed, 120); XCTAssertFalse(old.holdToScroll)
        old.autoLoadNextChapter = false
        let restored = try JSONDecoder().decode(WebtoonPreferences.self, from: JSONEncoder().encode(old))
        XCTAssertFalse(restored.autoLoadNextChapter); XCTAssertEqual(restored.autoScrollSpeed, 120)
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
