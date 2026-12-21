import XCTest
@testable import AnimeCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class MangaBakaStackPagingTests: XCTestCase {
    private func stacks(_ ids: ClosedRange<Int>) -> [MangaBakaStack] {
        ids.map { MangaBakaStack(id: $0, title: "Owned stack \($0)") }
    }
    private func page(_ ids: ClosedRange<Int>, _ number: Int = 1, more: Bool = true, received: Int? = nil) -> MangaBakaPage<MangaBakaStack> {
        MangaBakaPage(items: stacks(ids), page: number, hasNext: more, received: received)
    }

    func testPagesAppendInOrderWithEachStackOnce() throws {
        var paging = MangaBakaStackPaging()
        let first = paging.restart()
        XCTAssertEqual(first.page, 1)
        XCTAssertTrue(paging.receive(page(1...20), for: first))
        // Trending moved between requests: page 2 repeats five of page 1.
        let second = try XCTUnwrap(paging.next())
        XCTAssertEqual(second.page, 2)
        XCTAssertTrue(paging.receive(page(16...35), for: second))
        XCTAssertEqual(paging.items.map(\.id), Array(1...35))
        XCTAssertEqual(Set(paging.items.map(\.id)).count, paging.items.count)
        XCTAssertEqual(try XCTUnwrap(paging.next()).page, 3)
    }

    func testOnlyOneRequestAtATimeAndNoPageTwice() throws {
        var paging = MangaBakaStackPaging()
        XCTAssertNil(paging.next(), "Nothing to continue before the first page")
        let first = paging.restart()
        XCTAssertNil(paging.next(), "The first page is still on its way")
        paging.receive(page(1...20), for: first)
        let second = try XCTUnwrap(paging.next())
        XCTAssertNil(paging.next(), "Page 2 is on its way: no second request")
        // The same answer delivered twice is applied once.
        XCTAssertTrue(paging.receive(page(21...40), for: second))
        XCTAssertFalse(paging.receive(page(21...40), for: second))
        XCTAssertEqual(paging.items.count, 40)
        XCTAssertEqual(try XCTUnwrap(paging.next()).page, 3)
    }

    func testARefreshDropsAnswersFromBeforeIt() throws {
        var paging = MangaBakaStackPaging()
        let first = paging.restart()
        paging.receive(page(1...20), for: first)
        let slow = try XCTUnwrap(paging.next())
        // Pull to refresh while page 2 is on its way.
        let fresh = paging.restart(fresh: true)
        XCTAssertTrue(paging.fresh)
        XCTAssertEqual(paging.items.count, 20, "The old list stays until the fresh page arrives")
        XCTAssertTrue(paging.receive(page(101...120), for: fresh))
        XCTAssertFalse(paging.receive(page(21...40), for: slow), "An answer from before the refresh is dropped")
        XCTAssertEqual(paging.items.map(\.id), Array(101...120))
        XCTAssertEqual(paging.loadedPage, 1)
        XCTAssertEqual(try XCTUnwrap(paging.next()).page, 2)
    }

    func testSwitchingListsClearsAndIgnoresTheOldList() throws {
        var paging = MangaBakaStackPaging()
        let trending = paging.restart()
        let top = paging.restart(clear: true)
        XCTAssertTrue(paging.items.isEmpty)
        XCTAssertFalse(paging.loaded)
        XCTAssertFalse(paging.receive(page(1...20), for: trending))
        XCTAssertTrue(paging.receive(page(500...519), for: top))
        XCTAssertEqual(paging.items.first?.id, 500)
    }

    func testTheEndComesFromTheServerNotFromHiddenStacks() throws {
        var paging = MangaBakaStackPaging()
        let first = paging.restart()
        paging.receive(page(1...20), for: first)
        // Every stack on page 2 is hidden by content settings: not the end.
        let second = try XCTUnwrap(paging.next())
        paging.receive(MangaBakaPage(items: [], page: 2, hasNext: true, received: 20), for: second)
        let third = try XCTUnwrap(paging.next())
        XCTAssertEqual(third.page, 3)
        // The server's own end is.
        paging.receive(page(21...30, 3, more: false), for: third)
        XCTAssertFalse(paging.hasMore)
        XCTAssertNil(paging.next())
        XCTAssertEqual(paging.items.count, 30)
    }

    func testAServerThatRepeatsItselfStopsAfterAFewPages() throws {
        var paging = MangaBakaStackPaging()
        let first = paging.restart()
        paging.receive(page(1...20), for: first)
        var requests = 1
        while let ticket = paging.next() {
            requests += 1
            paging.receive(page(1...20, ticket.page), for: ticket)
            XCTAssertLessThan(requests, 10)
        }
        XCTAssertEqual(requests, 1 + MangaBakaStackPaging.fruitlessLimit)
        XCTAssertEqual(paging.items.count, 20)
        // An empty page that claims more is the end too.
        var empty = MangaBakaStackPaging()
        let only = empty.restart()
        empty.receive(MangaBakaPage(items: [], page: 1, hasNext: true, received: 0), for: only)
        XCTAssertNil(empty.next())
    }

    func testAFailedOrCancelledPageCanBeAskedForAgain() throws {
        var paging = MangaBakaStackPaging()
        let first = paging.restart()
        paging.receive(page(1...20), for: first)
        let second = try XCTUnwrap(paging.next())
        paging.fail(second)
        XCTAssertEqual(paging.items.count, 20)
        XCTAssertEqual(try XCTUnwrap(paging.next()).page, 2)
        XCTAssertTrue(CancellationError().isCancellation)
        XCTAssertTrue(URLError(.cancelled).isCancellation)
        XCTAssertFalse(URLError(.notConnectedToInternet).isCancellation)
    }

    func testASavedFirstPageShowsUntilTheRealOneArrives() throws {
        var paging = MangaBakaStackPaging()
        let first = paging.restart()
        paging.showCached(page(1...10), for: first)
        XCTAssertEqual(paging.items.count, 10)
        XCTAssertFalse(paging.loaded, "A saved copy is not a loaded page")
        XCTAssertNil(paging.next())
        paging.receive(page(1...20), for: first)
        XCTAssertEqual(paging.items.count, 20)
        // A saved copy never replaces pages that arrived.
        paging.showCached(page(90...99), for: first)
        XCTAssertEqual(paging.items.first?.id, 1)
    }

    func testDecodedPagesCountWhatTheServerSentBeforeFiltering() throws {
        let json = #"""
        {"pagination":{"page":2,"next":"https://api.mangabaka.org/v2/stacks/search?page=3"},
         "data":[{"id":1,"title":"A","content_rating":"pornographic"},{"id":2,"title":"B","content_rating":"erotica"}]}
        """#
        let decoded = try JSONDecoder().decode(MangaBakaPage<MangaBakaStack>.self, from: Data(json.utf8))
        let kept = decoded.keeping { _ in false }
        XCTAssertEqual(kept.items.count, 0)
        XCTAssertEqual(kept.received, 2)
        XCTAssertTrue(kept.hasNext)
    }
}
