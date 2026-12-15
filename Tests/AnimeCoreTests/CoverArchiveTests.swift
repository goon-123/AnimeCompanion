import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AnimeCore

final class CoverArchiveTests: XCTestCase {
    private var directory: URL!
    private let url = URL(string: "https://covers.example/series/12.jpg")!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("CoverArchiveTests-\(UUID().uuidString)", isDirectory: true)
    }
    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testKeptCoverSurvivesANewArchiveInstance() async throws {
        let first = CoverArchive(directory: directory)
        await first.store(Data([1, 2, 3]), for: "url|a")
        let second = CoverArchive(directory: directory)
        let saved = await second.data(for: "url|a")
        XCTAssertEqual(saved, Data([1, 2, 3]))
        let contains = await second.contains("url|a")
        XCTAssertTrue(contains)
        await second.remove("url|a")
        let removed = await CoverArchive(directory: directory).data(for: "url|a")
        XCTAssertNil(removed)
    }

    func testOldestCoversLeaveFirstPastTheLimit() async throws {
        let archive = CoverArchive(directory: directory, limit: 10)
        await archive.store(Data(repeating: 1, count: 4), for: "old")
        try await Task.sleep(nanoseconds: 20_000_000)
        await archive.store(Data(repeating: 2, count: 4), for: "middle")
        try await Task.sleep(nanoseconds: 20_000_000)
        await archive.store(Data(repeating: 3, count: 4), for: "new")
        let old = await archive.contains("old"), middle = await archive.contains("middle"), new = await archive.contains("new")
        XCTAssertFalse(old)
        XCTAssertTrue(middle)
        XCTAssertTrue(new)
        let total = await archive.byteCount
        XCTAssertEqual(total, 8)
    }

    func testFileNamesAreStableAndDistinct() {
        XCTAssertEqual(CoverArchive.fileName("url|a"), CoverArchive.fileName("url|a"))
        XCTAssertNotEqual(CoverArchive.fileName("url|a"), CoverArchive.fileName("url|b"))
        XCTAssertNotEqual(CoverArchive.key(for: url), CoverArchive.key(source: "src", imageURL: url.absoluteString))
    }

    func testKeptLibraryCoverIsServedWithoutTheNetworkAndOffline() async throws {
        let archive = CoverArchive(directory: directory)
        let online = CoverTransport(failing: false)
        let client = ArtworkDataClient(transport: online, archive: archive)
        await client.keep(url)
        let downloads = await online.count
        XCTAssertEqual(downloads, 1)

        // A new launch with no connection still shows the kept cover.
        let offline = CoverTransport(failing: true)
        let relaunched = ArtworkDataClient(transport: offline, archive: archive)
        let cached = await relaunched.cachedImage(at: url)
        XCTAssertEqual(cached?.data, Data("cover".utf8))
        let image = try await relaunched.image(at: url)
        XCTAssertEqual(image.data, Data("cover".utf8))
        let retried = try await relaunched.image(at: url, refresh: true)
        XCTAssertEqual(retried.data, Data("cover".utf8))
        let requests = await offline.count
        XCTAssertEqual(requests, 1, "only the explicit retry reaches the network")
    }

    func testCoversShownOutsideTheLibraryAreNotKept() async throws {
        let archive = CoverArchive(directory: directory)
        let client = ArtworkDataClient(transport: CoverTransport(failing: false), archive: archive)
        _ = try await client.image(at: url)
        let kept = await archive.contains(CoverArchive.key(for: url))
        XCTAssertFalse(kept)
        _ = try await client.image(at: URL(string: "https://covers.example/other.jpg")!, keep: true)
        let other = await archive.contains(CoverArchive.key(for: URL(string: "https://covers.example/other.jpg")!))
        XCTAssertTrue(other)
        // Keeping a cover later, as the library keeper does, stores it.
        await client.keep(url)
        let now = await archive.contains(CoverArchive.key(for: url))
        XCTAssertTrue(now)
    }

    func testRecordsSurviveANewArchiveInstanceAndLeaveWithTheirCover() async throws {
        let first = CoverArchive(directory: directory)
        let checked = Date(timeIntervalSince1970: 1_800_000_000)
        await first.store(Data([1]), for: "url|a", record: CoverRecord(etag: "\"v1\"", checkedAt: checked))
        await first.store(Data([2]), for: "title|src|/manga/1", record: CoverRecord(origin: "https://src.example/1.jpg"))
        await first.flush()
        let second = CoverArchive(directory: directory)
        let kept = await second.record(for: "url|a")
        XCTAssertEqual(kept, CoverRecord(etag: "\"v1\"", checkedAt: checked))
        let title = await second.record(for: "title|src|/manga/1")
        XCTAssertEqual(title?.origin, "https://src.example/1.jpg")
        // A cover with no record still reads as kept; an unknown one reads as nil.
        await second.store(Data([3]), for: "url|b")
        let plain = await second.record(for: "url|b"), missing = await second.record(for: "url|c")
        XCTAssertEqual(plain, CoverRecord())
        XCTAssertNil(missing)
        await second.remove("url|a")
        await second.flush()
        let removed = await CoverArchive(directory: directory).record(for: "url|a")
        XCTAssertNil(removed)
    }

    func testRefreshAsksWithValidatorsAndKeepsAnUnchangedCover() async throws {
        let archive = CoverArchive(directory: directory)
        let transport = ScriptedCoverTransport([.image("cover-1", etag: "\"v1\"", modified: "Tue, 01 Dec 2026 10:00:00 GMT"), .notModified])
        let client = ArtworkDataClient(transport: transport, archive: archive)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try await client.image(at: url, keep: true)

        // Checked moments ago: no request.
        let recent = await client.revalidate(url, olderThan: 86_400, now: Date())
        XCTAssertEqual(recent, .recent)
        var count = await transport.requests.count
        XCTAssertEqual(count, 1)

        let unchanged = await client.revalidate(url, olderThan: 0, now: start.addingTimeInterval(200_000))
        XCTAssertEqual(unchanged, .unchanged)
        let sent = await transport.requests.last
        XCTAssertEqual(sent?.value(forHTTPHeaderField: "If-None-Match"), "\"v1\"")
        XCTAssertEqual(sent?.value(forHTTPHeaderField: "If-Modified-Since"), "Tue, 01 Dec 2026 10:00:00 GMT")
        XCTAssertEqual(sent?.cachePolicy, .reloadIgnoringLocalCacheData)
        let kept = await archive.data(for: CoverArchive.key(for: url))
        XCTAssertEqual(kept, Data("cover-1".utf8))
        let record = await archive.record(for: CoverArchive.key(for: url))
        XCTAssertEqual(record?.checkedAt, start.addingTimeInterval(200_000))
        XCTAssertEqual(record?.etag, "\"v1\"")
        count = await transport.requests.count
        XCTAssertEqual(count, 2)
    }

    func testRefreshReplacesAChangedCover() async throws {
        let archive = CoverArchive(directory: directory)
        let transport = ScriptedCoverTransport([.image("cover-1", etag: "\"v1\""), .image("cover-2", etag: "\"v2\"")])
        let client = ArtworkDataClient(transport: transport, archive: archive)
        _ = try await client.image(at: url, keep: true)
        let later = Date().addingTimeInterval(100_000)
        let result = await client.revalidate(url, now: later)
        XCTAssertEqual(result, .updated)
        let kept = await archive.data(for: CoverArchive.key(for: url))
        XCTAssertEqual(kept, Data("cover-2".utf8))
        let record = await archive.record(for: CoverArchive.key(for: url))
        XCTAssertEqual(record?.etag, "\"v2\"")
        // The new picture is what the app now shows, without another request.
        let shown = try await client.image(at: url)
        XCTAssertEqual(shown.data, Data("cover-2".utf8))
        let count = await transport.requests.count
        XCTAssertEqual(count, 2)
    }

    func testFailedRefreshKeepsTheKeptCover() async throws {
        let archive = CoverArchive(directory: directory)
        let transport = ScriptedCoverTransport([.image("cover-1"), .offline, .status(503), .image("<html>"), .status(404)])
        let client = ArtworkDataClient(transport: transport, archive: archive)
        _ = try await client.image(at: url, keep: true)
        let later = Date().addingTimeInterval(100_000)
        let offline = await client.revalidate(url, now: later)
        XCTAssertEqual(offline, .unavailable)
        let busy = await client.revalidate(url, now: later)
        XCTAssertEqual(busy, .unavailable)
        // A reply that does not open as a picture is refused.
        let broken = await client.revalidate(url, now: later, accept: { _ in false })
        XCTAssertEqual(broken, .unavailable)
        var record = await archive.record(for: CoverArchive.key(for: url))
        XCTAssertLessThan(record?.checkedAt ?? .distantFuture, later, "failures are asked again next time")
        let gone = await client.revalidate(url, now: later)
        XCTAssertEqual(gone, .unavailable)
        record = await archive.record(for: CoverArchive.key(for: url))
        XCTAssertEqual(record?.checkedAt, later, "a cover removed from the server is not asked for on every refresh")
        let kept = await archive.data(for: CoverArchive.key(for: url))
        XCTAssertEqual(kept, Data("cover-1".utf8))
    }

    func testOnlyKeptCoversAreChecked() async throws {
        let archive = CoverArchive(directory: directory)
        let transport = ScriptedCoverTransport([])
        let client = ArtworkDataClient(transport: transport, archive: archive)
        let result = await client.revalidate(url, olderThan: 0)
        XCTAssertEqual(result, .notKept)
        let count = await transport.requests.count
        XCTAssertEqual(count, 0)
    }
}

private actor CoverTransport: HTTPTransport {
    private(set) var count = 0
    let failing: Bool
    init(failing: Bool) { self.failing = failing }
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        count += 1
        if failing { throw URLError(.notConnectedToInternet) }
        return (Data("cover".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "image/jpeg", "Cache-Control": "no-store"])!)
    }
}

private actor ScriptedCoverTransport: HTTPTransport {
    enum Reply { case image(String, etag: String? = nil, modified: String? = nil), notModified, status(Int), offline }
    private var replies: [Reply]
    private(set) var requests: [URLRequest] = []
    init(_ replies: [Reply]) { self.replies = replies }
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !replies.isEmpty else { throw URLError(.badServerResponse) }
        switch replies.removeFirst() {
        case .offline: throw URLError(.notConnectedToInternet)
        case .notModified: return (Data(), response(request, 304, [:]))
        case .status(let code): return (Data("error".utf8), response(request, code, ["Content-Type": "text/html"]))
        case .image(let body, let etag, let modified):
            var headers = ["Content-Type": "image/jpeg", "Cache-Control": "max-age=60"]
            if let etag { headers["ETag"] = etag }
            if let modified { headers["Last-Modified"] = modified }
            return (Data(body.utf8), response(request, 200, headers))
        }
    }
    private func response(_ request: URLRequest, _ code: Int, _ headers: [String: String]) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!
    }
}
