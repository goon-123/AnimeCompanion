import XCTest
@testable import AnimeCore

final class MangaMigrationTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_780_000_000)
    private let alpha = MangaSourceReference(extensionID: "ext.alpha", sourceID: "1", name: "Alpha", language: "en", homeURL: "https://alpha.example")
    private let beta = MangaSourceReference(extensionID: "ext.beta", sourceID: "2", name: "Beta", language: "en", homeURL: "https://beta.example")
    private let gamma = MangaSourceReference(extensionID: "ext.gamma", sourceID: "3", name: "Gamma", language: "en", homeURL: "https://gamma.example")

    private func title(_ source: MangaSourceReference, _ name: String = "Blue Lantern", author: String = "") -> MangaTitleReference {
        MangaTitleReference(source: source, manga: SourceManga(url: "/" + source.sourceID + "/" + name, title: name, author: author))
    }

    private func chapters(_ source: MangaSourceReference, _ numbers: [Double]) -> [SourceMangaChapter] {
        numbers.map { number in
            SourceMangaChapter(url: "/" + source.sourceID + "/c/" + String(number), name: "Chapter " + String(format: "%g", number), chapterNumber: number)
        }
    }

    private func url(_ source: MangaSourceReference, _ number: Double) -> String { "/" + source.sourceID + "/c/" + String(number) }

    /// Alpha, saved, lists 1-40; chapters 1-12 are read, 13 is half read and 5 and 9 are bookmarked.
    private func library() -> MangaReadingState {
        var state = MangaReadingState()
        state.save(title(alpha), saved: true)
        state.setChapters(chapters(alpha, (1...40).map(Double.init)), for: title(alpha).id, now: base)
        state.mark(title(alpha), chapters: chapters(alpha, (1...12).map(Double.init)), read: true, now: base)
        state.record(title(alpha), position: MangaReadingPosition(chapterURL: url(alpha, 13), chapterName: "Chapter 13",
                                                                  pageIndex: 4, pageCount: 20, fraction: 0.2, updatedAt: base.addingTimeInterval(60)))
        let index = state.records.firstIndex { $0.id == title(alpha).id }!
        state.records[index].bookmarks = [url(alpha, 5), url(alpha, 9)]
        return state
    }

    func testReplacingCarriesProgressAndKeepsTheOldRecord() throws {
        var state = library()
        let old = title(alpha).id, new = title(beta)
        let result = try XCTUnwrap(state.migrate(from: old, to: new, chapters: chapters(beta, (1...32).map(Double.init)), mode: .replace, now: base))
        XCTAssertEqual(result.transfer.readBefore, 12)
        XCTAssertEqual(result.transfer.readMatched, 12)
        XCTAssertEqual(result.transfer.bookmarksMatched, 2)
        XCTAssertFalse(result.transfer.needsReview)

        let moved = try XCTUnwrap(state.record(new.id))
        XCTAssertTrue(moved.saved)
        XCTAssertEqual(Set(moved.positions.filter(\.completed).map(\.chapterURL)), Set((1...12).map { url(beta, Double($0)) }))
        XCTAssertEqual(moved.bookmarks, [url(beta, 5), url(beta, 9)])
        // Continues from the chapter that was being read, from its first page.
        XCTAssertEqual(moved.lastChapterURL, url(beta, 13))
        XCTAssertEqual(moved.position(for: url(beta, 13))?.completed, false)
        XCTAssertEqual(moved.lastReadAt, base.addingTimeInterval(60))
        XCTAssertEqual(moved.chapterURLs?.count, 32)
        XCTAssertEqual(MangaChapterSequence.nextToRead(chapters(beta, (1...32).map(Double.init)), record: moved)?.url, url(beta, 13))

        // The old source leaves the library and history, but nothing it held is deleted.
        let left = try XCTUnwrap(state.record(old))
        XCTAssertFalse(left.saved)
        XCTAssertNil(left.lastReadAt)
        XCTAssertEqual(left.positions.filter(\.completed).count, 12)
        XCTAssertEqual(left.bookmarks?.count, 2)
        XCTAssertEqual(state.libraryEntries().map(\.primary.id), [new.id])
    }

    func testReplacingKeepsTheSeriesLinkedSourcesAndPreferredPlace() throws {
        var state = library()
        state.save(title(gamma), saved: true)
        state.setChapters(chapters(gamma, (1...30).map(Double.init)), for: title(gamma).id, now: base)
        let group = try XCTUnwrap(state.link([title(alpha).id, title(gamma).id], preferred: title(alpha).id, now: base))
        _ = try XCTUnwrap(state.migrate(from: title(alpha).id, to: title(beta), chapters: chapters(beta, (1...30).map(Double.init)), mode: .replace, now: base))
        let after = try XCTUnwrap(state.group(containing: title(beta).id))
        XCTAssertEqual(after.id, group.id)
        XCTAssertEqual(after.members, [title(beta).id, title(gamma).id])
        XCTAssertEqual(after.preferred, title(beta).id)
        XCTAssertNil(state.group(containing: title(alpha).id))
        XCTAssertEqual(state.libraryEntries().count, 1)
    }

    func testLinkingKeepsTheOldSourceAsAnotherSource() throws {
        var state = library()
        let result = try XCTUnwrap(state.migrate(from: title(alpha).id, to: title(beta), chapters: chapters(beta, (1...30).map(Double.init)),
                                                 mode: .link, now: base))
        XCTAssertEqual(result.mode, .link)
        let group = try XCTUnwrap(state.group(containing: title(alpha).id))
        XCTAssertEqual(Set(group.members), [title(alpha).id, title(beta).id])
        XCTAssertEqual(group.preferred, title(beta).id)
        XCTAssertTrue(try XCTUnwrap(state.record(title(alpha).id)).saved)
        XCTAssertEqual(state.record(title(beta).id)?.positions.filter(\.completed).count, 12)
        XCTAssertEqual(state.libraryEntries().count, 1)

        var kept = library()
        _ = try XCTUnwrap(kept.migrate(from: title(alpha).id, to: title(beta), chapters: chapters(beta, (1...30).map(Double.init)),
                                   mode: .link, preferNew: false, now: base))
        XCTAssertEqual(kept.group(containing: title(beta).id)?.preferred, title(alpha).id)
    }

    func testChaptersTheNewSourceLacksAreReportedForReview() throws {
        var state = library()
        // Beta is missing chapters 3, 5 and 13.
        let listed = (1...30).map(Double.init).filter { ![3, 5, 13].contains($0) }
        let result = try XCTUnwrap(state.migrate(from: title(alpha).id, to: title(beta), chapters: chapters(beta, listed), mode: .replace, now: base))
        XCTAssertEqual(result.transfer.readMatched, 10)
        XCTAssertEqual(result.transfer.readMissing, 2)
        XCTAssertEqual(result.transfer.bookmarksMissing, 1)
        XCTAssertTrue(result.transfer.resumeMissing)
        XCTAssertTrue(result.transfer.needsReview)
        XCTAssertEqual(state.record(title(beta).id)?.positions.filter(\.completed).count, 10)
    }

    func testNumberingThatDoesNotLineUpCarriesNothing() throws {
        var state = library()
        // Beta starts over at 1 every volume, so its numbers don't match Alpha's 1-40.
        let perVolume = (0..<4).flatMap { _ in (1...10).map(Double.init) }
        let result = try XCTUnwrap(state.migrate(from: title(alpha).id, to: title(beta), chapters: chapters(beta, perVolume).enumerated().map { index, chapter in
            SourceMangaChapter(url: chapter.url + "/" + String(index), name: chapter.name, chapterNumber: chapter.chapterNumber)
        }, mode: .replace, now: base))
        XCTAssertFalse(result.transfer.compatible)
        XCTAssertTrue(result.transfer.needsReview)
        XCTAssertEqual(state.record(title(beta).id)?.positions.count, 0)
        // The old source still holds everything.
        XCTAssertEqual(state.record(title(alpha).id)?.positions.filter(\.completed).count, 12)
    }

    func testReadMarksAreOnlyAdded() throws {
        var state = library()
        state.mark(title(beta), chapters: chapters(beta, [20, 21]), read: true, now: base)
        _ = try XCTUnwrap(state.migrate(from: title(alpha).id, to: title(beta), chapters: chapters(beta, (1...30).map(Double.init)), mode: .replace, now: base))
        let read = Set(try XCTUnwrap(state.record(title(beta).id)).positions.filter(\.completed).map(\.chapterURL))
        XCTAssertTrue(read.isSuperset(of: [url(beta, 20), url(beta, 21), url(beta, 1)]))
        XCTAssertEqual(read.count, 14)
    }

    func testImpossibleMovesChangeNothing() {
        var state = library()
        let before = state.records.count
        XCTAssertNil(state.migrate(from: title(alpha).id, to: title(alpha), chapters: [], mode: .replace))
        XCTAssertNil(state.migrate(from: "missing", to: title(beta), chapters: [], mode: .replace))
        XCTAssertEqual(state.records.count, before)

        // A series with every slot taken can't link another source.
        var full = MangaReadingState()
        let sources = (0..<MangaSeriesGroup.maximumMembers).map {
            MangaSourceReference(extensionID: "ext.\($0)", sourceID: "\($0)", name: "S\($0)", language: "en", homeURL: "https://s\($0).example")
        }
        for source in sources { full.save(title(source), saved: true) }
        full.link(sources.map { title($0).id }, now: base)
        let groups = full.groups
        XCTAssertNil(full.migrate(from: title(sources[0]).id, to: title(beta), chapters: chapters(beta, [1]), mode: .link, now: base))
        XCTAssertNil(full.record(title(beta).id))
        XCTAssertEqual(full.groups, groups)
        // Replacing one of them still works: the series keeps the same number of sources.
        XCTAssertNotNil(full.migrate(from: title(sources[0]).id, to: title(beta), chapters: chapters(beta, [1]), mode: .replace, now: base))
        XCTAssertEqual(full.group(containing: title(beta).id)?.members.count, MangaSeriesGroup.maximumMembers)
    }

    func testImportedProgressWithoutAChapterListStillCarries() throws {
        // A backup gives read chapters by name, without the source's chapter list.
        var state = MangaReadingState()
        state.save(title(alpha), saved: true)
        for number in 1...6 {
            state.record(title(alpha), position: MangaReadingPosition(chapterURL: "/old/\(number)", chapterName: "Ch. \(number)",
                pageIndex: 9, pageCount: 10, fraction: 1, completed: true, updatedAt: base.addingTimeInterval(Double(number))))
        }
        let result = try XCTUnwrap(state.migrate(from: title(alpha).id, to: title(beta), chapters: chapters(beta, (1...40).map(Double.init)), mode: .replace, now: base))
        XCTAssertTrue(result.transfer.compatible)
        XCTAssertEqual(result.transfer.readMatched, 6)
        XCTAssertEqual(state.record(title(beta).id)?.lastChapterURL, url(beta, 6))
        XCTAssertEqual(MangaChapterSequence.nextToRead(chapters(beta, (1...40).map(Double.init)), record: state.record(title(beta).id))?.url, url(beta, 7))
    }

    func testCandidatesAreRankedByHowMuchTheyLookAlike() {
        let original = SeriesFingerprint(title: title(alpha, "Blue Lantern", author: "Mina Sato"))
        let candidates = [
            title(beta, "A Different Story", author: "Someone Else"),
            title(gamma, "Blue Lantern", author: "Mina Sato"),
            title(beta, "The Blue Lantern"),
        ]
        let ranked = MangaMigration.rank(candidates, for: original)
        XCTAssertEqual(ranked.first?.title.source.name, "Gamma")
        XCTAssertEqual(ranked.first?.match.confidence, .veryLikely)
        XCTAssertFalse(ranked.contains { $0.title.manga.title == "A Different Story" })
        XCTAssertTrue(ranked.contains { $0.title.manga.title == "The Blue Lantern" })
    }
}
