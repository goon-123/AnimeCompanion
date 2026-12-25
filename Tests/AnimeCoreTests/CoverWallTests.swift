import XCTest
@testable import AnimeCore

final class CoverWallTests: XCTestCase {
    func testThreePerRowOpensWithALargeCoverAndTwoBesideIt() {
        let wall = CoverWallLayout(width: 430, columns: 3)
        XCTAssertEqual(wall.tileWidth, 142, accuracy: 0.01); XCTAssertEqual(wall.tileHeight, 213)
        XCTAssertEqual(wall.leadWidth, 286, accuracy: 0.01); XCTAssertEqual(wall.leadHeight, 428)
        XCTAssertEqual(wall.leadWidth + CoverWallLayout.gap + wall.tileWidth, 430, accuracy: 0.01, "Edge to edge")
        XCTAssertEqual(wall.beside(count: 9), [1..<2, 2..<3])
        XCTAssertEqual(wall.rows(count: 9), [3..<6, 6..<9])
    }
    func testEveryTitleStandsOnTheWallOnceInOrder() {
        for columns in 1...10 {
            for leads in [true, false] {
                let wall = CoverWallLayout(width: 900, columns: columns, leads: leads)
                for count in 0...45 {
                    let lead = wall.hasLead && count > 0 ? [0..<1] : []
                    let placed = (lead + wall.beside(count: count) + wall.rows(count: count)).flatMap(Array.init)
                    XCTAssertEqual(placed, Array(0..<count), "\(columns) per row, \(count) titles")
                    XCTAssertTrue(wall.rows(count: count).allSatisfy { $0.count <= columns })
                    XCTAssertLessThanOrEqual(wall.beside(count: count).count, 2)
                }
            }
        }
    }
    func testShortWallsAndOneColumn() {
        let wall = CoverWallLayout(width: 430, columns: 3)
        XCTAssertEqual(wall.beside(count: 2), [1..<2]); XCTAssertTrue(wall.rows(count: 3).isEmpty)
        let two = CoverWallLayout(width: 430, columns: 2)
        XCTAssertFalse(two.hasLead, "Two per row are large already"); XCTAssertTrue(two.beside(count: 8).isEmpty)
        XCTAssertEqual(two.leadWidth, 214, accuracy: 0.01); XCTAssertEqual(two.rows(count: 3), [0..<2, 2..<3])
        let one = CoverWallLayout(width: 320, columns: 1)
        XCTAssertFalse(one.hasLead); XCTAssertEqual(one.rows(count: 2), [0..<1, 1..<2])
        XCTAssertEqual(CoverWallLayout(width: .nan, columns: 0).tileWidth, 1)
    }
    func testAutomaticIsThreeOnAPhoneAndAChosenCountWins() {
        for width in [375.0, 390, 402, 430, 440] { XCTAssertEqual(CoverWallLayout.columns(width: width, preferred: 0), width < 384 ? 2 : 3, "\(width)") }
        XCTAssertEqual(CoverWallLayout.columns(width: 834, preferred: 0), 5); XCTAssertEqual(CoverWallLayout.columns(width: 1180, preferred: 0), 7)
        XCTAssertEqual(CoverWallLayout.columns(width: 430, preferred: 5), 5)
        XCTAssertEqual(CoverWallLayout.columns(width: 430, preferred: 9), 5, "As many as fit")
        XCTAssertLessThan(CoverWallLayout.columns(width: 430, preferred: 0, accessible: true), 3)
    }
    func testCoverDetailsRememberEachPartOfTheLibrary() {
        var anime = CoverDetails(.libraryAnime)
        XCTAssertEqual(anime.shown, [.title, .status, .progress, .dub])
        anime.set(.dub, false); anime.set(.genres, true); anime.set(.source, true)
        XCTAssertEqual(CoverDetails(.libraryAnime, saved: anime.saved), anime)
        XCTAssertFalse(anime.shows(.source), "Only what this part offers")
        for detail in CoverDetail.allCases { anime.set(detail, false) }
        XCTAssertTrue(CoverDetails(.libraryAnime, saved: anime.saved).shown.isEmpty, "All off stays off")
        XCTAssertEqual(CoverDetails(.saved, saved: "title,dub,nonsense").shown, [.title])
        XCTAssertEqual(CoverDetails.title(.status, in: .saved), "Unread")
        XCTAssertEqual(Set(CoverDetails.syncedKeys).count, 4)
        for collection in SeriesCollection.allCases where collection.isLibrary {
            XCTAssertTrue(CoverDetails.usual(collection).isSubset(of: CoverDetails.offered(collection)))
        }
    }
    func testPageTintKeepsTheHueAndTextContrastInBothAppearances() {
        for hex in ["8A3FD1", "2E8B57", "F2C14E", "1F6FEB", "FFFFFF", "050505", "C0392B"] {
            let color = PosterAccent(hex: hex)!
            let dark = color.pageTint(dark: true), light = color.pageTint(dark: false)
            XCTAssertLessThanOrEqual(dark.luminance, 0.0111); XCTAssertGreaterThanOrEqual(light.luminance, 0.7999)
            XCTAssertGreaterThan(1.05 / (dark.luminance + 0.05), 15); XCTAssertGreaterThan((light.luminance + 0.05) / 0.05, 15)
        }
        let purple = PosterAccent(hex: "8A3FD1")!.pageTint(dark: true)
        XCTAssertTrue(purple.blue > purple.red && purple.red > purple.green)
        XCTAssertEqual(PosterAccent(hex: "8A3FD1")!.pageTint(dark: true), PosterAccent(hex: "8A3FD1")!.pageTint(dark: true))
    }
}
