import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
import AnimeCore
@testable import AnimeCompanion

final class WebtoonImageTests: XCTestCase {
    @MainActor
    func testRepositoryPNGIconDecodesAndReusesThePublicImageCache() async throws {
        let pipeline = MangaReaderPreview.iconPipeline
        let url = try XCTUnwrap(MangaReaderPreview.descriptor.iconURL)
        let first = try await pipeline.image(at: url, pixels: 128)
        let second = try await pipeline.image(at: url, pixels: 128)
        XCTAssertEqual(first.image.width, 96)
        XCTAssertEqual(first.image.height, 96)
        XCTAssertTrue(first.image === second.image)
    }
    @MainActor
    func testCoverCacheSurvivesReaderCacheClearAndReusesDecodedArtwork() async throws {
        let covers = MangaImagePipeline(coverArtwork: true), reader = MangaImagePipeline()
        let page = SourceMangaImage(index: 0, imageURL: "https://example.invalid/art")
        let key = MangaImageKey(source: "owned", version: "one", page: page)
        let data = drawing(width: 100, height: 150)
        let cover = try await covers.image(key: key, width: 300) { data }
        _ = try await reader.image(key: key, width: 300) { data }
        await reader.clearMemory()
        let revisited = try await covers.image(key: key, width: 300) { throw URLError(.notConnectedToInternet) }
        XCTAssertTrue(cover.image === revisited.image)
    }
    @MainActor
    func testPrefetchedPageBytesDecodeAtReaderResolutionAndRemainSharpOnReturn() async throws {
        let pipeline = MangaImagePipeline()
        let key = MangaImageKey(source: "owned", version: "one", page: .init(index: 12, imageURL: "https://example.invalid/12"))
        let data = drawing(width: 500, height: 1000)
        try await pipeline.prefetchBytes(for: key) { data }
        let full = try await pipeline.image(key: key, width: 512) { throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(full.image.width, 500)
        let revisited = try await pipeline.image(key: key, width: 512) { throw URLError(.notConnectedToInternet) }
        XCTAssertTrue(revisited.image === full.image)
        XCTAssertEqual(revisited.image.height, 1000)
    }
    @MainActor
    func testReadAheadKeepsRecentlyDisplayedStripsDecodedWithinBudget() async throws {
        let pipeline = MangaImagePipeline()
        let data = drawing(width: 1000, height: 6000)
        let keys = (0...2).map { index in
            MangaImageKey(source: "owned", version: "one", page: .init(index: index, imageURL: "https://example.invalid/\(index)"))
        }
        let previous = try await pipeline.image(key: keys[0], width: 1200) { data }
        await pipeline.didDisplay(keys[0], width: 1200)
        let current = try await pipeline.image(key: keys[1], width: 1200) { data }
        await pipeline.didDisplay(keys[1], width: 1200)
        let ahead = try await pipeline.image(key: keys[2], width: 1200, prefetch: true) { data }
        XCTAssertGreaterThan(previous.cost + current.cost + ahead.cost, 64_000_000)
        let back = try await pipeline.image(key: keys[0], width: 1200) { throw URLError(.notConnectedToInternet) }
        XCTAssertTrue(back.image === previous.image)
    }
    @MainActor
    func testAppendingNextChapterPlacesItsBreakBetweenImagesWithoutShiftingOffset() throws {
        var strip = WebtoonPageStrip()
        let first = SourceMangaChapter(url: "/first", name: "Chapter 1")
        let next = SourceMangaChapter(url: "/next", name: "Chapter 2")
        let page = SourceMangaImage(index: 0, imageURL: "https://owned.example/page")
        let source = MangaSourceReference(extensionID: "owned", sourceID: "fixture", name: "Fixture", language: "en", homeURL: "https://owned.example")
        let layoutID = UUID()
        func canvas(_ strip: WebtoonPageStrip) -> WebtoonCanvas {
            WebtoonCanvas(source: source, version: "1", layoutID: layoutID, activeChapterURL: first.url,
                strip: strip, initial: nil, jump: nil, preferences: .init(), autoScroll: false,
                scrollingAllowed: true, preloadingAllowed: false,
                hasNext: true, nextLoad: .idle,
                loader: { _ in throw URLError(.notConnectedToInternet) }, onPosition: { _, _, _, _, _, _ in },
                onApproachTail: { _ in }, onTap: {}, onDrag: {}, onHoldChanged: { _ in }, onAutoStop: {}, onRetryNext: {})
        }
        strip.append(first, pages: [page, page])
        let initial = canvas(strip)
        let coordinator = initial.makeCoordinator()
        let scroll = WebtoonScrollView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        scroll.delegate = coordinator
        coordinator.attach(scroll)
        defer { coordinator.stop() }
        coordinator.update(initial)
        coordinator.scrollViewWillBeginDragging(scroll)
        scroll.contentOffset.y = 740
        let before = scroll.contentOffset
        XCTAssertEqual(before.y, 740, accuracy: 0.5)
        let height = scroll.contentSize.height
        strip.append(next, pages: [page, page])
        coordinator.update(canvas(strip))
        XCTAssertGreaterThan(scroll.contentSize.height, height)
        XCTAssertEqual(scroll.contentOffset.y, before.y, accuracy: 0.5)
        let marker = try XCTUnwrap(coordinator.content.subviews.first { $0.accessibilityIdentifier == "webtoon-chapter-break" })
        XCTAssertEqual(marker.accessibilityLabel, "Finished Chapter 1. Current Chapter 2.")
        XCTAssertEqual(marker.frame.minY, 390 * 1.7 * 2, accuracy: 0.5)
        XCTAssertTrue(coordinator.content.subviews.contains { view in
            view !== marker && abs(view.frame.minY - marker.frame.maxY) < 0.5 && view.bounds.height > 0
        }, "The next chapter's opening image should begin just below its break")
    }
    @MainActor
    func testReaderRequestsPageNineWhileStillOnPageOne() async throws {
        var strip = WebtoonPageStrip()
        let chapter = SourceMangaChapter(url: "/prefetch", name: "Chapter 1")
        let images = (0..<32).map { SourceMangaImage(index: $0, imageURL: "https://owned.example/ahead/\($0)") }
        strip.append(chapter, pages: images)
        let requests = PageRequests()
        let data = drawing(width: 100, height: 220)
        let version = UUID().uuidString
        let layout = UUID()
        func makeCanvas(jump: WebtoonJump? = nil) -> WebtoonCanvas {
            WebtoonCanvas(source: readerSource, version: version, layoutID: layout, activeChapterURL: chapter.url,
                strip: strip, initial: nil, jump: jump, preferences: .init(), autoScroll: false, scrollingAllowed: true,
                preloadingAllowed: true, hasNext: false, nextLoad: .idle,
                loader: { image in await requests.add(image.index); return data }, onPosition: { _, _, _, _, _, _ in }, onApproachTail: { _ in },
                onTap: {}, onDrag: {}, onHoldChanged: { _ in }, onAutoStop: {}, onRetryNext: {})
        }
        let canvas = makeCanvas()
        let coordinator = canvas.makeCoordinator()
        let scroll = WebtoonScrollView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        scroll.delegate = coordinator
        coordinator.attach(scroll)
        defer { coordinator.stop() }
        coordinator.update(canvas)
        for _ in 0..<200 {
            if await requests.contains(8) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let requested = await requests.contains(8)
        XCTAssertTrue(requested)
        XCTAssertEqual(scroll.contentOffset.y, 0, accuracy: 0.5)
        coordinator.update(makeCanvas(jump: WebtoonJump(page: 24, fraction: 0)))
        for _ in 0..<200 {
            if await requests.contains(24) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        await MangaImagePipeline.shared.clearMemory()
        await requests.clear()
        coordinator.update(makeCanvas(jump: WebtoonJump(page: 0, fraction: 0)))
        // Returning from later pages initially warms backwards. Move forward
        // one page to make page nine part of the forward window again.
        coordinator.update(makeCanvas(jump: WebtoonJump(page: 1, fraction: 0)))
        for _ in 0..<200 {
            if await requests.contains(8) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let rewarmed = await requests.contains(8)
        XCTAssertTrue(rewarmed, "A previous warm request must not suppress prefetch after eviction")
    }
    @MainActor
    func testRestoredEndWaitsForReadingAndAutoScrollContinuesAfterAppend() async throws {
        let chapter = SourceMangaChapter(url: "/reading", name: "Chapter 1")
        let next = SourceMangaChapter(url: "/upcoming", name: "Chapter 2")
        let opening = SourceMangaImage(index: 0, imageURL: "https://owned.example/opening")
        let images = (0..<12).map { SourceMangaImage(index: $0, imageURL: "https://owned.example/reading/\($0)") }
        let data = drawing(width: 100, height: 220)
        let layoutID = UUID(), version = UUID().uuidString
        var preferences = WebtoonPreferences()
        preferences.autoScrollSpeed = 480
        let restored = MangaReadingPosition(chapterURL: chapter.url, chapterName: chapter.name,
                                            pageIndex: 11, pageCount: 12, fraction: 1)
        var strip = WebtoonPageStrip()
        strip.append(chapter, pages: images)
        var claims = 0, stops = 0, renderedLastPage = false
        func canvas(autoScroll: Bool, appended: Bool = false) -> WebtoonCanvas {
            WebtoonCanvas(source: readerSource, version: version, layoutID: layoutID, activeChapterURL: chapter.url,
                strip: strip, initial: restored, jump: nil, preferences: preferences, autoScroll: autoScroll,
                scrollingAllowed: true, preloadingAllowed: true, hasNext: !appended,
                nextLoad: .idle, nextOpening: appended ? nil : opening,
                loader: { image in
                    if image.index == 0 && image != opening { throw URLError(.notConnectedToInternet) }
                    return data
                },
                onPosition: { segment, _, _, display, _, _ in
                    if segment.chapter == chapter && display == 11 { renderedLastPage = true }
                }, onApproachTail: { _ in }, onAdvance: { _ in claims += 1; return true },
                onTap: {}, onDrag: {}, onHoldChanged: { _ in }, onAutoStop: { stops += 1 }, onRetryNext: {})
        }
        let initial = canvas(autoScroll: false)
        let coordinator = initial.makeCoordinator()
        let scroll = WebtoonScrollView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        scroll.delegate = coordinator
        coordinator.attach(scroll)
        defer { coordinator.stop() }
        coordinator.update(initial)
        for _ in 0..<100 where !renderedLastPage { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(renderedLastPage)
        XCTAssertEqual(claims, 0, "A restored end position must never advance on its own")
        coordinator.update(canvas(autoScroll: true))
        for _ in 0..<100 where claims == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(claims, 1)
        XCTAssertEqual(stops, 0)
        let oldOffset = scroll.contentOffset.y
        strip.append(next, pages: [opening, opening, opening])
        coordinator.update(canvas(autoScroll: true, appended: true))
        for _ in 0..<100 where scroll.contentOffset.y < oldOffset + 30 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThanOrEqual(scroll.contentOffset.y, oldOffset + 30)
        XCTAssertEqual(claims, 1)
        XCTAssertEqual(stops, 0)
    }
    private var readerSource: MangaSourceReference {
        .init(extensionID: "owned", sourceID: "reader-tests", name: "Reader fixture", language: "en", homeURL: "https://owned.example")
    }
    private actor PageRequests {
        var indexes = Set<Int>()
        func add(_ index: Int) { indexes.insert(index) }
        func contains(_ index: Int) -> Bool { indexes.contains(index) }
        func clear() { indexes.removeAll() }
    }
    @MainActor
    func testLongStripKeepsItsAspectRatioWithinDecodedMemoryBudget() async throws {
        let data = drawing(width: 1000, height: 12000)
        let key = MangaImageKey(source: "owned", version: "one", page: SourceMangaImage(index: 0, imageURL: "https://example.invalid/strip"))
        let bitmap = try await MangaImagePipeline().image(key: key, width: 1600) { data }
        XCTAssertEqual(bitmap.ratio, 12, accuracy: 0.03)
        XCTAssertLessThanOrEqual(bitmap.image.width * bitmap.image.height, 8_100_000)
        XCTAssertGreaterThan(bitmap.image.width, 750, "A long strip should not become a cover-sized thumbnail")
    }
    @MainActor
    func testHTMLIsRejectedAndExplicitRetryCanLoadTheCorrectImage() async throws {
        let pipeline = MangaImagePipeline()
        let key = MangaImageKey(source: "owned", version: "one", page: SourceMangaImage(index: 0, imageURL: "https://example.invalid/page"))
        do {
            _ = try await pipeline.image(key: key, width: 400) { Data("<html>not an image</html>".utf8) }
            XCTFail("HTML accepted as a chapter page")
        } catch {}
        let data = drawing(width: 400, height: 800)
        let bitmap = try await pipeline.image(key: key, width: 400, refresh: true) { data }
        XCTAssertEqual(bitmap.ratio, 2, accuracy: 0.01)
    }
    @MainActor
    func testDifferentSourcesDoNotReuseTheSameURLBitmap() async throws {
        let pipeline = MangaImagePipeline(), page = SourceMangaImage(index: 0, imageURL: "https://example.invalid/shared")
        let a = drawing(width: 100, height: 100), b = drawing(width: 100, height: 200)
        let one = try await pipeline.image(key: MangaImageKey(source: "one", version: "one", page: page), width: 400) { a }
        let two = try await pipeline.image(key: MangaImageKey(source: "two", version: "one", page: page), width: 400) { b }
        XCTAssertEqual(one.ratio, 1); XCTAssertEqual(two.ratio, 2)
    }
    @MainActor
    func testAnimatedGIFKeepsEveryFrameAndItsTiming() async throws {
        let data = try animation(type: .gif, frames: 3, delay: 0.2, loops: 2)
        let key = MangaImageKey(source: "owned", version: "one", page: SourceMangaImage(index: 0, imageURL: "https://example.invalid/cover.gif"))
        let bitmap = try await MangaImagePipeline().image(key: key, width: 400) { data }
        let animation = try XCTUnwrap(bitmap.animation, "A GIF cover should play")
        XCTAssertEqual(animation.count, 3)
        XCTAssertEqual(animation.loopCount, 2)
        for delay in animation.delays { XCTAssertEqual(delay, 0.2, accuracy: 0.011) }
        let last = await animation.decoded(2)
        XCTAssertEqual(last?.image.width, bitmap.image.width)
        XCTAssertEqual(last?.image.height, bitmap.image.height)
        XCTAssertGreaterThan(bitmap.cost, bitmap.image.bytesPerRow * bitmap.image.height)
    }
    @MainActor
    func testAnimatedPNGPlaysAndStillImagesDoNot() async throws {
        let apng = try animation(type: .png, frames: 2, delay: 0.05, loops: 0)
        let page = SourceMangaImage(index: 0, imageURL: "https://example.invalid/page.png")
        let pipeline = MangaImagePipeline()
        let moving = try await pipeline.image(key: MangaImageKey(source: "one", version: "one", page: page), width: 400) { apng }
        XCTAssertEqual(moving.animation?.count, 2)
        XCTAssertEqual(moving.animation?.loopCount, 0)
        let still = drawing(width: 100, height: 100)
        let flat = try await pipeline.image(key: MangaImageKey(source: "two", version: "one", page: page), width: 400) { still }
        XCTAssertNil(flat.animation)
        let single = try animation(type: .gif, frames: 1, delay: 0.1, loops: 0)
        let one = try await pipeline.image(key: MangaImageKey(source: "three", version: "one", page: page), width: 400) { single }
        XCTAssertNil(one.animation, "A one-frame GIF is a still image")
    }
    @MainActor
    func testTinyFrameDelaysPlayAtBrowserSpeed() async throws {
        let data = try animation(type: .gif, frames: 2, delay: 0, loops: 0)
        let key = MangaImageKey(source: "owned", version: "one", page: SourceMangaImage(index: 0, imageURL: "https://example.invalid/fast.gif"))
        let bitmap = try await MangaImagePipeline().image(key: key, width: 400) { data }
        XCTAssertEqual(bitmap.animation?.delays, [0.1, 0.1])
    }
    @MainActor private func animation(type: UTType, frames: Int, delay: Double, loops: Int) throws -> Data {
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(output, type.identifier as CFString, frames, nil))
        let container: CFString = type == .gif ? kCGImagePropertyGIFDictionary : kCGImagePropertyPNGDictionary
        let loopKey: CFString = type == .gif ? kCGImagePropertyGIFLoopCount : kCGImagePropertyAPNGLoopCount
        let delayKey: CFString = type == .gif ? kCGImagePropertyGIFDelayTime : kCGImagePropertyAPNGDelayTime
        CGImageDestinationSetProperties(destination, [container: [loopKey: loops]] as CFDictionary)
        let colors: [UIColor] = [.red, .green, .blue, .yellow]
        for index in 0..<frames {
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
            let image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 96), format: format).image { context in
                colors[index % colors.count].setFill(); context.fill(CGRect(x: 0, y: 0, width: 64, height: 96))
            }
            let cgImage = try XCTUnwrap(image.cgImage)
            CGImageDestinationAddImage(destination, cgImage, [container: [delayKey: delay]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }
    @MainActor private func drawing(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: CGFloat(width), height: CGFloat(height)), format: format).pngData { context in
            UIColor.darkGray.setFill(); context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            UIColor.cyan.setFill(); context.fill(CGRect(x: 20, y: 20, width: CGFloat(width - 40), height: 60))
        }
    }
}
