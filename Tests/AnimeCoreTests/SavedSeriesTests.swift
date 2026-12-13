import XCTest
@testable import AnimeCore

final class SavedSeriesTests: XCTestCase {
    private func series(_ json: String) throws -> MangaBakaSeries {
        try JSONDecoder().decode(MangaBakaSeries.self, from: Data(json.utf8))
    }

    func testExactTitlesAndIgnoredPair() throws {
        let left = SavedIdentity(title: "El café — Azul!")
        let right = SavedIdentity(title: "elCAFEazul")
        let entries = ["a": left, "b": right, "c": SavedIdentity(title: "El café azul 2"),
                       "d": SavedIdentity(title: "El café azul Gaiden")]
        let pairs = SavedIdentity.pairs(entries, ignored: [])
        XCTAssertEqual(pairs.count, 1)
        let pair = try XCTUnwrap(pairs.first)
        XCTAssertEqual(pair.match, .possible)
        let restored = try JSONDecoder().decode(Set<String>.self, from: JSONEncoder().encode([pair.id]))
        XCTAssertTrue(SavedIdentity.pairs(entries, ignored: restored).isEmpty)
        XCTAssertEqual(SavedIdentity.normalize("青 い・空"), "青い空")
        XCTAssertFalse(SavedIdentity.normalize("青い空").isEmpty)
        XCTAssertTrue(SavedIdentity.pairs(["a": .init(title: "Naruto"), "b": .init(title: "Boruto")], ignored: []).isEmpty)
    }

    func testIDsAreProviderScopedAndOverrideDifferentNames() throws {
        let a = try series(#"{"id":1,"source":{"anilist":{"id":33},"my_anime_list":{"id":"44"}}}"#)
        for json in [#"{"id":1}"#, #"{"id":2,"source":{"anilist":{"id":"33"}}}"#,
                     #"{"id":3,"source":{"my_anime_list":{"id":44}}}"#] {
            let b = try series(json)
            let pairs = SavedIdentity.pairs(["a": .init(title: "Blue", series: a), "b": .init(title: "Azul", series: b)], ignored: [])
            XCTAssertEqual(pairs.first?.match, .duplicate)
        }
        let unrelated = try series(#"{"id":2,"source":{"my_anime_list":{"id":33}}}"#)
        XCTAssertTrue(SavedIdentity.pairs(["a": .init(title: "Blue", series: a), "b": .init(title: "Azul", series: unrelated)], ignored: []).isEmpty)
    }

    func testOnlyUnambiguousExactAliasFromCompleteSearchIsAccepted() throws {
        let a = try series(#"{"id":7,"title":"Sky","romanized_title":"Sora","native_title":"空","titles":[{"title":"Cielo","language":"es"}]}"#)
        let b = try series(#"{"id":8,"title":"Cielo"}"#)
        for title in ["Sky", "Sora", "空", "Cielo"] {
            XCTAssertEqual(SavedIdentity.uniqueMatch(title, results: .init(selection: [a]))?.id, 7)
        }
        XCTAssertNil(SavedIdentity.uniqueMatch("Cielo", results: .init(selection: [a,b])))
        XCTAssertNil(SavedIdentity.uniqueMatch("Sky sequel", results: .init(selection: [a])))
        let page = try JSONDecoder().decode(MangaBakaPage<MangaBakaSeries>.self,
            from: Data(#"{"data":[{"id":7,"title":"Sky"}],"pagination":{"count":120,"next":"page2"}}"#.utf8))
        XCTAssertNil(SavedIdentity.uniqueMatch("Sky", results: page))
    }
}
