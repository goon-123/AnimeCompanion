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
