import XCTest
@testable import AnimeCore

final class MangaCompatibilityTests: XCTestCase {
    private let json = #"""
    {"schemaVersion":1,"catalogRef":"f8311c3","generated":"2026-12-04","packages":{
      "eu.kanade.tachiyomi.extension.all.mangafire":{"version":"1.6.41","sources":{"6084907896154116083":"tested","8098539940032331958":"partial"}},
      "eu.kanade.tachiyomi.extension.en.broken":{"version":"1.6.2","sources":{"1":"issue"},"gaps":["java.util.Locale$Builder"]},
      "eu.kanade.tachiyomi.extension.en.older":{"version":"1.6.9","sources":{"2":"earlier"}}
    }}
    """#

    func testExactVersionUsesEachSourceStatus() throws {
        let report = try MangaCompatibilityReport.decode(Data(json.utf8))
        let fire = "eu.kanade.tachiyomi.extension.all.mangafire"
        XCTAssertEqual(report.status(package: fire, version: "1.6.41", sourceID: "6084907896154116083"), .tested)
        XCTAssertEqual(report.status(package: fire, version: "1.6.41", sourceID: "8098539940032331958"), .partial)
        XCTAssertNil(report.status(package: fire, version: "1.6.41", sourceID: "999"))
        XCTAssertEqual(report.status(package: fire, version: "1.6.41"), .tested, "A package shows its best source")
        XCTAssertNil(report.status(package: "eu.kanade.tachiyomi.extension.en.unknown", version: "1"))
    }

    func testOtherVersionsOnlyKeepEarlierTesting() throws {
        let report = try MangaCompatibilityReport.decode(Data(json.utf8))
        XCTAssertEqual(report.status(package: "eu.kanade.tachiyomi.extension.all.mangafire", version: "1.6.42"), .testedEarlier)
        XCTAssertNil(report.status(package: "eu.kanade.tachiyomi.extension.en.broken", version: "1.6.3"),
                     "A known issue may be fixed in another extension version")
        XCTAssertEqual(report.status(package: "eu.kanade.tachiyomi.extension.en.older", version: "1.6.10"), .testedEarlier)
    }

    func testKnownIssuesCarryGapsForTheirVersionOnly() throws {
        let report = try MangaCompatibilityReport.decode(Data(json.utf8))
        let broken = "eu.kanade.tachiyomi.extension.en.broken"
        XCTAssertEqual(report.status(package: broken, version: "1.6.2"), .knownIssue)
        XCTAssertEqual(report.gaps(package: broken, version: "1.6.2"), ["java.util.Locale$Builder"])
        XCTAssertEqual(report.gaps(package: broken, version: "1.6.3"), [])
    }

    func testUnknownSchemaIsRejected() {
        XCTAssertThrowsError(try MangaCompatibilityReport.decode(Data(#"{"schemaVersion":2,"catalogRef":"","generated":"","packages":{}}"#.utf8)))
    }

    func testStatusesOrderFromBestToWorst() {
        XCTAssertEqual([MangaCompatibilityStatus.knownIssue, .testedEarlier, .tested, .partial].sorted(), [.tested, .partial, .testedEarlier, .knownIssue])
    }
}
