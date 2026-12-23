import XCTest
@testable import AnimeCore

final class SeriesReadingActionTests: XCTestCase {
    private let source = MangaSourceReference(extensionID: "test", sourceID: "1", name: "Test", language: "en", homeURL: "https://example.com", adult: false)
    private var title: MangaTitleReference { MangaTitleReference(source: source, manga: SourceManga(url: "/series", title: "Series")) }
    private let chapters = (0...3).map { SourceMangaChapter(url: "/c/\($0)", name: "Chapter \($0)", chapterNumber: Double($0)) }

    private func record(_ change: (inout MangaReadingState) -> Void) -> MangaReadingRecord? {
        var state = MangaReadingState(); change(&state); return state.record(title.id)
    }

    func testUnreadSeriesStartsWithItsFirstChapterIncludingAPrologue() {
        let action = SeriesReadingAction(chapters: chapters, record: nil)
        XCTAssertEqual(action?.title, "Start Reading")
        XCTAssertEqual(action?.chapter.name, "Chapter 0")
        XCTAssertNil(SeriesReadingAction(chapters: [], record: nil))
    }
    func testPartlyReadSeriesContinues() {
        let middle = record { $0.record(title, position: MangaReadingPosition(chapterURL: "/c/1", chapterName: "Chapter 1", pageIndex: 2, pageCount: 9, fraction: 0, completed: false, updatedAt: Date())) }
        XCTAssertEqual(SeriesReadingAction(chapters: chapters, record: middle)?.kind, .resume)
        XCTAssertEqual(SeriesReadingAction(chapters: chapters, record: middle)?.chapter.url, "/c/1")
        let marked = record { $0.mark(title, chapters: Array(chapters.prefix(2)), read: true) }
        XCTAssertEqual(SeriesReadingAction(chapters: chapters, record: marked)?.kind, .resume)
        XCTAssertEqual(SeriesReadingAction(chapters: chapters, record: marked)?.chapter.url, "/c/2")
    }
    func testFinishedSeriesIsReadAgainFromTheStart() {
        let done = record { $0.mark(title, chapters: chapters, read: true) }
        XCTAssertEqual(SeriesReadingAction(chapters: chapters, record: done)?.title, "Re-read")
        XCTAssertEqual(SeriesReadingAction(chapters: chapters, record: done)?.chapter.url, "/c/0")
    }
    func testMarkingUnreadAgainGoesBackToStart() {
        let undone = record { $0.mark(title, chapter: chapters[0], read: true); $0.mark(title, chapter: chapters[0], read: false) }
        XCTAssertEqual(SeriesReadingAction(chapters: chapters, record: undone)?.kind, .start)
    }

    func testChapterListHelpers() {
        XCTAssertEqual(ChapterList.before(chapters[2], in: chapters).map(\.url), ["/c/0", "/c/1"])
        XCTAssertTrue(ChapterList.before(chapters[0], in: chapters).isEmpty)
        let one = [SourceMangaChapter(url: "/a", name: "A", scanlator: "Tide"), SourceMangaChapter(url: "/b", name: "B", scanlator: "Tide")]
        XCTAssertEqual(ChapterList.sharedGroup(ChapterList.groups(one)), "Tide")
        XCTAssertNil(ChapterList.sharedGroup(ChapterList.groups(chapters)))
        let now = Date(timeIntervalSince1970: 1_000_000)
        let recent = SourceMangaChapter(url: "/n", name: "N", uploadedAt: 999_000_000)
        XCTAssertTrue(ChapterList.isNew(recent, read: false, now: now))
        XCTAssertFalse(ChapterList.isNew(recent, read: true, now: now))
        XCTAssertFalse(ChapterList.isNew(chapters[0], read: false, now: now))
        XCTAssertEqual(ChapterList.latestUpload([chapters[0], recent]), Date(timeIntervalSince1970: 999_000))
    }

    func testDominantColourIsTheVividOneAndNotAnAverage() {
        func pixels(_ color: [UInt8], _ count: Int) -> [UInt8] { (0..<count).flatMap { _ in color } }
        let grey: [UInt8] = [120, 120, 120, 255]
        var cover = pixels([200, 30, 20, 255], 30)
        cover += pixels(grey, 60)
        cover += pixels([20, 30, 200, 255], 10)
        let accent = PosterAccent.dominant(rgba: cover)
        XCTAssertGreaterThan(accent?.red ?? 0, 0.7); XCTAssertLessThan(accent?.blue ?? 1, 0.2)
        let plain = PosterAccent.dominant(rgba: pixels(grey, 10))
        XCTAssertEqual(plain?.red ?? 0, 120.0 / 255, accuracy: 0.001)
        XCTAssertNil(PosterAccent.dominant(rgba: [1, 2, 3, 0])); XCTAssertNil(PosterAccent.dominant(rgba: []))
    }
    func testHeaderTintKeepsTextReadable() {
        for accent in [PosterAccent(red: 1, green: 1, blue: 1), .init(red: 0, green: 0, blue: 0), .init(red: 1, green: 0.9, blue: 0), .init(red: 0.8, green: 0.1, blue: 0.1)] {
            XCTAssertGreaterThan(1.05 / (accent.headerTint(dark: true).luminance + 0.05), 7)
            XCTAssertGreaterThan((accent.headerTint(dark: false).luminance + 0.05) / 0.05, 7)
        }
        XCTAssertEqual(PosterAccent(hex: PosterAccent(red: 0.2, green: 0.4, blue: 0.6).hex), PosterAccent(red: 51.0 / 255, green: 102.0 / 255, blue: 153.0 / 255))
    }
    func testTitlePlacementDefaultsToClassicAndSyncs() {
        XCTAssertEqual(SeriesTitlePlacement(saved: nil), .classic)
        XCTAssertEqual(SeriesTitlePlacement(saved: "nonsense"), .classic)
        XCTAssertEqual(SeriesTitlePlacement(saved: "overlay"), .overlay)
        XCTAssertTrue(DeviceSyncPreferences.keys.contains(SeriesTitlePlacement.storageKey))
    }
}
