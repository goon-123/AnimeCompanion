import XCTest
@testable import AnimeCore

final class AniyomiSourceSelectionTests: XCTestCase {
    private func source(_ id: String, manager: String = "aniyomi-desktop", kind: String = "anime", adult: Bool = false) throws -> UnifiedExtensionSource {
        try JSONDecoder().decode(UnifiedExtensionSource.self, from: JSONSerialization.data(withJSONObject: ["id": id, "managerId": manager, "kind": kind, "isNsfw": adult, "name": id]))
    }
    func testOnlyInstalledAniyomiAnimeSourcesAreEligible() throws {
        let safe = try source("one"), adult = try source("adult", adult: true)
        let all = [safe, adult, try source("manga", kind: "manga"), try source("cloudstream", manager: "cloudstream-desktop"), safe]
        XCTAssertEqual(AniyomiSourceSelection.sources(in: all, includeAdult: false).map(\.id), [safe.id])
        XCTAssertEqual(Set(AniyomiSourceSelection.sources(in: all, includeAdult: true).map(\.id)), [safe.id, adult.id])
        XCTAssertTrue(AniyomiSourceSelection.sources(in: [], includeAdult: true).isEmpty)
    }
    func testManagerIdentityCannotCollideWithOtherSystems() throws {
        let source = try source("same")
        let other = try self.source("same", manager: "sora")
        XCTAssertNotEqual(source.id, other.id)
        XCTAssertEqual(AniyomiSourceSelection.sources(in: [other, source], includeAdult: true).map(\.id), [source.id])
    }
    func testNumericSeasonPayloadRequiresManualSelectionAndEpisodeLabelIsReadable() {
        let episodes = [1, 2].map { season in
            ExtensionEpisode(payload: .object(["url": .string("s\(season)"), "episodeNumber": .number(7), "sortMap": .object(["season": .number(Double(season))])]))
        }
        XCTAssertNil(ExtensionStreamLookup.matchingEpisode(episodes, number: 7))
        XCTAssertEqual(episodes[0].label, "Episode 7")
    }

}
