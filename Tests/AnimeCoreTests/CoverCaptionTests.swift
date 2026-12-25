import XCTest
@testable import AnimeCore

final class CoverCaptionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private func entry(id: Int = 10, title: String = "Harbor Lights", status: String = "CURRENT", progress: Int = 0, score: Double? = nil, updated: Int? = nil,
                       media: [String: Any] = [:], next: (episode: Int, hours: Double)? = nil) throws -> LibraryEntry {
        var anime: [String: Any] = ["id": id, "episodes": 12, "status": "FINISHED", "format": "TV", "title": ["userPreferred": title]]
        if let next { anime["nextAiringEpisode"] = ["episode": next.episode, "airingAt": Int(now.timeIntervalSince1970 + next.hours * 3600)]; anime["status"] = "RELEASING" }
        var object: [String: Any] = ["id": id, "mediaId": id, "status": status, "progress": progress, "media": anime.merging(media) { _, new in new }]
        object["score"] = score; object["updatedAt"] = updated
        return try JSONDecoder().decode(LibraryEntry.self, from: JSONSerialization.data(withJSONObject: object))
    }
    private func caption(_ entry: LibraryEntry) throws -> CoverCaption {
        let anime = try XCTUnwrap(entry.media)
        return .anime(anime, entry: entry, airing: LibraryAiringProgress(anime: anime, watched: entry.progressValue, now: now), now: now)
    }

    func testAShowStillAiringSaysHowFarBehindOrWhenTheNextOneIs() throws {
        let behind = try caption(entry(progress: 9, next: (12, 60)))
        XCTAssertEqual(behind.text, "2 behind"); XCTAssertEqual(behind.long, "2 behind · Episode 10 is next")
        XCTAssertEqual(behind.afterKind, "Episode 10, 2 behind"); XCTAssertEqual(behind.tone, .behind); XCTAssertEqual(behind.progress, 0.75)
        let caughtUp = try caption(entry(progress: 11, next: (12, 5)))
        XCTAssertEqual(caughtUp.text, "Ep 12 in 5 h"); XCTAssertEqual(caughtUp.tone, .caughtUp)
        XCTAssertEqual(try caption(entry(progress: 5, next: (6, 50))).text, "Ep 6 in 2 d")
        let premiere = try caption(entry(status: "PLANNING", next: (1, 0.5)))
        XCTAssertEqual(premiere.text, "Ep 1 in 30 min"); XCTAssertEqual(premiere.tone, .plain); XCTAssertNil(premiere.progress)
    }
    func testAFinishedShowCountsEpisodesAndNeverSaysBehind() throws {
        let watching = try caption(entry(progress: 6))
        XCTAssertEqual(watching.text, "6 of 12"); XCTAssertEqual(watching.long, "6 of 12 · Episode 7 is next"); XCTAssertEqual(watching.tone, .plain)
        XCTAssertEqual(watching.progress, 0.5)
        XCTAssertEqual(try caption(entry(status: "PLANNING")).text, "12 episodes")
        XCTAssertEqual(try caption(entry(status: "PLANNING", media: ["episodes": 1])).text, "1 episode")
        XCTAssertEqual(try caption(entry(status: "PLANNING", media: ["episodes": NSNull()])).text, "Not started")
        XCTAssertEqual(try caption(entry(progress: 40, media: ["episodes": NSNull(), "status": "HIATUS"])).text, "Episode 40")
        let done = try caption(entry(status: "COMPLETED", progress: 12))
        XCTAssertEqual(done.text, "All watched"); XCTAssertEqual(done.tone, .caughtUp); XCTAssertEqual(done.progress, 1)
        XCTAssertEqual(try caption(entry(status: "COMPLETED", progress: 3, media: ["episodes": NSNull()])).text, "Completed")
    }
    func testFilmsAndTitlesNotOutYet() throws {
        XCTAssertEqual(try caption(entry(status: "PLANNING", media: ["format": "MOVIE", "episodes": 1])).text, "Movie")
        XCTAssertEqual(try caption(entry(status: "COMPLETED", progress: 1, media: ["format": "MOVIE", "episodes": 1])).text, "Watched")
        XCTAssertEqual(try caption(entry(status: "PLANNING", media: ["status": "NOT_YET_RELEASED"])).text, "Not out yet")
        XCTAssertEqual(try caption(entry(status: "PLANNING", media: ["status": "NOT_YET_RELEASED"], next: (1, 72))).text, "Ep 1 in 3 d")
    }
    func testChaptersAndVolumes() {
        func caption(_ state: String = "reading", _ chapter: Double? = nil, of chapters: Double? = nil, volume: Double? = nil, volumes: Double? = nil, ongoing: Bool = true) -> CoverCaption {
            .reading(state: state, chapter: chapter, volume: volume, chapters: chapters, volumes: volumes, ongoing: ongoing)
        }
        let new = caption("reading", 38, of: 40)
        XCTAssertEqual(new.text, "2 new"); XCTAssertEqual(new.long, "2 new, chapter 38 of 40"); XCTAssertEqual(new.tone, .behind)
        XCTAssertEqual(caption("reading", 38, of: 40, ongoing: false).text, "Ch. 38 of 40", "A finished series has nothing new")
        XCTAssertEqual(caption("reading", 45, of: 64).text, "Ch. 45 of 64"); XCTAssertEqual(caption("reading", 45, of: 64).progress, 45 / 64)
        XCTAssertEqual(caption("reading", 10.5).text, "Ch. 10.5"); XCTAssertNil(caption("reading", 10.5).progress)
        XCTAssertEqual(caption("reading", 64, of: 64).text, "Caught up"); XCTAssertEqual(caption("reading", 64, of: 64, ongoing: false).text, "All read")
        XCTAssertEqual(caption("reading", nil, volume: 2, volumes: 5).text, "Vol. 2 of 5"); XCTAssertEqual(caption("reading", 0, volume: 3).text, "Vol. 3")
        XCTAssertEqual(caption("plan_to_read", nil, of: 1200).text, "1200 chapters"); XCTAssertEqual(caption("plan_to_read").text, "Not started")
        XCTAssertEqual(caption("plan_to_read", nil, volumes: 5).text, "5 volumes")
        XCTAssertEqual(caption("completed", 3, of: 90).text, "All read"); XCTAssertEqual(caption("completed").progress, 1)
    }
    func testSavedSeriesCountWhatIsUnread() {
        func record(_ chapters: Int?, read: Int, last: String? = nil) -> MangaReadingRecord {
            let source = MangaSourceReference(extensionID: "example.reader", sourceID: "1", name: "Paper Lantern", language: "en", homeURL: "https://reader.example")
            var record = MangaReadingRecord(title: MangaTitleReference(source: source, manga: SourceManga(url: "/a", title: "Harbor Lights")), saved: true)
            record.chapterURLs = chapters.map { (0..<$0).map { "/c\($0)" } }
            record.positions = (0..<read).map { MangaReadingPosition(chapterURL: "/c\($0)", chapterName: "Chapter \($0 + 1)", pageIndex: 9, pageCount: 10, fraction: 0, completed: true) }
            record.lastChapterURL = last
            return record
        }
        XCTAssertEqual(CoverCaption.saved(record(20, read: 1))?.text, "19 unread"); XCTAssertEqual(CoverCaption.saved(record(20, read: 1))?.progress, 0.05)
        XCTAssertEqual(CoverCaption.saved(record(4, read: 4))?.text, "All read"); XCTAssertEqual(CoverCaption.saved(record(4, read: 4))?.tone, .caughtUp)
        XCTAssertNil(CoverCaption.saved(record(nil, read: 0))); XCTAssertEqual(CoverCaption.saved(record(nil, read: 3, last: "/c2"))?.text, "Chapter 3")
        XCTAssertEqual(CoverCaption.place(MangaReadingPosition(chapterURL: "/c", chapterName: "Chapter 45", pageIndex: 11, pageCount: 30, fraction: 0)), "Chapter 45, page 12 of 30")
        XCTAssertEqual(CoverCaption.place(MangaReadingPosition(chapterURL: "/c", chapterName: "Chapter 45", pageIndex: 29, pageCount: 30, fraction: 0, completed: true)), "Chapter 45, finished")
    }

    // MARK: Orders

    func testAnimeOrdersKeepMissingValuesLastBothWays() throws {
        let values = try [entry(id: 1, title: "Alder", progress: 3, score: 6, updated: 5, next: (4, 9)), entry(id: 2, title: "Birch", progress: 8, updated: 9, next: (5, 2)),
                          entry(id: 3, title: "Cedar", progress: 3, score: 9)]
        func ids(_ sort: AnimeLibrarySort, _ reversed: Bool = false) -> [Int] { sort.sorted(values, reversed: reversed) { $0.mediaId == 3 ? 4 : 0 }.map(\.mediaId) }
        XCTAssertEqual(ids(.airing), [2, 1, 3]); XCTAssertEqual(ids(.airing, true), [1, 2, 3])
        XCTAssertEqual(ids(.updated), [2, 1, 3]); XCTAssertEqual(ids(.updated, true), [1, 2, 3])
        XCTAssertEqual(ids(.score), [3, 1, 2]); XCTAssertEqual(ids(.score, true), [1, 3, 2])
        XCTAssertEqual(ids(.progress), [2, 1, 3], "Equal ones by name"); XCTAssertEqual(ids(.behind), [3, 1, 2])
        XCTAssertEqual(ids(.title), [1, 2, 3]); XCTAssertEqual(ids(.title, true), [3, 2, 1])
        XCTAssertEqual(AnimeLibrarySort(rawValue: "Airing schedule"), .airing, "What older versions saved")
        XCTAssertEqual(AnimeLibrarySort.airing.directionLabel(reversed: false), "Soonest first")
    }
    func testSavedOrders() {
        func saved(_ name: String, days: Double, read: Double? = nil, chapters: Int? = nil) -> MangaLibraryEntry {
            let source = MangaSourceReference(extensionID: "example.reader", sourceID: "1", name: "Paper Lantern", language: "en", homeURL: "https://reader.example")
            var record = MangaReadingRecord(title: MangaTitleReference(source: source, manga: SourceManga(url: "/" + name, title: name)), saved: true,
                                            addedAt: now.addingTimeInterval(-days * 86400))
            record.lastReadAt = read.map { now.addingTimeInterval(-$0 * 86400) }
            record.chapterURLs = chapters.map { (0..<$0).map { "/c\($0)" } }
            return MangaLibraryEntry(id: record.id, group: nil, primary: record, sources: [record])
        }
        let values = [saved("Alder", days: 3, read: 1, chapters: 4), saved("Birch", days: 1, chapters: 9), saved("Cedar", days: 2, read: 2)]
        func names(_ order: SavedSeriesOrder, _ reversed: Bool = false) -> [String] { order.sorted(values, reversed: reversed).map(\.primary.title.manga.title) }
        XCTAssertEqual(names(.recent), ["Alder", "Cedar", "Birch"]); XCTAssertEqual(names(.recent, true), ["Cedar", "Alder", "Birch"])
        XCTAssertEqual(names(.added), ["Birch", "Cedar", "Alder"]); XCTAssertEqual(names(.added, true), ["Alder", "Cedar", "Birch"])
        XCTAssertEqual(names(.title, true), ["Cedar", "Birch", "Alder"]); XCTAssertEqual(names(.unread), ["Birch", "Alder", "Cedar"])
        XCTAssertEqual(SavedSeriesFilter(rawValue: "Linked, not in list"), .notInList); XCTAssertEqual(SavedSeriesOrder(rawValue: "Last read"), .recent)
    }
}
