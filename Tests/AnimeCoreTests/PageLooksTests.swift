import XCTest
@testable import AnimeCore

final class PageLooksTests: XCTestCase {
    func testIPhoneStartsWithTheNewPagesAndIPadKeepsItsSourcePage() {
        XCTAssertEqual(SourcePageLook(saved: nil, in: .phone), .header); XCTAssertEqual(SourcePageLook(saved: nil, in: .tablet), .classic)
        XCTAssertEqual(SourcePageLook(saved: "junk", in: .phone), .header)
        for look in SourcePageLook.allCases { for view in DeviceView.allCases { XCTAssertEqual(SourcePageLook(saved: look.rawValue, in: view), look) } }
        XCTAssertEqual(SeasonTilesLook(saved: nil), .colors); XCTAssertEqual(SeasonTilesLook(saved: "hidden"), .hidden)
        XCTAssertEqual(HomePictureLook(saved: nil), .cover); XCTAssertEqual(HomePictureLook(saved: "full"), .full)
        for key in [SourcePageLook.storageKey, SeasonTilesLook.storageKey, SeasonTilesLook.shownKey, HomePictureLook.storageKey] {
            XCTAssertFalse(DeviceSyncPreferences.keys.contains(key), key)
        }
    }

    func testSeasonTilesShowTheSeasonThatIsOnTheNextOneAndTheTwoBefore() {
        let fall = SeasonTile.around(SeasonSelection(season: .fall, year: 2026))
        XCTAssertEqual(fall.map(\.selection.label), ["Winter 2027", "Spring 2026", "Summer 2026", "Fall 2026"])
        XCTAssertEqual(fall.map(\.detail), ["2027 · soon", "2026", "2026", "2026 · on now"])
        let winter = SeasonTile.around(SeasonSelection(season: .winter, year: 2027))
        XCTAssertEqual(winter.map(\.detail), ["2027 · on now", "2027 · soon", "2026", "2026"])
        XCTAssertEqual(winter.map(\.id), ["winter", "spring", "summer", "fall"])
    }
}
