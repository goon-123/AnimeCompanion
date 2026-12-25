import XCTest
@testable import AnimeCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class SpotlightPresentationTests: XCTestCase {
    func testArtworkCacheProbeNeverStartsANetworkRequest() async throws {
        let transport = SpotlightImageTransport()
        let client = ArtworkDataClient(transport: transport)
        let url = URL(string: "https://art.example/clearlogo.png")!
        let missing = await client.cachedImage(at: url)
        XCTAssertNil(missing)
        let before = await transport.count
        XCTAssertEqual(before, 0)
        let fetched = try await client.image(at: url)
        let cached = await client.cachedImage(at: url)
        XCTAssertEqual(cached?.data, fetched.data)
        let after = await transport.count
        XCTAssertEqual(after, 1)
    }
}

private actor SpotlightImageTransport: HTTPTransport {
    private(set) var count = 0
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        count += 1
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        return (Data("owned-image-bytes".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "image/png", "Cache-Control": "public, max-age=3600"])!)
    }
}
