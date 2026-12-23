import XCTest
@testable import AnimeCore

final class MangaLinkedSourcesTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_780_000_000)
    private let alpha = MangaSourceReference(extensionID: "ext.alpha", sourceID: "1", name: "Alpha", language: "en", homeURL: "https://alpha.example")
    private let beta = MangaSourceReference(extensionID: "ext.beta", sourceID: "2", name: "Beta", language: "en", homeURL: "https://beta.example")
    private let gamma = MangaSourceReference(extensionID: "ext.gamma", sourceID: "3", name: "Gamma", language: "es", homeURL: "https://gamma.example")

    private func title(_ source: MangaSourceReference, _ name: String = "Blue Lantern") -> MangaTitleReference {
        MangaTitleReference(source: source, manga: SourceManga(url: "/" + source.sourceID + "/" + name, title: name))
    }

    private func chapters(_ source: MangaSourceReference, _ numbers: [Double], uploaded: Int64 = 0) -> [SourceMangaChapter] {
        numbers.map { number in
            SourceMangaChapter(url: "/" + source.sourceID + "/c/" + String(number), name: "Chapter " + String(format: "%g", number),
                               uploadedAt: uploaded > 0 ? uploaded + Int64(number) * 1000 : 0, chapterNumber: number)
        }
    }

    private func volumes(_ count: Int) -> [Double] { (0..<count).flatMap { _ in (1...10).map(Double.init) } }

    /// Three saved sources: Alpha lists 1-40, Beta 1-42, Gamma starts over at 1 every volume.
    private func library() -> MangaReadingState {
        var state = MangaReadingState()
        for source in [alpha, beta, gamma] { state.save(title(source), saved: true) }
        state.setChapters(chapters(alpha, (1...40).map(Double.init)), for: title(alpha).id, now: base)
        state.setChapters(chapters(beta, (1...42).map(Double.init)), for: title(beta).id, now: base)
        state.setChapters(chapters(gamma, volumes(4)), for: title(gamma).id, now: base)
        return state
    }

    func testOlderSavesDecodeWithoutLinks() throws {
        let json = #"{"schemaVersion":1,"revision":3,"records":[],"pinnedSources":[],"recentSources":[],"preferences":{}}"#
        let state = try JSONDecoder().decode(MangaReadingState.self, from: Data(json.utf8))
        XCTAssertNil(state.groups)
        XCTAssertTrue(state.libraryEntries().isEmpty)
        let group = try JSONDecoder().decode(MangaSeriesGroup.self, from: Data(#"{"id":"g","members":["a","b"]}"#.utf8))
        XCTAssertEqual(group.preferred, "a")
        XCTAssertTrue(group.syncsProgress)
    }

    func testLinkingShowsOneEntryAndUnlinkingKeepsEverySource() throws {
        var state = library()
        let a = title(alpha).id, b = title(beta).id, c = title(gamma).id
        XCTAssertEqual(state.libraryEntries().count, 3)
        let group = try XCTUnwrap(state.link([a, b], now: base))
        XCTAssertEqual(group.preferred, a)
        XCTAssertEqual(state.libraryEntries().count, 2)
        // Linking a third source joins the same series instead of making another.
        XCTAssertEqual(state.link([c, b], now: base)?.id, group.id)
        XCTAssertEqual(state.linkedGroups.count, 1)
        XCTAssertEqual(state.group(containing: c)?.members, [a, b, c])
        XCTAssertEqual(state.libraryEntries().count, 1)

        state.setPreferred(b)
        XCTAssertEqual(state.preferredRecord(for: c)?.id, b)
        XCTAssertEqual(state.libraryEntries().first?.primary.id, b)
        XCTAssertEqual(state.libraryEntries().first?.sources.map(\.id), [b, a, c])

        state.unlink(b)
        XCTAssertEqual(state.group(containing: a)?.preferred, a, "The preferred source moves to one still linked")
        XCTAssertEqual(state.records.count, 3, "Unlinking never removes a source")
        XCTAssertTrue(state.record(b)?.saved == true)
        state.unlink(c)
        XCTAssertNil(state.groups, "One source left is no longer a linked series")
        XCTAssertEqual(state.libraryEntries().count, 3)
    }

    func testAnEntryStaysWhileAnySourceIsSaved() throws {
        var state = library()
        let a = title(alpha).id, b = title(beta).id
        state.link([a, b])
        state.save(title(alpha), saved: false)
        let entry = try XCTUnwrap(state.libraryEntries().first { $0.contains(b) })
        XCTAssertEqual(entry.primary.id, a, "The preferred source still opens the series")
        state.save(title(beta), saved: false)
        XCTAssertNil(state.libraryEntries().first { $0.contains(a) })
        XCTAssertNotNil(state.group(containing: a), "The link waits for the series to be saved again")
        XCTAssertTrue(state.libraryEntries(including: { $0.id != a }).allSatisfy { !$0.contains(a) })
    }

    func testReadChaptersAreSharedWhereNumbersLineUp() throws {
        var state = library()
        let a = title(alpha), b = title(beta), c = title(gamma)
        state.link([a.id, b.id, c.id], now: base)

        state.mark(a, chapter: chapters(alpha, [3])[0], read: true, now: base + 10)
        XCTAssertEqual(state.record(b.id)?.position(for: "/2/c/3.0")?.completed, true)
        XCTAssertNil(state.record(c.id)?.position(for: "/3/c/3.0"), "Volume numbering doesn't line up, so Gamma keeps its own progress")

        state.mark(a, chapter: chapters(alpha, [3])[0], read: false, now: base + 20)
        XCTAssertEqual(state.record(b.id)?.position(for: "/2/c/3.0")?.completed, false, "Marking unread is shared too")

        // The reader finishing a chapter shares it; reading part of one does not.
        state.record(b, position: MangaReadingPosition(chapterURL: "/2/c/5.0", chapterName: "Chapter 5", pageIndex: 3, pageCount: 20,
                                                       fraction: 0, updatedAt: base + 30))
        XCTAssertNil(state.record(a.id)?.position(for: "/1/c/5.0"))
        state.record(b, position: MangaReadingPosition(chapterURL: "/2/c/5.0", chapterName: "Chapter 5", pageIndex: 19, pageCount: 20,
                                                       fraction: 1, completed: true, updatedAt: base + 40))
        XCTAssertEqual(state.record(a.id)?.position(for: "/1/c/5.0")?.completed, true)
        XCTAssertNil(state.record(a.id)?.lastChapterURL, "Shared marks don't move another source's history")

        state.mark(b, chapters: chapters(beta, [6, 7]), read: true, now: base + 50)
        XCTAssertEqual(state.record(a.id)?.positions.filter(\.completed).count, 3)

        let group = try XCTUnwrap(state.group(containing: a.id))
        state.setSyncsProgress(false, group: group.id)
        state.mark(a, chapter: chapters(alpha, [9])[0], read: true)
        XCTAssertNil(state.record(b.id)?.position(for: "/2/c/9.0"), "Sharing can be turned off per series")
    }

    func testLinkingAddsReadMarksAndNeverRemovesThem() throws {
        var state = library()
        let a = title(alpha), b = title(beta)
        state.mark(a, chapters: chapters(alpha, [1, 2, 3]), read: true, now: base)
        state.record(b, position: MangaReadingPosition(chapterURL: "/2/c/2.0", chapterName: "Chapter 2", pageIndex: 4, pageCount: 9,
                                                       fraction: 0.4, updatedAt: base + 5))
        state.mark(b, chapter: chapters(beta, [41])[0], read: true, now: base)
        state.link([a.id, b.id], now: base + 100)
        let alphaRead = Set(state.record(a.id)?.positions.filter(\.completed).map(\.chapterURL) ?? [])
        let betaRead = Set(state.record(b.id)?.positions.filter(\.completed).map(\.chapterURL) ?? [])
        XCTAssertEqual(betaRead, ["/2/c/1.0", "/2/c/2.0", "/2/c/3.0", "/2/c/41.0"])
        XCTAssertEqual(alphaRead, ["/1/c/1.0", "/1/c/2.0", "/1/c/3.0"], "Alpha has no chapter 41 to mark")
        XCTAssertEqual(state.record(b.id)?.position(for: "/2/c/2.0")?.pageCount, 9, "The existing position is kept and completed")

        // A source whose list loads later picks up the series' read chapters then.
        var later = MangaReadingState()
        later.save(a, saved: true); later.save(b, saved: true)
        later.mark(a, chapters: chapters(alpha, [1, 2]), read: true)
        later.link([a.id, b.id])
        XCTAssertTrue(later.record(b.id)?.positions.isEmpty == true, "Beta has no chapter list yet")
        later.setChapters(chapters(alpha, (1...10).map(Double.init)), for: a.id)
        later.setChapters(chapters(beta, (1...12).map(Double.init)), for: b.id)
        XCTAssertEqual(later.record(b.id)?.positions.filter(\.completed).count, 2)
    }

    func testNormalizingJoinsOverlappingLinksAndDropsMissingRecords() {
        var state = library()
        let a = title(alpha).id, b = title(beta).id, c = title(gamma).id
        state.groups = [MangaSeriesGroup(id: "1", members: [a, b], createdAt: base),
                        MangaSeriesGroup(id: "2", members: [b, c, "gone"], preferred: c, createdAt: base + 1),
                        MangaSeriesGroup(id: "3", members: ["gone", "also gone"], createdAt: base + 2)]
        state.normalizeGroups()
        XCTAssertEqual(state.linkedGroups.map(\.id), ["1"])
        XCTAssertEqual(state.linkedGroups.first?.members, [a, b, c])
        XCTAssertEqual(state.linkedGroups.first?.preferred, a)
    }

    func testComparisonShowsNewestSourceGapsAndHowFarBehind() throws {
        var state = MangaReadingState()
        let a = title(alpha), b = title(beta), c = title(gamma)
        for value in [a, b, c] { state.save(value, saved: true) }
        state.setChapters(chapters(alpha, (1...20).map(Double.init), uploaded: 1_700_000_000_000), for: a.id, now: base)
        state.setChapters(chapters(beta, [1, 2, 3, 4, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23], uploaded: 1_700_000_000_000),
                          for: b.id, now: base)
        state.setChapters(chapters(gamma, volumes(3)), for: c.id, now: base)
        state.mark(a, chapters: chapters(alpha, [1, 2]), read: true)
        let sources = [a.id, b.id, c.id].compactMap { state.record($0) }
        let comparison = MangaSourceComparison(sources: sources)

        let newest = try XCTUnwrap(comparison.row(b.id))
        XCTAssertTrue(newest.isNewest)
        XCTAssertEqual(newest.latest, 23)
        XCTAssertEqual(newest.missing, [5...7])
        XCTAssertEqual(newest.missingCount, 3)
        XCTAssertEqual(newest.updatedAt, Date(timeIntervalSince1970: 1_700_000_023))

        let alphaRow = try XCTUnwrap(comparison.row(a.id))
        XCTAssertEqual(alphaRow.behind, 3)
        XCTAssertFalse(alphaRow.isNewest)
        XCTAssertEqual(alphaRow.read, 2)
        XCTAssertEqual(alphaRow.count, 20)
        XCTAssertEqual(comparison.newer(than: a.id)?.source.id, b.id)
        XCTAssertEqual(comparison.newer(than: a.id)?.chapters, 3)
        XCTAssertNil(comparison.newer(than: b.id))

        let gammaRow = try XCTUnwrap(comparison.row(c.id))
        XCTAssertNil(gammaRow.behind, "Different numbering can't be compared")
        XCTAssertFalse(gammaRow.comparable)
        XCTAssertTrue(alphaRow.comparable && newest.comparable)
        XCTAssertNil(comparison.newer(than: c.id))

        var level = MangaReadingState()
        level.save(a, saved: true); level.save(b, saved: true)
        level.setChapters(chapters(alpha, (1...20).map(Double.init)), for: a.id)
        level.setChapters(chapters(beta, (1...20).map(Double.init)), for: b.id)
        let even = MangaSourceComparison(sources: [a.id, b.id].compactMap { level.record($0) })
        XCTAssertFalse(even.rows.contains { $0.isNewest }, "Sources at the same chapter are all up to date")
        XCTAssertTrue(even.rows.allSatisfy { $0.behind == nil && $0.comparable }, "Level sources read as up to date")
    }

    func testComparisonTellsHighestFullestMostCompleteAndNewestUploadApart() throws {
        var state = MangaReadingState()
        let a = title(alpha), b = title(beta), c = title(gamma)
        for value in [a, b, c] { state.save(value, saved: true) }
        // Alpha: 1–20 twice over (two groups). Beta: reaches 22 but skips many. Gamma: 1–21, uploaded last.
        state.setChapters(chapters(alpha, (1...20).map(Double.init) + (1...20).map(Double.init), uploaded: 1_700_000_000_000), for: a.id)
        state.setChapters(chapters(beta, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 22], uploaded: 1_600_000_000_000), for: b.id)
        state.setChapters(chapters(gamma, (1...21).map(Double.init), uploaded: 1_800_000_000_000), for: c.id)
        let comparison = MangaSourceComparison(sources: [a.id, b.id, c.id].compactMap { state.record($0) })
        let alphaRow = try XCTUnwrap(comparison.row(a.id)), betaRow = try XCTUnwrap(comparison.row(b.id)), gammaRow = try XCTUnwrap(comparison.row(c.id))
        XCTAssertEqual([alphaRow, betaRow, gammaRow].map(\.hasMostChapters), [true, false, false])
        XCTAssertEqual([alphaRow, betaRow, gammaRow].map(\.hasLatestChapter), [false, true, false])
        XCTAssertEqual([alphaRow, betaRow, gammaRow].map(\.isMostComplete), [false, false, true])
        XCTAssertEqual([alphaRow, betaRow, gammaRow].map(\.isMostRecent), [false, false, true])
        XCTAssertEqual(alphaRow.distinct, 20); XCTAssertEqual(alphaRow.repeated, 20); XCTAssertEqual(alphaRow.unread, 40)
        XCTAssertFalse(comparison.hasDifferentNumbering)
    }

    func testHintOnlySaysWhatTheChapterListsShow() throws {
        let a = title(alpha), b = title(beta)
        func hint(_ x: [Double]?, _ y: [Double]?) -> MangaSourceComparison.Hint? {
            var state = MangaReadingState()
            state.save(a, saved: true); state.save(b, saved: true)
            if let x { state.setChapters(chapters(alpha, x), for: a.id) }
            if let y { state.setChapters(chapters(beta, y), for: b.id) }
            return MangaSourceComparison(sources: [a.id, b.id].compactMap { state.record($0) }).hint(for: a.id)
        }
        let twenty = (1...20).map(Double.init)
        XCTAssertEqual(hint(twenty, twenty + [21, 22]), .newer(source: b.id, chapters: 2))
        XCTAssertEqual(hint(twenty, twenty), .upToDate)
        XCTAssertEqual(hint(twenty + [21], twenty), .upToDate)
        XCTAssertEqual(hint(twenty.filter { $0 != 5 && $0 != 6 }, twenty), .moreChapters(source: b.id, by: 2))
        XCTAssertEqual(hint(twenty, twenty + twenty), .upToDate, "Two versions of each chapter aren't more chapters")
        XCTAssertEqual(hint(twenty, volumes(3)), .differentNumbering)
        XCTAssertNil(hint(twenty, nil), "Nothing is said about a source that was never loaded")
        XCTAssertNil(hint(nil, twenty))
    }

    func testDuplicateFinderMatchesTheSameStoryOnly() throws {
        var state = MangaReadingState()
        let saved = [MangaTitleReference(source: alpha, manga: SourceManga(url: "/x", title: "The Beginning After the End")),
                     MangaTitleReference(source: beta, manga: SourceManga(url: "/y", title: "Solo Leveling")),
                     MangaTitleReference(source: gamma, manga: SourceManga(url: "/z", title: "Sky Garden"))]
        for value in saved { state.save(value, saved: true) }
        let entries = state.libraryEntries()
        let source = gamma
        func matches(_ name: String) -> [String] {
            MangaDuplicateFinder.matches(for: MangaTitleReference(source: source, manga: SourceManga(url: "/new", title: name)), in: entries)
                .map(\.primary.title.manga.title)
        }
        XCTAssertEqual(matches("Beginning After The End"), ["The Beginning After the End"])
        XCTAssertEqual(matches("Solo Leveling (Official)"), ["Solo Leveling"])
        XCTAssertEqual(matches("SOLO LEVELING!"), ["Solo Leveling"])
        XCTAssertEqual(matches("Solo Leveling: Ragnarok"), [], "A sequel is a different story")
        XCTAssertEqual(matches("Sky"), [])
        XCTAssertTrue(MangaDuplicateFinder.matches(for: saved[2], in: entries).isEmpty, "A saved title doesn't duplicate itself")

        // Alternative titles from the catalog match a translated name.
        let identities = [saved[2].id: SavedIdentity(title: "Sky Garden", link: MangaSourceLinkTarget(
            accountID: "me", seriesID: 9, title: "Sky Garden", searchTitles: ["Jardín del cielo"]))]
        let translated = MangaTitleReference(source: alpha, manga: SourceManga(url: "/es", title: "Jardín del Cielo"))
        XCTAssertEqual(MangaDuplicateFinder.matches(for: translated, in: entries, identities: identities).map(\.primary.id), [saved[2].id])
    }

    func testLinksTravelInBackupsAndSync() throws {
        var state = library()
        let a = title(alpha).id, b = title(beta).id
        state.link([a, b], preferred: b, now: base)
        let values = try DeviceSyncPayload.readingValues(state)
        XCTAssertEqual(values.keys.filter { $0.hasPrefix("book.group.") }.count, 1)
        for (key, value) in values { XCTAssertNoThrow(try DeviceSyncPayload.validate(key: key, value: value), key) }
        let restored = try DeviceSyncPayload(values: values).reading
        XCTAssertEqual(restored.group(containing: a)?.members, [a, b])
        XCTAssertEqual(restored.group(containing: a)?.preferred, b)
        XCTAssertEqual(restored.libraryEntries().count, 2)

        let backup = DeviceSyncBackup(values: values)
        let read = try DeviceSyncBackup.read(DeviceSyncCoding.encode(backup))
        XCTAssertEqual(try DeviceSyncPayload(values: read.values).reading.linkedGroups.count, 1)
    }

    func testChapterListsAreKeptInBrief() throws {
        var record = MangaReadingRecord(title: title(alpha))
        record.setChapters([SourceMangaChapter(url: "u1", name: "Prologue", uploadedAt: 1_700_000_000_000),
                            SourceMangaChapter(url: "u2", name: "Ch. 1", uploadedAt: 1_700_000_500_000),
                            SourceMangaChapter(url: "u3", name: "Chapter 2.5: Side story", uploadedAt: 1_700_000_100_000)],
                           checkedAt: base)
        XCTAssertEqual(record.chapterNumbers, [-1, 1, 2.5])
        let digest = try XCTUnwrap(record.chapterDigest)
        XCTAssertEqual(digest.count, 3)
        XCTAssertEqual(digest.latestNumber, 2.5)
        XCTAssertEqual(digest.latestName, "Chapter 2.5: Side story")
        XCTAssertEqual(digest.latestUpload, Date(timeIntervalSince1970: 1_700_000_500))
        XCTAssertNil(record.listedWholeNumbers, "Too few numbered chapters to compare")
        record.setChapters(chapters(alpha, volumes(3)))
        XCTAssertNil(record.listedWholeNumbers, "Numbering that starts over every volume")
        record.setChapters(chapters(alpha, volumes(1) + [10.5, 11, 12, 0]))
        XCTAssertEqual(record.listedWholeNumbers, Set(0...12), "One special at the end is fine")
        XCTAssertEqual(MangaChapterNumbering.missing([1, 2, 5, 6, 9], from: 1), [3...4, 7...8])
        XCTAssertEqual(MangaChapterNumbering.missing([10, 11], from: 1), [1...9])
        XCTAssertTrue(MangaChapterNumbering.compatible(Set(1...10), Set(5...25)))
        XCTAssertFalse(MangaChapterNumbering.compatible(Set(1...10), Set(40...90)))
        XCTAssertFalse(MangaChapterNumbering.compatible(Set(1...12), Set(1...200)), "Volume-style numbering runs on another scale")
    }
}
