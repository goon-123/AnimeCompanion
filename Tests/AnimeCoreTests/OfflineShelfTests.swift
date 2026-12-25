import XCTest
@testable import AnimeCore

final class OfflineShelfTests: XCTestCase {
    private func file(_ title: String, _ episode: Int?, anime: Int?, size: Int64, state: OfflineDownloadState = .ready, name: String = "video.mp4") throws -> OfflineDownload {
        var item = try OfflineDownload(url: XCTUnwrap(URL(string: "https://example.com/\(UUID().uuidString)")), title: title, filename: name, provider: "Fixture", animeID: anime, episode: episode)
        item.state = state; item.received = size
        return item
    }

    func testFilesOfOneShowShareOneCardInEpisodeOrder() throws {
        // Queued in this order, so the later ones are newer.
        let values = [try file("Paper Moon Courier", 11, anime: 2, size: 600), try file("Iron Tide", 1, anime: 3, size: 900),
                      try file("Paper Moon Courier", 10, anime: 2, size: 500), try file("Paper Moon Courier", 12, anime: 2, size: 10, state: .downloading)]
        let shows = values.offlineShows(order: .newest)
        XCTAssertEqual(shows.map(\.title), ["Paper Moon Courier", "Iron Tide"])
        XCTAssertEqual(shows[0].items.map(\.episode), [10, 11], "Only what is ready, by episode")
        XCTAssertEqual(shows[0].bytes, 1100); XCTAssertEqual(shows[0].countText, "2 episodes"); XCTAssertEqual(shows[1].countText, "1 episode")
    }
    func testOrders() throws {
        let values = [try file("Blue Hour Detectives", 1, anime: 1, size: 700), try file("Ashen Crown", 1, anime: 2, size: 200), try file("Copper Wolves", 1, anime: 3, size: 400)]
        XCTAssertEqual(values.offlineShows(order: .newest).map(\.title), ["Copper Wolves", "Ashen Crown", "Blue Hour Detectives"])
        XCTAssertEqual(values.offlineShows(order: .title).map(\.title), ["Ashen Crown", "Blue Hour Detectives", "Copper Wolves"])
        XCTAssertEqual(values.offlineShows(order: .size).map(\.title), ["Blue Hour Detectives", "Copper Wolves", "Ashen Crown"])
    }
    func testFilesWithoutAnEpisodeKeepTheirNames() throws {
        let values = [try file("Season pack", nil, anime: nil, size: 1, name: "b.mkv"), try file("Season pack", nil, anime: nil, size: 1, name: "a.mkv")]
        let show = try XCTUnwrap(values.offlineShows(order: .newest).first)
        XCTAssertEqual(show.items.map(\.filename), ["a.mkv", "b.mkv"]); XCTAssertEqual(show.countText, "2 files"); XCTAssertNil(show.animeID)
        XCTAssertEqual(values[0].name, "Season pack"); XCTAssertEqual(try file("Iron Tide", 4, anime: 3, size: 1).name, "Iron Tide, episode 4")
    }
    func testTwoFilesOfOneEpisodeAreToldApart() throws {
        let values = [try file("Iron Tide", 4, anime: 3, size: 1, name: "720.mp4"), try file("Iron Tide", 4, anime: 3, size: 2, name: "1080.mp4"), try file("Iron Tide", 5, anime: 3, size: 2)]
        let show = try XCTUnwrap(values.offlineShows(order: .newest).first)
        XCTAssertEqual(show.items.map(\.filename), ["1080.mp4", "720.mp4", "video.mp4"], "The newer file of an episode first")
        XCTAssertEqual(show.items.map { show.repeats($0) }, [true, true, false])
    }
    func testALongCardFoldsButNeverHidesOneAlone() throws {
        let three = try (1...3).map { try file("Iron Tide", $0, anime: 3, size: 1) }.offlineShows(order: .newest)[0]
        XCTAssertEqual(three.shown(all: false).count, 3, "\"Show 1 more\" would take the room of the row it hides")
        let five = try (1...5).map { try file("Iron Tide", $0, anime: 3, size: 1) }.offlineShows(order: .newest)[0]
        XCTAssertEqual(five.shown(all: false).map(\.episode), [1, 2]); XCTAssertEqual(five.shown(all: true).count, 5)
    }
}
