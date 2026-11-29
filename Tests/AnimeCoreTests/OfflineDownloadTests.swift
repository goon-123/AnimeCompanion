import XCTest
@testable import AnimeCore

final class OfflineDownloadTests: XCTestCase {
    func testUpgradeKeepsDownloadsOptionalAndRemembersOptInAndOrder() {
        let legacy = #"{"order":["library","home","explore"],"hidden":["explore"]}"#
        var tabs = AppTabPreferences(saved: legacy)
        XCTAssertEqual(tabs.visible, [.library, .home])
        XCTAssertTrue(tabs.hidden.contains(.downloads))
        tabs.setVisible(.downloads, true)
        tabs.order = [.downloads, .library, .home, .explore]
        let restored = AppTabPreferences(saved: tabs.saved)
        XCTAssertEqual(restored.visible, [.downloads, .library, .home])
        XCTAssertEqual(restored.selection(for: .downloads), .downloads)
        tabs.setVisible(.downloads, false)
        XCTAssertEqual(tabs.selection(for: .downloads), .home)
        XCTAssertFalse(AppTabPreferences().visible.contains(.downloads))
    }
    func testRejectsTorrentWebAndPlaylistInputs() throws {
        for address in ["magnet:?xt=urn:btih:abc", "file:///tmp/video.mp4", "https://example.com/show.m3u8", "https://example.com/show.mpd"] {
            XCTAssertThrowsError(try OfflineDownload(url: XCTUnwrap(URL(string: address)), title: "Story", filename: "video", provider: "Fixture"))
        }
        XCTAssertThrowsError(try OfflineDownload(url: XCTUnwrap(URL(string: "https://example.com/signed")), title: "Story", filename: "show.m3u8", provider: "Fixture"))
    }
    func testHTTP200ErrorPagesAndHiddenPlaylistsNeverBecomeOfflineVideo() throws {
        for (mime, body) in [("text/html", "<html>Access denied</html>"), ("application/octet-stream", "#EXTM3U\n#EXT-X-STREAM-INF:1"),
                             ("application/dash+xml", "<MPD>stream manifest</MPD>"), ("application/json", "{\"error\":\"expired\"}"),
                             ("video/mp4", "<!DOCTYPE html><html>Error</html>")] {
            XCTAssertThrowsError(try OfflineDownloadPolicy.validateResponse(status: 200, mime: mime, prefix: Data(body.utf8), size: 2048))
        }
        XCTAssertThrowsError(try OfflineDownloadPolicy.validateResponse(status: 403, mime: "video/mp4", prefix: Data(repeating: 0, count: 32), size: 2048))
        XCTAssertThrowsError(try OfflineDownloadPolicy.validateResponse(status: 200, mime: "video/mp4", prefix: Data(), size: 0))
        XCTAssertNoThrow(try OfflineDownloadPolicy.validateResponse(status: 206, mime: "application/octet-stream", prefix: Data([0x1a, 0x45, 0xdf, 0xa3]), size: 1_000_000))
    }
    func testSignedURLAndBatchMetadataRoundTripWithoutLeakingIntoLocalFilename() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/requestdl?token=private&file_id=4"))
        var item = try OfflineDownload(url: url, title: "Story", filename: "../../Season 1/episode.mkv", provider: "TorBox", animeID: 42)
        XCTAssertEqual(item.fileExtension, "mkv"); XCTAssertNil(item.episode)
        XCTAssertFalse(item.localFilename.contains("private")); XCTAssertFalse(item.localFilename.contains("/"))
        XCTAssertFalse(item.playsInApp)
        item.received = 300; item.expected = 200; XCTAssertEqual(item.fraction, 1)
        item.sourceURL = nil; item.state = .ready
        let restored = try JSONDecoder().decode(OfflineDownload.self, from: JSONEncoder().encode(item))
        XCTAssertNil(restored.sourceURL); XCTAssertEqual(restored.id, item.id)
        XCTAssertEqual(restored.state, .ready)
        XCTAssertEqual(OfflineDownloadPolicy.fileExtension(filename: "episode.MP4", url: url), "mp4")
    }
}
