import XCTest
@testable import AnimeCore

final class MangaSourceFilterTests: XCTestCase {
    /// The runtime's description of a real sheet (MangaDex and MangaKatana
    /// shapes), including a sort with no initial choice and an unknown kind.
    private let sheet = Data(#"""
    {"filters":[
      {"type":"header","name":"NOTE: Other filters ignored if using text search!"},
      {"type":"select","name":"Text search by","options":["Title","Author"],"state":0},
      {"type":"separator","name":""},
      {"type":"text","name":"Author","state":""},
      {"type":"checkbox","name":"Has available chapters","state":false},
      {"type":"group","name":"Genres","filters":[
        {"type":"tristate","name":"Action","state":0},
        {"type":"tristate","name":"Comedy","state":0}]},
      {"type":"sort","name":"Sort","options":["Alphabetic","Relevance"],"state":{"index":1,"ascending":false}},
      {"type":"sort","name":"Order","options":["Newest","Oldest"],"state":null},
      {"type":"rangeSlider","name":"Year"}
    ]}
    """#.utf8)

    func testDecodesEveryFilterKindWithItsState() throws {
        let filters = try JSONDecoder().decode(MangaSourceFilterSheet.self, from: sheet).filters
        XCTAssertEqual(filters.map(\.kind), [.header, .select, .separator, .text, .checkbox, .group, .sort, .sort, .unsupported])
        XCTAssertEqual(filters[1].options, ["Title", "Author"])
        XCTAssertEqual(filters[5].filters.map(\.name), ["Action", "Comedy"])
        XCTAssertEqual(filters[6].sort, .init(index: 1, ascending: false))
        XCTAssertNil(filters[7].sort)
        XCTAssertEqual(filters[8].name, "Year")
    }

    func testEncodesChoicesInTheShapeTheRuntimeReads() throws {
        var filters = try JSONDecoder().decode(MangaSourceFilterSheet.self, from: sheet).filters
        filters[1].index = 1
        filters[3].text = "Owned Author"
        filters[4].checked = true
        filters[5].filters[0].index = MangaSourceFilter.excluded
        filters[7].chooseSort(0)
        let wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(filters)) as? [[String: Any]])
        XCTAssertEqual(wire[1]["state"] as? Int, 1)
        XCTAssertEqual(wire[1]["value"] as? String, "Author")
        XCTAssertEqual(wire[3]["state"] as? String, "Owned Author")
        XCTAssertEqual(wire[4]["state"] as? Bool, true)
        let genres = try XCTUnwrap(wire[5]["filters"] as? [[String: Any]])
        XCTAssertEqual(genres[0]["state"] as? Int, 2)
        let order = try XCTUnwrap(wire[7]["state"] as? [String: Any])
        XCTAssertEqual(order["index"] as? Int, 0)
        XCTAssertEqual(order["ascending"] as? Bool, false)
        XCTAssertTrue(wire[6]["state"] is [String: Any])
        // Round trip keeps every choice.
        let again = try JSONDecoder().decode([MangaSourceFilter].self, from: JSONEncoder().encode(filters))
        XCTAssertEqual(again, filters)
    }

    func testSortFlipsOnTheSameOptionAndStartsDescendingOnAnother() {
        var sort = MangaSourceFilter(kind: .sort, name: "Sort", options: ["A", "B"], sort: .init(index: 1, ascending: false))
        sort.chooseSort(1)
        XCTAssertEqual(sort.sort, .init(index: 1, ascending: true))
        sort.chooseSort(0)
        XCTAssertEqual(sort.sort, .init(index: 0, ascending: false))
        sort.chooseSort(7)
        XCTAssertEqual(sort.sort, .init(index: 0, ascending: false))
    }

    func testTriStateCyclesIgnoreIncludeExclude() {
        var genre = MangaSourceFilter(kind: .tristate, name: "Action")
        genre.cycleTriState(); XCTAssertEqual(genre.index, MangaSourceFilter.included)
        genre.cycleTriState(); XCTAssertEqual(genre.index, MangaSourceFilter.excluded)
        genre.cycleTriState(); XCTAssertEqual(genre.index, MangaSourceFilter.ignored)
    }

    func testCountsChangedFiltersIncludingInsideGroups() throws {
        let defaults = try JSONDecoder().decode(MangaSourceFilterSheet.self, from: sheet).filters
        var filters = defaults
        XCTAssertEqual(MangaSourceFilter.changes(filters, from: defaults), 0)
        XCTAssertEqual(MangaSourceFilter.fingerprint(filters), MangaSourceFilter.fingerprint(defaults))
        filters[1].index = 1
        filters[5].filters[0].index = MangaSourceFilter.included
        filters[5].filters[1].index = MangaSourceFilter.excluded
        filters[6].chooseSort(1)
        XCTAssertEqual(MangaSourceFilter.changes(filters, from: defaults), 4)
        XCTAssertNotEqual(MangaSourceFilter.fingerprint(filters), MangaSourceFilter.fingerprint(defaults))
        XCTAssertEqual(MangaSourceFilter.fingerprint([]), "")
    }
}
