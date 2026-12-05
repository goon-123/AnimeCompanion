import XCTest
import AnimeCore
@testable import AnimeCompanion

@MainActor
final class MangaSourceCheckTests: XCTestCase {
    private let source = MangaSourceReference(extensionID: "owned", sourceID: "1", name: "Owned", language: "en", homeURL: "https://owned.invalid")

    func testPassesEveryStepReadingTheOldestChapterAndItsFirstPage() async {
        let store = OwnedSource()
        let check = MangaSourceCheck()
        await check.run(source, using: store, imageSize: { _ in CGSize(width: 800, height: 1200) })
        XCTAssertTrue(check.allPassed)
        XCTAssertEqual(check.outcome(.catalog), .passed("2 titles"))
        XCTAssertEqual(check.outcome(.series), .passed("“A”, 2 chapters"))
        XCTAssertEqual(check.outcome(.pages), .passed("“Chapter 1”, 2 pages"))
        XCTAssertEqual(check.outcome(.image), .passed("800 × 1200"))
        XCTAssertEqual(store.pagesRequested, ["/a/1"], "The oldest chapter is read")
        XCTAssertEqual(store.imagesRequested, [0], "The first page by index is downloaded")
        XCTAssertFalse(check.running)
    }

    func testTriesTheNextTitleWhenOneHasNoChapters() async {
        let store = OwnedSource()
        store.chapters["/a"] = []
        let check = MangaSourceCheck()
        await check.run(source, using: store, imageSize: { _ in CGSize(width: 1, height: 1) })
        XCTAssertEqual(store.booksRequested, ["/a", "/b"])
        XCTAssertEqual(check.outcome(.series), .passed("“B”, 2 chapters"))
        XCTAssertTrue(check.allPassed)
    }

    func testVerificationStopsTheCheckAndSkipsLaterSteps() async {
        let store = OwnedSource()
        store.bookError = MangaExtensionError.websiteVerification
        let check = MangaSourceCheck()
        await check.run(source, using: store, imageSize: { _ in nil })
        XCTAssertEqual(check.outcome(.catalog), .passed("2 titles"))
        XCTAssertEqual(check.outcome(.series), .verification)
        XCTAssertEqual(check.outcome(.pages), .skipped)
        XCTAssertEqual(check.outcome(.image), .skipped)
        XCTAssertTrue(check.needsVerification)
        XCTAssertTrue(store.pagesRequested.isEmpty)
    }

    func testReportsAnEmptyCatalogAndAnUnreadableImage() async {
        let empty = OwnedSource(); empty.titles = []
        let check = MangaSourceCheck()
        await check.run(source, using: empty, imageSize: { _ in nil })
        guard case .failed = check.outcome(.catalog) else { return XCTFail("\(check.outcome(.catalog))") }
        XCTAssertEqual(check.outcome(.series), .skipped)
        await check.run(source, using: OwnedSource(), imageSize: { _ in nil })
        guard case .failed = check.outcome(.image) else { return XCTFail("\(check.outcome(.image))") }
        XCTAssertFalse(check.allPassed)
    }
}

@MainActor
private final class OwnedSource: MangaSourceChecking {
    var titles = [SourceManga(url: "/a", title: "A"), SourceManga(url: "/b", title: "B")]
    var chapters: [String: [SourceMangaChapter]] = [:]
    var bookError: Error?
    var booksRequested: [String] = [], pagesRequested: [String] = [], imagesRequested: [Int] = []
    func browse(extensionID: String, sourceID: String, mode: String, query: String, page: Int, filters: [MangaSourceFilter]) async throws -> SourceMangaPage {
        XCTAssertEqual(mode, "popular")
        return SourceMangaPage(mangas: titles, hasNext: false)
    }
    func book(_ title: MangaTitleReference) async throws -> MangaBook {
        booksRequested.append(title.manga.url)
        if let bookError { throw bookError }
        let list = chapters[title.manga.url] ?? [2, 1].map {
            SourceMangaChapter(url: title.manga.url + "/\($0)", name: "Chapter \($0)", uploadedAt: 0, scanlator: "", chapterNumber: Double($0))
        }
        return MangaBook(manga: title.manga, chapters: list)
    }
    func pages(_ source: MangaSourceReference, chapter: SourceMangaChapter) async throws -> [SourceMangaImage] {
        pagesRequested.append(chapter.url)
        return [SourceMangaImage(index: 1, imageURL: "https://owned.invalid/1"), SourceMangaImage(index: 0, imageURL: "https://owned.invalid/0")]
    }
    func imageData(_ source: MangaSourceReference, image: SourceMangaImage) async throws -> Data {
        imagesRequested.append(image.index)
        return Data([1, 2, 3])
    }
}
