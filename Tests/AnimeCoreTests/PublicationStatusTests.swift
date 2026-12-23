import XCTest
@testable import AnimeCore

final class PublicationStatusTests: XCTestCase {
    func testExtensionNumbersMapToTheirStatus() {
        let expected: [Int: PublicationStatus] = [0: .unknown, 1: .ongoing, 2: .completed, 3: .licensed, 4: .publishingFinished,
                                                  5: .cancelled, 6: .hiatus, 7: .unknown, -1: .unknown]
        for (code, status) in expected {
            XCTAssertEqual(SourceManga(url: "/a", title: "A", status: code).publicationStatus, status, "code \(code)")
        }
    }
    func testCatalogSpellingsAgree() {
        for name in ["releasing", "ONGOING", "Publishing"] { XCTAssertEqual(PublicationStatus(name: name), .ongoing, name) }
        for name in ["completed", "FINISHED", " Complete "] { XCTAssertEqual(PublicationStatus(name: name), .completed, name) }
        for name in ["hiatus", "on_hiatus", "On Hiatus", "ON-HIATUS"] { XCTAssertEqual(PublicationStatus(name: name), .hiatus, name) }
        for name in ["cancelled", "canceled", "discontinued"] { XCTAssertEqual(PublicationStatus(name: name), .cancelled, name) }
        XCTAssertEqual(PublicationStatus(name: "NOT_YET_RELEASED"), .upcoming)
    }
    func testMissingStatusIsUnknownAndNeverBlank() {
        for name in [nil, "", "  ", "unknown", "n/a", "Weeb Central"] as [String?] {
            XCTAssertEqual(PublicationStatus(name: name), .unknown)
        }
        for status in PublicationStatus.allCases { XCTAssertFalse(status.label.isEmpty) }
        XCTAssertEqual(PublicationStatus.unknown.label, "Unknown")
    }
    func testDetailsWithoutAStatusKeepTheOneTheListGave() {
        let list = SourceManga(url: "/a", title: "A", status: 6), details = SourceManga(url: "/a", title: "A")
        XCTAssertEqual(list.merging(details).publicationStatus, .hiatus)
        XCTAssertEqual(details.merging(list).publicationStatus, .hiatus)
    }
}
