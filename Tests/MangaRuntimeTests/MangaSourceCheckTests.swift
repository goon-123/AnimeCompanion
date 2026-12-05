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

    // MARK: Checking many sources

    private func owned(_ id: String, _ name: String) -> MangaSourceReference {
        MangaSourceReference(extensionID: "owned", sourceID: id, name: name, language: "en", homeURL: "https://owned.invalid")
    }
    private func history() -> MangaSourceCheckHistory {
        let suite = "source-check-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return MangaSourceCheckHistory(defaults: defaults)
    }

    func testBatchChecksEachSourceInTurnKeepsTheResultsAndReportsFailuresFirst() async {
        let (one, two, three, four) = (owned("1", "One"), owned("2", "Two"), owned("3", "Three"), owned("4", "Four"))
        let store = OwnedSource()
        store.emptySources = ["2"]; store.verificationSources = ["3"]
        let saved = history()
        let batch = MangaSourceBatchCheck(history: saved)
        await batch.run([one, two, three], using: store, extensionVersion: { _ in "1.4.2" }, pause: .zero,
                        imageSize: { _ in CGSize(width: 800, height: 1200) })
        XCTAssertFalse(batch.running)
        XCTAssertNil(batch.current)
        XCTAssertEqual(batch.checked, 3)
        XCTAssertEqual(batch.records[one.id]?.result, .read)
        XCTAssertEqual(batch.records[one.id]?.detail, "800 × 1200")
        XCTAssertEqual(batch.records[two.id]?.result, .failed)
        XCTAssertEqual(batch.records[two.id]?.stage, "Popular list")
        XCTAssertEqual(batch.records[three.id]?.result, .verification)
        XCTAssertEqual(batch.records[three.id]?.stage, "Series details and chapters")
        XCTAssertEqual(batch.records[three.id]?.extensionVersion, "1.4.2")
        XCTAssertEqual(batch.counts([one, two, three, four]), .init(read: 1, failed: 1, verification: 1, unchecked: 1))
        // Kept on the device for the next visit.
        XCTAssertEqual(MangaSourceBatchCheck(history: saved).records, batch.records)

        let report = MangaSourceBatchCheck.report([one, two, three, four], records: batch.records, app: "AniNext 1.0 (1)")
        let lines = report.components(separatedBy: "\n")
        XCTAssertTrue(lines[0].hasPrefix("AniNext 1.0 (1) · source check · "))
        XCTAssertEqual(lines[1], "1 of 3 checked sources read a chapter end to end.")
        XCTAssertTrue(report.contains("Failed (1)\n• Two (en, v1.4.2) — Popular list: The source listed no titles."), report)
        XCTAssertTrue(report.contains("Needs website verification (1)\n• Three (en, v1.4.2) — Series details and chapters"), report)
        XCTAssertTrue(report.contains("Read (1)\n• One (en, v1.4.2)"), report)
        XCTAssertTrue(report.contains("Not checked (1)\n• Four (en)"), report)
        let order = ["Failed", "Needs website verification", "Read (1)", "Not checked"].map { report.range(of: $0)!.lowerBound }
        XCTAssertEqual(order, order.sorted())

        batch.forget([two])
        XCTAssertNil(batch.records[two.id])
        XCTAssertNil(MangaSourceBatchCheck(history: saved).records[two.id])
    }

    func testStoppingABatchKeepsFinishedSourcesAndChecksNoMore() async {
        let (one, two) = (owned("1", "One"), owned("2", "Two"))
        let store = OwnedSource()
        let batch = MangaSourceBatchCheck(history: history())
        let run = Task {
            await batch.run([one, two], using: store, extensionVersion: { _ in nil }, pause: .seconds(30),
                            imageSize: { _ in CGSize(width: 1, height: 1) })
        }
        for _ in 0..<10_000 where batch.checked < 1 { await Task.yield() }
        XCTAssertEqual(batch.checked, 1)
        run.cancel(); await run.value
        XCTAssertFalse(batch.running)
        XCTAssertEqual(batch.records[one.id]?.result, .read)
        XCTAssertNil(batch.records[two.id])
        XCTAssertEqual(store.booksRequested, ["/a"], "The second source was never asked")
    }

    func testASingleCheckRecordsWhereItStopped() async {
        let store = OwnedSource()
        store.bookError = MangaExtensionError.websiteVerification
        let check = MangaSourceCheck()
        XCTAssertNil(check.record(extensionVersion: nil), "Nothing to record before a run")
        await check.run(source, using: store, imageSize: { _ in nil })
        let record = check.record(extensionVersion: "2.0")
        XCTAssertEqual(record?.result, .verification)
        XCTAssertEqual(record?.stage, MangaSourceCheck.Stage.series.title)
        XCTAssertEqual(record?.extensionVersion, "2.0")
    }
}

@MainActor
private final class OwnedSource: MangaSourceChecking {
    var titles = [SourceManga(url: "/a", title: "A"), SourceManga(url: "/b", title: "B")]
    var chapters: [String: [SourceMangaChapter]] = [:]
    var bookError: Error?
    /// Sources that list nothing, and sources whose website asks for verification.
    var emptySources: Set<String> = [], verificationSources: Set<String> = []
    var booksRequested: [String] = [], pagesRequested: [String] = [], imagesRequested: [Int] = []
    func browse(extensionID: String, sourceID: String, mode: String, query: String, page: Int, filters: [MangaSourceFilter]) async throws -> SourceMangaPage {
        XCTAssertEqual(mode, "popular")
        return SourceMangaPage(mangas: emptySources.contains(sourceID) ? [] : titles, hasNext: false)
    }
    func book(_ title: MangaTitleReference) async throws -> MangaBook {
        booksRequested.append(title.manga.url)
        if let bookError { throw bookError }
        if verificationSources.contains(title.source.sourceID) { throw MangaExtensionError.websiteVerification }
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
