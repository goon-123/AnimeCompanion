import XCTest
@testable import AnimeCore

final class LibraryListMergeTests: XCTestCase {
    private struct Item: Identifiable, Equatable { let id: Int; let value: String }

    func testPagesUpdateInPlaceAndTheLastPageDropsEntriesThatLeft() {
        let shown = [Item(id: 1, value: "a"), Item(id: 2, value: "b"), Item(id: 3, value: "c")]
        // Page one of a refresh: entry 2 changed, entry 4 is new. Nothing leaves yet.
        let first = LibraryListMerge.merging([Item(id: 2, value: "B"), Item(id: 4, value: "d")], into: shown, keepingOnly: nil)
        XCTAssertEqual(first, [Item(id: 1, value: "a"), Item(id: 2, value: "B"), Item(id: 3, value: "c"), Item(id: 4, value: "d")])
        // The last page: entry 3 was not in the refreshed list, so it leaves.
        let last = LibraryListMerge.merging([Item(id: 1, value: "a")], into: first, keepingOnly: [1, 2, 4])
        XCTAssertEqual(last.map(\.id), [1, 2, 4])
        XCTAssertEqual(last[1].value, "B")
    }

    func testDuplicateIdsInTheListKeepTheFirst() {
        let shown = [Item(id: 1, value: "a"), Item(id: 1, value: "x")]
        let merged = LibraryListMerge.merging([Item(id: 1, value: "A")], into: shown, keepingOnly: nil)
        XCTAssertEqual(merged.first, Item(id: 1, value: "A"))
    }
}
