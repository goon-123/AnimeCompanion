import XCTest
@testable import AnimeCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class MangaBakaStacksTests: XCTestCase {
    private let page = #"""
    {"status":200,"pagination":{"count":2,"page":1,"limit":24,"next":"https://api.mangabaka.org/v2/stacks?page=2"},
     "data":[
      {"id":7,"title":"  Quiet Fantasy  ","kind":"community","content_rating":"safe","is_featured":true,"is_spoiler":false,
       "owner":{"username":"owned-curator","name":""},"entry_count":12,"vote_count":"40","save_count":3.0,
       "updated_at":"2026-11-01T00:00:00Z","canonical_url":"https://mangabaka.org/stacks/7",
       "covers":[{"series_id":81,"cover":{"raw":"https://cdn.mangabaka.dev/raw.jpg","x250":"https://cdn.mangabaka.dev/x250.jpg"}},
                 {"series_id":82,"cover":"not an object"},
                 {"series_id":83,"cover":{"x150":"http://insecure.example/x150.jpg"}}]},
      {"id":8,"title":"Mature picks","content_rating":"erotica","entry_count":5},
      {"id":7,"title":"Duplicate","content_rating":"safe"}
     ]}
    """#
    private let detail = #"""
    {"data":{"id":7,"title":"Quiet Fantasy","description":"  Slow, kind stories.  ","content_rating":"safe","entry_count":4,
      "owner":{"username":"owned-curator","name":"Owned Curator"},
      "entries":[
        {"kind":"series","rank":2,"note":"  Start here  ","series":{"id":82,"title":"Second","type":"manga","status":"completed"}},
        {"kind":"merged","rank":3},
        {"kind":"series","rank":1,"note":"","series":{"id":81,"title":"First","type":"manhwa","status":"releasing","cover":{"x350":"https://cdn.mangabaka.dev/first.jpg"}}},
        {"kind":"series","rank":4,"series":{"id":81,"title":"First again"}}
      ]}}
    """#

    func testListDecodesLenientlyAndKeepsOnlySafeCovers() throws {
        let decoded = try JSONDecoder().decode(MangaBakaPage<MangaBakaStack>.self, from: Data(page.utf8))
        XCTAssertTrue(decoded.hasNext)
        let first = try XCTUnwrap(decoded.items.first)
        XCTAssertEqual(first.title, "Quiet Fantasy")
        XCTAssertEqual(first.voteCount, 40); XCTAssertEqual(first.saveCount, 3); XCTAssertEqual(first.entryCount, 12)
        XCTAssertEqual(first.owner?.displayName, "owned-curator")
        XCTAssertEqual(first.kindLabel, "Community")
        XCTAssertTrue(first.isFeatured)
        // The malformed cover is dropped; the insecure one decodes but offers no address.
        XCTAssertEqual(first.covers.map(\.seriesID), [81, 83])
        XCTAssertEqual(first.covers.first?.thumbnailURL?.absoluteString, "https://cdn.mangabaka.dev/x250.jpg")
        XCTAssertNil(first.covers.last?.thumbnailURL)
        XCTAssertEqual(first.webURL.absoluteString, "https://mangabaka.org/stacks/7")
        XCTAssertEqual(decoded.items[1].webURL.absoluteString, "https://mangabaka.org/stacks/8")
        XCTAssertEqual(decoded.items[1].displayTitle, "Mature picks")
    }

    func testStacksFollowContentSettings() throws {
        let decoded = try JSONDecoder().decode(MangaBakaPage<MangaBakaStack>.self, from: Data(page.utf8))
        let standard = MangaBakaContentFilter()
        XCTAssertTrue(decoded.items[0].isVisible(contentFilter: standard))
        XCTAssertFalse(decoded.items[1].isVisible(contentFilter: standard))
        XCTAssertTrue(decoded.items[1].isVisible(contentFilter: MangaBakaContentFilter(ratings: [.safe, .erotica])))
    }

    func testDetailKeepsOrderNotesAndCountsUnavailableSeries() throws {
        let response = try JSONDecoder().decode(MBStackDetailResponse.self, from: Data(detail.utf8)).detail
        XCTAssertEqual(response.stack.description, "Slow, kind stories.")
        XCTAssertEqual(response.stack.owner?.displayName, "Owned Curator")
        XCTAssertEqual(response.entries.map(\.id), [81, 82])
        XCTAssertEqual(response.entries.map(\.rank), [1, 2])
        XCTAssertNil(response.entries[0].note)
        XCTAssertEqual(response.entries[1].note, "Start here")
        XCTAssertEqual(response.unavailable, 1)
    }

    func testStackAddresses() throws {
        let filter = MangaBakaContentFilter()
        let featured = try XCTUnwrap(MangaBakaClient.stacksURL(.featured, page: 2, limit: 200, contentFilter: filter))
        XCTAssertEqual(featured.path, "/v2/stacks")
        let items = URLComponents(url: featured, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(items.contains(.init(name: "featured", value: "true")))
        XCTAssertTrue(items.contains(.init(name: "limit", value: "50")))
        XCTAssertTrue(items.contains(.init(name: "page", value: "2")))
        XCTAssertEqual(items.filter { $0.name == "content_rating" }.compactMap(\.value).sorted(), ["safe", "suggestive"])

        let trending = try XCTUnwrap(MangaBakaClient.stacksURL(.trending, page: 1, limit: 24, contentFilter: filter))
        XCTAssertEqual(trending.path, "/v2/stacks/search")
        XCTAssertTrue(trending.query?.contains("sort_by=trending_7d") == true)
        XCTAssertTrue(MangaBakaClient.stacksURL(.top, page: 1, limit: 24, contentFilter: filter)?.query?.contains("sort_by=vote_count_desc") == true)
        XCTAssertTrue(MangaBakaClient.stacksURL(.new, page: 1, limit: 24, contentFilter: filter)?.query?.contains("sort_by=first_published_at_desc") == true)
        XCTAssertNil(MangaBakaClient.stacksURL(.saved, page: 1, limit: 24, contentFilter: filter))

        let series = try XCTUnwrap(MangaBakaClient.stacksURL(.featured, page: 1, limit: 24, contentFilter: filter, containing: 81))
        XCTAssertEqual(series.path, "/v2/series/81/stacks")
        XCTAssertNil(MangaBakaClient.stacksURL(.featured, page: 1, limit: 24, contentFilter: filter, containing: 0))
    }

    func testClientListsFilteredStacksAndReadsDetail() async throws {
        let transport = StackTransport(responses: ["/v2/stacks": page, "/v2/stacks/7": detail])
        let client = MangaBakaClient(transport: transport, directory: nil, minimumRequestInterval: 0)
        let list = try await client.stacks(.featured, contentFilter: MangaBakaContentFilter())
        XCTAssertEqual(list.items.map(\.id), [7])
        let stack = try await client.stack(id: 7)
        XCTAssertEqual(stack.entries.count, 2)
        do { _ = try await client.stack(id: 9); XCTFail("A missing stack must explain itself") }
        catch MangaBakaError.message(let text) { XCTAssertTrue(text.contains("private")) }
        let none = try await client.stacks(.saved, contentFilter: MangaBakaContentFilter())
        XCTAssertTrue(none.items.isEmpty)
        let paths = await transport.paths
        XCTAssertEqual(paths, ["/v2/stacks", "/v2/stacks/7", "/v2/stacks/9"])
    }

    func testSavedStacksRoundTripAndStayBounded() throws {
        let one = MangaBakaStack(id: 1, title: "One", covers: [MangaBakaStackCover(seriesID: 5, x250: "https://cdn.mangabaka.dev/a.jpg")])
        let two = MangaBakaStack(id: 2, title: "Two")
        var saved = MangaBakaSavedStacks()
        saved.save(one); saved.save(two)
        XCTAssertEqual(saved.stacks.map(\.id), [2, 1])
        saved.save(MangaBakaStack(id: 1, title: "One, renamed"))
        XCTAssertEqual(saved.stacks.map(\.title), ["Two", "One, renamed"])
        saved.toggle(two)
        XCTAssertFalse(saved.contains(2))
        saved.refresh(from: [MangaBakaStack(id: 1, title: "Fresh", entryCount: 9), MangaBakaStack(id: 3, title: "Not saved")])
        XCTAssertEqual(saved.stacks.map(\.title), ["Fresh"])

        var restored = MangaBakaSavedStacks(data: MangaBakaSavedStacks(stacks: [one]).data)
        XCTAssertEqual(restored.stacks, [one])
        XCTAssertEqual(restored.stacks.first?.covers.first?.thumbnailURL?.absoluteString, "https://cdn.mangabaka.dev/a.jpg")
        XCTAssertEqual(MangaBakaSavedStacks(data: Data("not json".utf8)).stacks, [])
        XCTAssertEqual(MangaBakaSavedStacks(data: nil).stacks, [])

        for id in 10..<(10 + MangaBakaSavedStacks.limit + 5) { restored.save(MangaBakaStack(id: id, title: "\(id)")) }
        XCTAssertEqual(restored.stacks.count, MangaBakaSavedStacks.limit)
        XCTAssertEqual(restored.stacks.first?.id, 10 + MangaBakaSavedStacks.limit + 4)
    }

    func testSavedStacksAreSynced() {
        XCTAssertTrue(DeviceSyncPreferences.keys.contains(MangaBakaSavedStacks.storageKey))
    }
}

private actor StackTransport: HTTPTransport {
    let responses: [String: String]
    private(set) var paths: [String] = []
    init(responses: [String: String]) { self.responses = responses }
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        paths.append(url.path)
        guard let body = responses[url.path] else {
            return (Data(#"{"status":404}"#.utf8), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
        }
        return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
