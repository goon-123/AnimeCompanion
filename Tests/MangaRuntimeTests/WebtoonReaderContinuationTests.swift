import XCTest
import AnimeCore
@testable import AnimeCompanion

final class WebtoonReaderContinuationTests: XCTestCase {
    private let first = SourceMangaChapter(url: "/chapter/20", name: "Chapter 20")
    private let next = SourceMangaChapter(url: "/chapter/21", name: "Chapter 21")
    private var route: MangaReaderRoute {
        let source = MangaSourceReference(extensionID: "owned", sourceID: "continuation-fixture", name: "Fixture", language: "en", homeURL: "https://owned.example")
        return MangaReaderRoute(title: .init(source: source, manga: .init(url: "/book", title: "Book")),
                                chapters: [first, next], chapter: first)
    }

    @MainActor
    func testFirstDisplayedPageStartsPrefetchAndAChangedSessionRetriesWithoutScrollInput() async throws {
        let store = MangaExtensionStore()
        let upcoming = next
        var nextRequests = 0
        let model = WebtoonReaderModel(route) { extensions, source, chapter in
            if chapter == upcoming {
                XCTAssertTrue(MangaRuntime.quietSourceLoad)
                XCTAssertTrue(MangaRuntime.readerContinuation)
                nextRequests += 1
                if nextRequests == 1 { extensions.sourceSessionChanged(source) }
            }
            return [.init(index: 0, imageURL: "https://owned.example\(chapter.url)/1")]
        }
        defer { model.leave() }
        await model.load(extensions: store, reading: MangaReadingStore())
        XCTAssertEqual(nextRequests, 0, "Reading ahead should not block the first image")
        let visible = try XCTUnwrap(model.strip.chapter(url: first.url))
        model.position(in: visible, page: 0, fraction: 0, displayPage: 0, complete: false, finished: nil, preloadWith: store)
        try await waitUntil { model.preparedChapter(in: store)?.chapter == upcoming }
        XCTAssertNil(model.strip.chapter(url: upcoming.url))
        XCTAssertTrue(model.appendPrepared(after: first.url, extensions: store))
        XCTAssertFalse(model.appendPrepared(after: first.url, extensions: store))
        XCTAssertEqual(nextRequests, 2)
        XCTAssertEqual(model.currentPage, 0)
        XCTAssertEqual(model.chapter, first)
        XCTAssertEqual(model.nextLoad, .idle)
        XCTAssertEqual(model.strip.chapter(url: upcoming.url)?.range, 1..<2)
    }

    @MainActor
    func testStalledSourceLeavesRetryStateAndCanAppendOnRetry() async throws {
        let store = MangaExtensionStore()
        let upcoming = next
        var attempts = 0
        let model = WebtoonReaderModel(route, nextChapterLimit: .milliseconds(200)) { _, _, chapter in
            if chapter == upcoming {
                attempts += 1
                if attempts == 1 { try await Task.sleep(for: .seconds(60)) }
            }
            return [.init(index: 0, imageURL: "https://owned.example\(chapter.url)/1")]
        }
        defer { model.leave() }
        await model.load(extensions: store, reading: MangaReadingStore())
        model.prepareNext(extensions: store, approaching: first.url)
        try await waitUntil { model.nextLoad.failed }
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(model.strip.chapters.count, 1)
        model.prepareNext(extensions: store)
        XCTAssertTrue(model.nextLoad.failed)
        model.prepareNext(extensions: store, retry: true)
        try await waitUntil { model.preparedChapter(in: store)?.chapter == upcoming }
        XCTAssertNil(model.strip.chapter(url: upcoming.url))
        XCTAssertTrue(model.appendPrepared(after: first.url, extensions: store))
        XCTAssertFalse(model.appendPrepared(after: first.url, extensions: store))
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(model.nextLoad, .idle)
    }

    @MainActor
    private func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<100 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(predicate())
    }
}
