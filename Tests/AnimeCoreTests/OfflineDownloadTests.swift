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
    func testOldDownloadIndexStillDecodesAndIncompleteFilesAreRejected() throws {
        var item = try OfflineDownload(url: XCTUnwrap(URL(string: "https://example.com/video")), title: "Story", filename: "episode.mp4", provider: "Fixture")
        item.state = .downloading; item.received = 125; item.expected = 1000
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        for key in ["retryCount", "lastActivityAt", "retryAt", "issue", "failure", "compatibilityMode"] { object.removeValue(forKey: key) }
        let restored = try JSONDecoder().decode(OfflineDownload.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(restored.state, .downloading); XCTAssertNil(restored.retryCount)
        XCTAssertThrowsError(try OfflineDownloadPolicy.validateResponse(status: 200, mime: "video/mp4", prefix: Data(repeating: 0, count: 32), size: 125, expectedSize: 1000))
    }
    func testWatchdogDoesNotFightOfflineWaitingBackgroundOrScheduledBackoff() {
        let start = Date(timeIntervalSince1970: 1000), now = start.addingTimeInterval(120)
        XCTAssertTrue(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: start, now: now, connection: .wifi))
        for connection in [OfflineDownloadConnection.offline, .cellular, .checking] {
            XCTAssertFalse(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: start, now: now, connection: connection))
        }
        XCTAssertFalse(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: now.addingTimeInterval(-5), now: now, connection: .wifi))
        XCTAssertFalse(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: start, now: now, connection: .wifi, retryAt: now.addingTimeInterval(10)))
        XCTAssertFalse(OfflineDownloadRecovery.isStalled(lastActivity: now.addingTimeInterval(-2), foregroundSince: start, now: now, connection: .wifi))
    }
    func testCellularDownloadsFollowTheSettingAndEachRequestKeepsItsRule() throws {
        XCTAssertEqual(OfflineDownloadConnection.current(satisfied: false, wifi: true, cellularAllowed: true), .offline)
        XCTAssertEqual(OfflineDownloadConnection.current(satisfied: true, wifi: true, cellularAllowed: false), .wifi)
        XCTAssertEqual(OfflineDownloadConnection.current(satisfied: true, wifi: false, cellularAllowed: false), .cellular)
        XCTAssertEqual(OfflineDownloadConnection.current(satisfied: true, wifi: false, cellularAllowed: true), .cellularAllowed)
        XCTAssertTrue(OfflineDownloadConnection.cellularAllowed.allowsTransfer)
        XCTAssertFalse(OfflineDownloadConnection.cellular.allowsTransfer)
        // A request from before the setting, or made with it off, stays Wi-Fi only.
        XCTAssertEqual(OfflineDownloadConnection.cellularAllowed.forTransfer(allowsCellular: nil), .cellular)
        XCTAssertEqual(OfflineDownloadConnection.cellularAllowed.forTransfer(allowsCellular: false), .cellular)
        XCTAssertEqual(OfflineDownloadConnection.cellular.forTransfer(allowsCellular: true), .cellularAllowed)
        for connection in [OfflineDownloadConnection.wifi, .offline, .checking] {
            XCTAssertEqual(connection.forTransfer(allowsCellular: true), connection)
            XCTAssertEqual(connection.forTransfer(allowsCellular: nil), connection)
        }
        let start = Date(timeIntervalSince1970: 1000), now = start.addingTimeInterval(120)
        XCTAssertTrue(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: start, now: now, connection: .cellularAllowed))
        // The setting is saved with each download and older records decode without it.
        var item = try OfflineDownload(url: URL(string: "https://example.com/a.mp4")!, title: "A", filename: "a.mp4", provider: "Test")
        item.allowsCellular = true
        XCTAssertEqual(try JSONDecoder().decode(OfflineDownload.self, from: JSONEncoder().encode(item)).allowsCellular, true)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        object.removeValue(forKey: "allowsCellular")
        XCTAssertNil(try JSONDecoder().decode(OfflineDownload.self, from: JSONSerialization.data(withJSONObject: object)).allowsCellular)
    }
    func testRetryBackoffHonorsServerDelayAndClassifiesTerminalErrors() {
        XCTAssertEqual((1...3).map { OfflineDownloadRecovery.retryDelay(attempt: $0) }, [2, 5, 15])
        XCTAssertEqual(OfflineDownloadRecovery.retryDelay(attempt: 1, retryAfter: 120), 120)
        XCTAssertEqual(OfflineDownloadRecovery.retryDelay(attempt: 2, retryAfter: 3600), 300)
        XCTAssertTrue(OfflineDownloadRecovery.isTransientHTTP(429)); XCTAssertTrue(OfflineDownloadRecovery.isTransientHTTP(503))
        XCTAssertFalse(OfflineDownloadRecovery.isTransientHTTP(403)); XCTAssertTrue(OfflineDownloadRecovery.isExpiredHTTP(403))
        XCTAssertTrue(OfflineDownloadRecovery.isTransient(URLError(.timedOut) as NSError))
        XCTAssertFalse(OfflineDownloadRecovery.isTransient(URLError(.userAuthenticationRequired) as NSError))
        XCTAssertTrue(OfflineDownloadRecovery.isStorage(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)))
        XCTAssertFalse(OfflineDownloadRecovery.isStorage(URLError(.timedOut) as NSError))
    }
    func testOnlyTorBoxPermalinksCanRegenerateAnExpiredCDNRedirect() throws {
        let permalink = try XCTUnwrap(URL(string: "https://api.torbox.app/v1/api/torrents/requestdl?token=owned-key&torrent_id=7&file_id=9&redirect=true"))
        let cdn = URL(string: "https://cdn.example/expired.mkv")!
        XCTAssertTrue(OfflineDownloadRecovery.canRefreshRedirect(original: permalink, response: cdn))
        XCTAssertFalse(OfflineDownloadRecovery.canRefreshRedirect(original: permalink, response: permalink))
        XCTAssertFalse(OfflineDownloadRecovery.canRefreshRedirect(original: cdn, response: cdn))
        XCTAssertFalse(OfflineDownloadRecovery.canRefreshRedirect(original: URL(string: "https://example.com/v1/api/torrents/requestdl"), response: cdn))
    }

    func testPermissionsAndGenericWritesAreDifferentFromActualOutOfSpace() {
        let permission = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
        XCTAssertFalse(OfflineDownloadRecovery.isStorage(permission)); XCTAssertTrue(OfflineDownloadRecovery.isFileAccess(permission))
        let generic = URLError(.cannotWriteToFile) as NSError
        XCTAssertFalse(OfflineDownloadRecovery.isStorage(generic)); XCTAssertTrue(OfflineDownloadRecovery.isFileWrite(generic))
        let full = NSError(domain: NSURLErrorDomain, code: URLError.cannotWriteToFile.rawValue,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 28)])
        XCTAssertTrue(OfflineDownloadRecovery.isStorage(full)); XCTAssertFalse(OfflineDownloadRecovery.isFileAccess(full))
        let denied = NSError(domain: NSURLErrorDomain, code: URLError.cannotWriteToFile.rawValue,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 13)])
        XCTAssertFalse(OfflineDownloadRecovery.isStorage(denied)); XCTAssertTrue(OfflineDownloadRecovery.isFileAccess(denied))
    }
    func testZeroByteStallsRecoverSoonerThanInterruptedActiveTransfers() {
        let start = Date(timeIntervalSince1970: 1000), now = start.addingTimeInterval(50)
        XCTAssertTrue(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: start, now: now, connection: .wifi, receivedBytes: 0))
        XCTAssertFalse(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: start, now: now, connection: .wifi, receivedBytes: 100))
        XCTAssertFalse(OfflineDownloadRecovery.isStalled(lastActivity: start, foregroundSince: start, now: now, connection: .offline, receivedBytes: 0))
    }

    func testFailureDetailsKeepOnlyKnownDomainsAndCodesWithoutSourceSecrets() throws {
        let underlying = NSError(domain: NSPOSIXErrorDomain, code: 13, userInfo: [NSFilePathErrorKey: "/private/account/video"])
        let error = NSError(domain: NSURLErrorDomain, code: URLError.cannotMoveFile.rawValue,
            userInfo: [NSUnderlyingErrorKey: underlying, NSURLErrorFailingURLStringErrorKey: "https://cdn.example/video?token=secret-key",
                       NSLocalizedDescriptionKey: "secret-key /private/account/video"])
        let detail = OfflineDownloadFailure(stage: .capture, error: error)
        XCTAssertEqual(detail.summary, "Retaining downloaded file · URL -3005 → POSIX 13")
        let data = try JSONEncoder().encode(detail), encoded = String(decoding: data, as: UTF8.self)
        for secret in ["secret-key", "/private", "cdn.example", "token"] { XCTAssertFalse(encoded.contains(secret)) }
        XCTAssertEqual(try JSONDecoder().decode(OfflineDownloadFailure.self, from: data).summary, detail.summary)
        XCTAssertEqual(OfflineDownloadFailure(stage: .install, error: NSError(domain: "secret-key", code: 7)).summary,
                       "Saving retained file · Other 7")
    }

}
