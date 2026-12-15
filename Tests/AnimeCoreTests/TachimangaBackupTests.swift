import XCTest
@testable import AnimeCore

/// Fixtures come from scripts/make-tachimanga-fixtures.py: a synthetic library, no one's real data.
final class TachimangaBackupTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_780_000_000)
    private let day: TimeInterval = 86_400

    private func fixture(_ ext: String) throws -> URL {
        try XCTUnwrap(Bundle.module.url(forResource: "tachimanga-sample", withExtension: ext))
    }

    func testReadsPortableTachibkBackup() throws {
        let backup = try TachimangaBackupReader.read(fixture("tachibk"))
        XCTAssertEqual(backup.format, .tachibk)
        XCTAssertEqual(backup.series.count, 5)
        XCTAssertEqual(Set(backup.sources.map(\.id)), ["1001", "2002", "-3003"], "Signed source IDs keep their sign")
        XCTAssertEqual(backup.categories.map(\.name), ["Reading", "Completed", "Late night"])

        let solo = try XCTUnwrap(backup.series.first { $0.title == "Solo Hero" })
        XCTAssertEqual(solo.sourceID, "1001")
        XCTAssertEqual(solo.url, "/series/solo-hero")
        XCTAssertEqual(solo.categories, ["Reading"])
        XCTAssertEqual(solo.genres, ["Action", "Drama"])
        XCTAssertEqual(solo.addedAt, base - day)
        XCTAssertTrue(solo.inLibrary)
        XCTAssertNil(solo.chapterURLs, "A .tachibk only lists chapters with progress, so it can't give unread counts")
        XCTAssertEqual(solo.chapters.map(\.url), ["/series/solo-hero/1", "/series/solo-hero/2", "/series/solo-hero/3"])
        XCTAssertEqual(solo.chapters[0].read, true)
        XCTAssertEqual(solo.chapters[1].lastPageRead, 4)
        XCTAssertEqual(solo.chapters[1].number, 2)
        XCTAssertEqual(solo.chapters[1].lastReadAt, base + 2 * day)
        XCTAssertEqual(solo.chapters[2].bookmarked, true)
        XCTAssertEqual(solo.lastChapterURL, "/series/solo-hero/2")
        XCTAssertEqual(solo.lastReadAt, base + 2 * day)
        XCTAssertEqual(solo.trackers.compactMap(\.mangaBakaID), [555])

        let quiet = try XCTUnwrap(backup.series.first { $0.title == "Quiet Garden" })
        XCTAssertEqual(quiet.categories, ["Completed", "Late night"], "Packed repeated category orders are read too")
        XCTAssertEqual(quiet.trackers.first?.mangaBakaID, nil, "AniList entries don't become MangaBaka links")
        XCTAssertFalse(try XCTUnwrap(backup.series.first { $0.title == "Old Story" }).inLibrary)
    }

    func testReadsFullTmbBackupAndRemovesItsTemporaryCopy() throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("tmb-test-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let backup = try TachimangaBackupReader.read(fixture("tmb"), temporaryDirectory: scratch)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: scratch.path), [],
                       "The extracted database holds the Tachimanga account and must not be left behind")
        XCTAssertEqual(backup.format, .tmb)
        XCTAssertEqual(backup.createdAt, base + 10 * day)
        XCTAssertEqual(backup.categories.map(\.name), ["Reading", "Completed", "Late night"], "Deleted categories are skipped")
        XCTAssertEqual(backup.sources.first { $0.id == "2002" }?.language, "es")
        XCTAssertEqual(backup.series.map(\.title), ["Solo Hero", "Quiet Garden", "Night Market", "Lost Signal", "Old Story"])

        let solo = try XCTUnwrap(backup.series.first)
        XCTAssertEqual(solo.chapterURLs?.count, 4, "A full backup lists every chapter for unread counts")
        XCTAssertEqual(solo.chapters.map(\.url), ["/series/solo-hero/1", "/series/solo-hero/2", "/series/solo-hero/3"])
        XCTAssertEqual(solo.chapters[1].pageCount, 20)
        XCTAssertEqual(solo.chapters[1].lastPageRead, 4)
        XCTAssertEqual(solo.lastChapterURL, "/series/solo-hero/2")
        XCTAssertEqual(solo.lastReadAt, base + 2 * day)
        XCTAssertEqual(solo.addedAt, base - day)
        XCTAssertEqual(solo.trackers.compactMap(\.mangaBakaID), [555])

        let quiet = try XCTUnwrap(backup.series.first { $0.title == "Quiet Garden" })
        XCTAssertEqual(quiet.categories, ["Completed", "Late night"])
        XCTAssertNil(quiet.lastReadAt, "Deleted history rows are ignored")
        let old = try XCTUnwrap(backup.series.first { $0.title == "Old Story" })
        XCTAssertFalse(old.inLibrary)
        XCTAssertEqual(old.lastChapterURL, "/series/old-story/7")

        let everything = String(describing: backup)
        XCTAssertFalse(everything.contains("FAKE-TACHIMANGA-TOKEN"), "The account tables are never read")
        XCTAssertFalse(everything.contains("nobody@example.invalid"))
    }

    func testOnlyLibraryTablesCanBeQueried() {
        let tables = Set(TachimangaDatabase.Table.allCases.map(\.rawValue))
        XCTAssertFalse(tables.contains("Setting"))
        XCTAssertFalse(tables.contains("SyncState"))
    }

    func testRejectsOtherFilesAndDamagedBackups() throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("tmb-bad-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let text = scratch.appendingPathComponent("notes.txt")
        try Data("just some text".utf8).write(to: text)
        XCTAssertThrowsError(try TachimangaBackupReader.read(text)) { XCTAssertEqual($0 as? LibraryBackupError, .unsupported) }

        let full = try Data(contentsOf: fixture("tmb"))
        let cut = scratch.appendingPathComponent("cut.tmb")
        try full.prefix(full.count / 2).write(to: cut)
        XCTAssertThrowsError(try TachimangaBackupReader.read(cut, temporaryDirectory: scratch)) { XCTAssertNotNil($0 as? LibraryBackupError) }

        var flipped = try Data(contentsOf: fixture("tachibk"))
        flipped[flipped.count / 2] ^= 0xFF
        let bad = scratch.appendingPathComponent("bad.tachibk")
        try flipped.write(to: bad)
        XCTAssertThrowsError(try TachimangaBackupReader.read(bad)) { XCTAssertNotNil($0 as? LibraryBackupError) }
    }

    func testTimestampsInSecondsOrMilliseconds() {
        XCTAssertEqual(TachimangaBackup.date(1_780_000_000), base)
        XCTAssertEqual(TachimangaBackup.date(1_780_000_000_000), base)
        XCTAssertNil(TachimangaBackup.date(0))
        XCTAssertNil(TachimangaBackup.date(nil))
    }
}

final class LibraryImportTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_780_000_000)
    private let day: TimeInterval = 86_400
    private let alpha = MangaSourceReference(extensionID: "ext.alpha", sourceID: "1001", name: "Alpha Scans", language: "en", homeURL: "https://alpha.example")
    private let beta = MangaSourceReference(extensionID: "ext.beta", sourceID: "2002", name: "Beta Comics", language: "es", homeURL: "https://beta.example")
    private let other = MangaSourceReference(extensionID: "ext.other", sourceID: "9", name: "Other", language: "en", homeURL: "https://other.example")

    private func backup() throws -> TachimangaBackup {
        try TachimangaBackupReader.read(XCTUnwrap(Bundle.module.url(forResource: "tachimanga-sample", withExtension: "tmb")))
    }
    private var resolver: LibraryImportSources {
        LibraryImportSources(installed: ["1001": alpha],
                             available: ["2002": .init(reference: beta, extensionName: "Beta", adult: false)])
    }
    private func existing() -> (MangaReadingState, SavedCategories) {
        var state = MangaReadingState()
        var solo = MangaReadingRecord(title: MangaTitleReference(source: alpha, manga: SourceManga(url: "/series/solo-hero", title: "Solo Hero")),
                                      saved: true, addedAt: base - 30 * day)
        solo.positions = [
            MangaReadingPosition(chapterURL: "/series/solo-hero/1", chapterName: "Chapter 1", pageIndex: 3, pageCount: 18, fraction: 0, updatedAt: base),
            MangaReadingPosition(chapterURL: "/series/solo-hero/2", chapterName: "Chapter 2", pageIndex: 10, pageCount: 20, fraction: 0.5,
                                 updatedAt: base + 3 * day),
        ]
        solo.lastReadAt = base + 3 * day
        solo.lastChapterURL = "/series/solo-hero/2"
        let garden = MangaReadingRecord(title: MangaTitleReference(source: other, manga: SourceManga(url: "/qg", title: "Quiet  garden!")),
                                        saved: true, addedAt: base)
        state.records = [solo, garden]
        var categories = SavedCategories()
        _ = categories.create("reading")
        return (state, categories)
    }

    func testPreviewSortsSeriesBySourceAndExistingLibrary() throws {
        let (state, categories) = existing()
        let plan = LibraryImportPlan(backup: try backup(), records: state.records, categories: categories, sources: resolver)
        let actions = Dictionary(uniqueKeysWithValues: plan.items.map { ($0.series.title, $0.action) })
        XCTAssertEqual(actions, ["Solo Hero": .update, "Quiet Garden": .duplicate, "Night Market": .add,
                                 "Lost Signal": .unavailable, "Old Story": .add])
        XCTAssertEqual(plan.items.first { $0.series.title == "Night Market" }?.needsInstall, true)
        XCTAssertEqual(plan.items.first { $0.series.title == "Night Market" }?.title?.source.extensionID, "ext.beta",
                       "A source from the catalog is saved under its extension so it reads once installed")
        XCTAssertEqual(plan.items.first { $0.series.title == "Solo Hero" }?.newProgress, 1, "Only chapter 1's read mark is new")
        XCTAssertEqual(plan.historyOnly.map(\.series.title), ["Old Story"])
        XCTAssertEqual(plan.sources.map(\.state), [.installed, .installable(extensionID: "ext.beta", extensionName: "Beta", adult: false), .unavailable])
        XCTAssertEqual(plan.categories.map(\.name), ["Reading", "Completed", "Late night"])
        XCTAssertEqual(plan.categories.map(\.exists), [true, false, false])
        XCTAssertEqual(plan.links.map(\.seriesID), [555])
    }

    func testImportMergesWithoutOverwriting() throws {
        var (state, categories) = existing()
        let before = state.records.count
        let plan = LibraryImportPlan(backup: try backup(), records: state.records, categories: categories, sources: resolver)
        var options = LibraryImportOptions()
        options.duplicates = .skip
        let result = plan.apply(options, to: &state, now: base + 20 * day)
        let assigned = plan.apply(options, to: &categories)

        XCTAssertEqual(result.added, 2, "Night Market and Old Story")
        XCTAssertEqual(result.updated, 1)
        XCTAssertEqual(state.records.count, before + 2)
        let solo = try XCTUnwrap(state.records.first { $0.title.manga.title == "Solo Hero" })
        XCTAssertTrue(solo.saved)
        XCTAssertEqual(solo.position(for: "/series/solo-hero/1")?.completed, true, "Tachimanga's read mark is added")
        XCTAssertEqual(solo.position(for: "/series/solo-hero/2")?.pageIndex, 10, "AniNext's newer page is kept")
        XCTAssertEqual(solo.lastChapterURL, "/series/solo-hero/2")
        XCTAssertEqual(solo.lastReadAt, base + 3 * day, "A newer AniNext read time stays")
        XCTAssertEqual(solo.bookmarks, ["/series/solo-hero/3"])
        XCTAssertEqual(solo.chapterURLs?.count, 4)
        XCTAssertEqual(solo.unreadCount, 3)
        XCTAssertEqual(solo.title.manga.author, "Author Solo Hero", "Blank details are filled in")

        let market = try XCTUnwrap(state.records.first { $0.title.manga.title == "Night Market" })
        XCTAssertTrue(market.saved)
        XCTAssertEqual(market.savedAt, base - 3 * day)
        XCTAssertEqual(market.positions.first?.completed, true)
        let old = try XCTUnwrap(state.records.first { $0.title.manga.title == "Old Story" })
        XCTAssertFalse(old.saved, "History-only series stay out of Saved")
        XCTAssertEqual(old.lastReadAt, base + 6 * day)
        XCTAssertEqual(old.position(for: "/series/old-story/7")?.pageIndex, 2)
        XCTAssertNil(state.records.first { $0.title.manga.title == "Lost Signal" })
        XCTAssertEqual(state.records.filter { $0.title.manga.title.hasPrefix("Quiet") }.count, 1, "Skipped duplicates are left out")
        XCTAssertNil(state.groups)

        XCTAssertEqual(assigned.created, 0, "“Reading” joins the existing “reading” category")
        XCTAssertEqual(categories.categories.map(\.name), ["reading"])
        XCTAssertEqual(categories.categories(for: solo.id).map(\.name), ["reading"])
        XCTAssertEqual(categories.categories(for: market.id).map(\.name), ["reading"])

        // Importing the same backup again changes nothing.
        let again = LibraryImportPlan(backup: try backup(), records: state.records, categories: categories, sources: resolver)
        let snapshot = state.records.map(\.positions)
        let second = again.apply(options, to: &state, now: base + 21 * day)
        XCTAssertEqual(second.added, 0)
        XCTAssertEqual(second.progress, 0)
        XCTAssertEqual(second.bookmarks, 0)
        XCTAssertEqual(state.records.map(\.positions), snapshot)
    }

    func testOptionsChooseDuplicatesHistoryAndSeries() throws {
        var (state, categories) = existing()
        let plan = LibraryImportPlan(backup: try backup(), records: state.records, categories: categories, sources: resolver)
        var options = LibraryImportOptions()
        options.duplicates = .separate
        options.includeHistory = false
        options.excluded = [try XCTUnwrap(plan.items.first { $0.series.title == "Night Market" }).id]
        options.categories = true
        let result = plan.apply(options, to: &state)
        let assigned = plan.apply(options, to: &categories)
        XCTAssertEqual(result.added, 1, "Only the duplicate Quiet Garden is new")
        XCTAssertEqual(state.records.filter { $0.title.manga.title.hasPrefix("Quiet") }.count, 2)
        XCTAssertNil(state.groups, "Kept separate, the two copies are not linked")
        XCTAssertEqual(result.joined, 0)
        XCTAssertNil(state.records.first { $0.title.manga.title == "Old Story" })
        XCTAssertNil(state.records.first { $0.title.manga.title == "Night Market" })
        XCTAssertEqual(assigned.created, 2)
        XCTAssertEqual(categories.categories.map(\.name), ["reading", "Completed", "Late night"])
    }

    func testDuplicatesLinkByDefaultAndCanBeDecidedOneByOne() throws {
        var (state, categories) = existing()
        let garden = try XCTUnwrap(state.records.first { $0.title.manga.title.hasPrefix("Quiet") })
        let plan = LibraryImportPlan(backup: try backup(), records: state.records, categories: categories, sources: resolver)
        let quiet = try XCTUnwrap(plan.items.first { $0.series.title == "Quiet Garden" })
        XCTAssertEqual(quiet.existingID, garden.id)

        var skipOne = LibraryImportOptions()
        skipOne.duplicateChoices[quiet.id] = .skip
        var skipped = state
        _ = plan.apply(skipOne, to: &skipped)
        XCTAssertEqual(skipped.records.filter { $0.title.manga.title.hasPrefix("Quiet") }.count, 1)

        let result = plan.apply(LibraryImportOptions(), to: &state, now: base + 20 * day)
        _ = plan.apply(LibraryImportOptions(), to: &categories)
        let imported = try XCTUnwrap(quiet.title)
        XCTAssertEqual(result.joined, 1)
        XCTAssertEqual(result.sourceLinks, [[garden.id, imported.id]])
        let group = try XCTUnwrap(state.group(containing: imported.id))
        XCTAssertEqual(group.members, [garden.id, imported.id])
        XCTAssertEqual(group.preferred, garden.id, "The series already in AniNext stays the one it opens with")
        XCTAssertEqual(state.record(garden.id)?.saved, true)
        XCTAssertEqual(state.record(imported.id)?.saved, true)
        let entries = state.libraryEntries()
        XCTAssertEqual(entries.filter { $0.memberIDs.contains(garden.id) }.count, 1, "One entry for both sources")
        XCTAssertEqual(entries.first { $0.contains(garden.id) }?.primary.id, garden.id)
    }

    func testSameSeriesFromTwoSourcesInOneBackup() throws {
        let one = TachimangaBackup.Series(sourceID: "1001", url: "/a", title: "Twin Peaks Academy")
        let two = TachimangaBackup.Series(sourceID: "2002", url: "/b", title: "Twin Peaks Academy (Official)")
        let backup = TachimangaBackup(format: .tachibk, sources: [], categories: [], series: [one, two])
        let plan = LibraryImportPlan(backup: backup, records: [], categories: SavedCategories(), sources: resolver)
        XCTAssertEqual(plan.items.map(\.action), [.add, .duplicate])
        XCTAssertEqual(plan.items[1].twinID, one.id)
        var state = MangaReadingState()
        let result = plan.apply(LibraryImportOptions(), to: &state)
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(state.linkedGroups.count, 1)
        XCTAssertEqual(state.libraryEntries().count, 1)

        var separate = LibraryImportOptions()
        separate.duplicates = .separate
        var apart = MangaReadingState()
        _ = plan.apply(separate, to: &apart)
        XCTAssertEqual(apart.libraryEntries().count, 2)
    }

    func testReadMarksSurviveAndNewerPagesWin() {
        let old = MangaReadingPosition(chapterURL: "c", chapterName: "C", pageIndex: 2, pageCount: 10, fraction: 0, completed: true, updatedAt: base)
        let newer = MangaReadingPosition(chapterURL: "c", chapterName: "C", pageIndex: 7, pageCount: 10, fraction: 0, completed: false,
                                         updatedAt: base + day)
        let merged = LibraryImportPlan.merge(old, newer)
        XCTAssertTrue(merged.completed)
        XCTAssertEqual(merged.pageIndex, 7)
        XCTAssertEqual(merged.updatedAt, base + day)
        XCTAssertEqual(LibraryImportPlan.merge(newer, old).pageIndex, 7)
    }
}
