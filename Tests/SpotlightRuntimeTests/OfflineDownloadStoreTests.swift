import XCTest
import AnimeCore
@testable import AnimeCompanion

final class OfflineDownloadStoreTests: XCTestCase {
    @MainActor private final class CapturedTasks { var values: [URLSessionDownloadTask] = [] }
    @MainActor private func makeStore(items: [OfflineDownload] = [], fileInstaller: OfflineDownloadFileInstaller = OfflineDownloadFileInstaller()) throws -> (OfflineDownloadStore, CapturedTasks, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("offline-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: directory.appendingPathComponent("index.json"))
        let captured = CapturedTasks()
        let store = OfflineDownloadStore(directory: directory, configuration: .ephemeral, observeSystem: false, fileInstaller: fileInstaller, launchTask: { captured.values.append($0) })
        addTeardownBlock { await store.reset(); try? FileManager.default.removeItem(at: directory) }
        return (store, captured, directory)
    }
    @MainActor private func add(_ store: OfflineDownloadStore, url: String = "https://video.example/episode.mkv") {
        store.enqueue(url: URL(string: url)!, title: "Owned fixture", filename: "episode.mkv", provider: "Fixture")
    }
    private func response(_ status: Int, url: String = "https://video.example/episode.mkv", size: Int? = nil) -> HTTPURLResponse {
        var headers = ["Content-Type": "video/x-matroska", "Content-Disposition": "attachment; filename=episode.mkv"]
        if let size { headers["Content-Length"] = String(size) }
        return HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }
    @MainActor func testZeroBytesShowConnectingAndPauseCallbacksCannotChangeANewAttempt() throws {
        let (store, captured, _) = try makeStore(); add(store)
        let id = try XCTUnwrap(store.items.first?.id), first = captured.values[0].taskIdentifier
        XCTAssertEqual(store.items[0].state, .preparing)
        store.recordProgress(taskID: first, received: 0, expected: 1000)
        XCTAssertEqual(store.items[0].state, .preparing)
        store.pause(id); XCTAssertEqual(store.items[0].state, .paused)
        store.resume(id)
        let second = captured.values.last!.taskIdentifier
        XCTAssertNotEqual(first, second)
        store.finish(taskID: first, response: nil, error: URLError(.cancelled) as NSError)
        store.recordProgress(taskID: first, received: 999, expected: 1000)
        XCTAssertEqual(store.items[0].taskID, second); XCTAssertEqual(store.items[0].received, 0)
        store.recordProgress(taskID: second, received: 200, expected: 1000)
        XCTAssertEqual(store.items[0].state, .downloading); XCTAssertEqual(store.items[0].received, 200)
        store.remove(id)
        store.finish(taskID: second, response: nil, error: URLError(.cancelled) as NSError)
        XCTAssertTrue(store.items.isEmpty)
    }
    @MainActor func testStallsRecoverThreeTimesThenStopWithoutAnInfiniteSpinner() throws {
        let (store, captured, _) = try makeStore(); add(store)
        let start = Date(); store.setActive(true, now: start)
        for attempt in 1...3 {
            store.checkHealth(now: start.addingTimeInterval(Double(attempt) * 300))
            XCTAssertEqual(store.items[0].retryCount, attempt)
            XCTAssertEqual(store.items[0].state, .retrying)
        }
        store.checkHealth(now: start.addingTimeInterval(1200))
        XCTAssertEqual(store.items[0].state, .failed); XCTAssertEqual(store.items[0].issue, .stalled)
        XCTAssertNil(store.items[0].taskID); XCTAssertEqual(captured.values.count, 4)
        store.checkHealth(now: start.addingTimeInterval(1800)); XCTAssertEqual(captured.values.count, 4)
    }
    @MainActor func testWiFiLossWaitsWithoutUsingUpRetriesAndReconnectGetsGrace() throws {
        let (store, _, _) = try makeStore(); add(store)
        let start = Date(); store.setActive(true, now: start)
        store.updateConnection(.offline, now: start)
        store.checkHealth(now: start.addingTimeInterval(600))
        XCTAssertEqual(store.items[0].state, .waiting); XCTAssertNil(store.items[0].retryCount)
        store.updateConnection(.wifi, now: start.addingTimeInterval(601))
        store.checkHealth(now: start.addingTimeInterval(620))
        XCTAssertEqual(store.items[0].state, .preparing); XCTAssertNil(store.items[0].retryCount)
        store.setActive(false)
        store.checkHealth(now: start.addingTimeInterval(1200)); XCTAssertNil(store.items[0].retryCount)
    }
    @MainActor func testTransientFailureRetriesButDeniedSourceStopsAndFreshSelectionReusesTheRow() throws {
        let (store, captured, _) = try makeStore(); add(store)
        let id = store.items[0].id
        store.finish(taskID: captured.values[0].taskIdentifier, response: nil, error: URLError(.networkConnectionLost) as NSError)
        XCTAssertEqual(store.items[0].retryCount, 1); XCTAssertEqual(captured.values.count, 2)
        store.recordProgress(taskID: captured.values[1].taskIdentifier, received: 200, expected: 1000)
        store.finish(taskID: captured.values[1].taskIdentifier, response: response(403), error: nil)
        XCTAssertEqual(store.items[0].state, .failed); XCTAssertEqual(store.items[0].issue, .expiredSource)
        add(store, url: "https://video.example/episode.mkv?fresh=1")
        XCTAssertEqual(store.items.count, 1); XCTAssertEqual(store.items[0].id, id)
        XCTAssertEqual(store.items[0].state, .preparing); XCTAssertEqual(store.items[0].retryCount, 0)
        XCTAssertEqual(store.items[0].received, 0); XCTAssertEqual(store.items[0].expected, 0)
    }
    @MainActor func testExpiredTorBoxCDNRedirectCanRetryTheOriginalPermalink() throws {
        let (store, captured, _) = try makeStore()
        add(store, url: "https://api.torbox.app/v1/api/torrents/requestdl?token=owned-key&torrent_id=7&file_id=9&redirect=true")
        store.finish(taskID: captured.values[0].taskIdentifier, response: response(403, url: "https://cdn.example/old.mkv"), error: nil)
        XCTAssertEqual(store.items[0].state, .retrying); XCTAssertEqual(store.items[0].retryCount, 1)
        XCTAssertEqual(captured.values.last?.originalRequest?.url?.host, "api.torbox.app")
        XCTAssertEqual(store.items[0].received, 0)
    }
    @MainActor func testRelaunchWithoutASystemTaskOffersResumeAndRestartDiscardsOldPartialData() throws {
        var saved = try OfflineDownload(url: URL(string: "https://video.example/episode.mkv")!, title: "Owned fixture", filename: "episode.mkv", provider: "Fixture")
        saved.state = .downloading; saved.taskID = 999; saved.received = 500; saved.expected = 1000
        let (store, captured, directory) = try makeStore(items: [saved])
        let now = Date()
        store.reconcile([], now: now)
        XCTAssertEqual(store.items[0].state, .downloading)
        store.reconcile([], now: now.addingTimeInterval(6))
        XCTAssertEqual(store.items[0].state, .paused); XCTAssertNil(store.items[0].taskID)
        let resume = directory.appendingPathComponent(saved.id.uuidString + ".resume")
        try Data("old-resume".utf8).write(to: resume)
        store.restart(saved.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: resume.path))
        XCTAssertEqual(store.items[0].received, 0); XCTAssertEqual(store.items[0].expected, 0)
        XCTAssertEqual(captured.values.count, 1)
    }
    @MainActor func testTruncatedFilesRetryAndOnlyCompleteFilesBecomeReady() throws {
        let (store, captured, directory) = try makeStore(); add(store)
        let first = captured.values[0].taskIdentifier
        store.recordProgress(taskID: first, received: 100, expected: 200)
        let partial = directory.appendingPathComponent("partial.tmp"); try Data(repeating: 0, count: 100).write(to: partial)
        store.acceptFile(taskID: first, response: response(200, size: 200), location: partial)
        XCTAssertEqual(store.items[0].state, .retrying)
        store.finish(taskID: first, response: response(200, size: 200), error: nil)
        let second = captured.values.last!.taskIdentifier
        let complete = directory.appendingPathComponent("complete.tmp"); try Data(repeating: 0, count: 200).write(to: complete)
        store.recordProgress(taskID: second, received: 200, expected: 200)
        store.acceptFile(taskID: second, response: response(200, size: 200), location: complete)
        store.finish(taskID: second, response: response(200, size: 200), error: nil)
        XCTAssertEqual(store.items[0].state, .ready); XCTAssertNil(store.items[0].sourceURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(store.items[0]).path))
    }
    @MainActor func testInterruptedMetadataCommitRecoversTheAlreadyCompletedFile() throws {
        var item = try OfflineDownload(url: URL(string: "https://video.example/episode.mkv")!, title: "Owned fixture", filename: "episode.mkv", provider: "Fixture")
        item.state = .preparing; item.taskID = 123; item.expected = 200
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("offline-recovery-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode([item]).write(to: directory.appendingPathComponent("index.json"))
        try Data(repeating: 0, count: 200).write(to: directory.appendingPathComponent(item.localFilename))
        let store = OfflineDownloadStore(directory: directory, configuration: .ephemeral, observeSystem: false, launchTask: { _ in XCTFail("Must recover the existing file") })
        addTeardownBlock { await store.reset(); try? FileManager.default.removeItem(at: directory) }
        XCTAssertEqual(store.items[0].state, .ready); XCTAssertNil(store.items[0].sourceURL)
    }
    @MainActor func testCompletionArrivingAfterATaskSnapshotIsNotLost() throws {
        let (store, captured, directory) = try makeStore(); add(store)
        let id = captured.values[0].taskIdentifier, now = Date()
        store.reconcile([], now: now)
        XCTAssertEqual(store.items[0].taskID, id)
        let file = directory.appendingPathComponent("late-completion.tmp")
        try Data(repeating: 0, count: 200).write(to: file)
        store.acceptFile(taskID: id, response: response(200, size: 200), location: file)
        store.finish(taskID: id, response: response(200, size: 200), error: nil)
        store.reconcile([], now: now.addingTimeInterval(6))
        XCTAssertEqual(store.items[0].state, .ready)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(store.items[0]).path))
    }

    @MainActor func testIOSCancellationOffersResumeWithoutBlamingTheSource() throws {
        let (store, captured, _) = try makeStore(); add(store)
        store.finish(taskID: captured.values[0].taskIdentifier, response: nil, error: URLError(.cancelled) as NSError)
        XCTAssertEqual(store.items[0].state, .paused); XCTAssertNil(store.items[0].retryCount)
        XCTAssertTrue(store.items[0].message?.contains("iOS interrupted") == true)
        store.resume(store.items[0].id)
        XCTAssertEqual(store.items[0].state, .preparing); XCTAssertEqual(captured.values.count, 2)
    }

    @MainActor func testSystemTemporaryFileIsMovedBeforeProtectionAndRestrictedOwnershipFallsBackToACopy() throws {
        var protectedURLs: [URL] = []
        let installer = OfflineDownloadFileInstaller(protect: { url in
            protectedURLs.append(url)
            if url.pathExtension == "pending" { throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError) }
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        })
        let (store, captured, directory) = try makeStore(fileInstaller: installer); add(store)
        let source = directory.appendingPathComponent("system-download.tmp")
        let data = Data(repeating: 0x1a, count: 200); try data.write(to: source)
        store.acceptFile(taskID: captured.values[0].taskIdentifier, response: response(200, size: 200), location: source)
        XCTAssertEqual(store.items[0].state, .ready)
        XCTAssertFalse(protectedURLs.contains(source), "Never change metadata on URLSession's temporary source")
        XCTAssertEqual(protectedURLs.map(\.pathExtension), ["pending", "owned"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try Data(contentsOf: store.fileURL(store.items[0])), data)
        XCTAssertFalse(store.hasRetainedFile(store.items[0].id))
    }
    @MainActor func testFailedFileProtectionRetainsTheCompleteVideoAndRetryDoesNotDownloadItAgain() throws {
        var allowsProtection = false
        let installer = OfflineDownloadFileInstaller(protect: { url in
            guard allowsProtection else { throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError) }
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        })
        let (store, captured, directory) = try makeStore(fileInstaller: installer); add(store)
        let source = directory.appendingPathComponent("finished.tmp")
        try Data(repeating: 0x1a, count: 200).write(to: source)
        let first = captured.values[0].taskIdentifier, id = store.items[0].id
        store.acceptFile(taskID: first, response: response(200, size: 200), location: source)
        store.finish(taskID: first, response: response(200, size: 200), error: nil)
        XCTAssertEqual(store.items[0].state, .failed); XCTAssertEqual(store.items[0].issue, .fileAccess)
        XCTAssertEqual(store.items[0].received, 200); XCTAssertTrue(store.hasRetainedFile(id))
        XCTAssertFalse(store.items[0].message?.contains("Free") == true)
        allowsProtection = true
        store.resume(id)
        XCTAssertEqual(store.items[0].state, .ready); XCTAssertEqual(captured.values.count, 1)
        XCTAssertFalse(store.hasRetainedFile(id))
    }
    @MainActor func testRetainedFileCanFinishSavingAfterAnAppRelaunch() throws {
        let denied = OfflineDownloadFileInstaller(protect: { _ in throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError) })
        let (store, captured, directory) = try makeStore(fileInstaller: denied); add(store)
        let source = directory.appendingPathComponent("finished.tmp")
        try Data(repeating: 0x1a, count: 200).write(to: source)
        store.acceptFile(taskID: captured.values[0].taskIdentifier, response: response(200, size: 200), location: source)
        XCTAssertTrue(store.hasRetainedFile(store.items[0].id))
        let reopened = OfflineDownloadStore(directory: directory, configuration: .ephemeral, observeSystem: false,
            launchTask: { _ in XCTFail("A complete retained file must not need another transfer") })
        addTeardownBlock { await reopened.reset() }
        XCTAssertEqual(reopened.items[0].state, .ready); XCTAssertNil(reopened.items[0].sourceURL)
    }
    @MainActor func testGenericWriteFailuresDoNotTellTheUserTheDiskIsFull() throws {
        let (store, captured, _) = try makeStore(); add(store)
        store.finish(taskID: captured.values[0].taskIdentifier, response: nil, error: URLError(.cannotMoveFile) as NSError)
        XCTAssertEqual(store.items[0].compatibilityMode, true)
        XCTAssertEqual(store.items[0].state, .preparing)
        let fallback = try XCTUnwrap(store.items[0].taskID)
        XCTAssertLessThan(fallback, 0)
        store.finish(taskID: fallback, response: nil, error: URLError(.cannotMoveFile) as NSError)
        XCTAssertEqual(captured.values.count, 2, "Switch transport once; never loop on a file handoff failure")
        XCTAssertEqual(store.items[0].issue, .fileSave)
        XCTAssertEqual(store.items[0].failure?.summary, "iOS download handoff · URL -3005")
        XCTAssertFalse(store.items[0].message?.contains("Free") == true)
    }
    @MainActor func testFreshAndManualRequestsStartWithoutRetryDelayOrStaleCompletedBytes() throws {
        var old = try OfflineDownload(url: URL(string: "https://video.example/episode.mkv")!, title: "Owned fixture", filename: "episode.mkv", provider: "Fixture")
        old.state = .failed; old.received = 200; old.expected = 200; old.issue = .storage
        let (store, captured, _) = try makeStore(items: [old])
        store.resume(old.id)
        XCTAssertEqual(store.items[0].received, 0); XCTAssertEqual(store.items[0].state, .preparing)
        XCTAssertNil(captured.values[0].earliestBeginDate)
        XCTAssertEqual(captured.values[0].priority, URLSessionTask.highPriority)
        XCTAssertEqual(captured.values[0].countOfBytesClientExpectsToReceive, 200)
        store.restart(old.id)
        XCTAssertNil(captured.values.last!.earliestBeginDate)
    }

    @MainActor func testLegacyGenericStorageMessageIsNoLongerPresentedAsConfirmedDiskFull() throws {
        var old = try OfflineDownload(url: URL(string: "https://video.example/episode.mkv")!, title: "Owned fixture", filename: "episode.mkv", provider: "Fixture")
        old.state = .failed; old.issue = .storage; old.received = 200; old.expected = 200
        old.message = "The file could not be written. Free up storage, unlock the device, then retry."
        let (store, _, _) = try makeStore(items: [old])
        XCTAssertEqual(store.items[0].issue, .fileSave)
        XCTAssertFalse(store.items[0].message?.contains("Free up storage") == true)
        store.resume(old.id)
        XCTAssertEqual(store.items[0].compatibilityMode, true)
        XCTAssertEqual(store.items[0].state, .preparing)
    }

    @MainActor func testCompatibilityTaskIdentifiersCannotModifyABackgroundDownload() throws {
        let (store, _, _) = try makeStore(); add(store)
        let first = store.items[0].id, firstKey = try XCTUnwrap(store.items[0].taskID)
        store.enqueue(url: URL(string: "https://video.example/other.mkv")!, title: "Other fixture", filename: "other.mkv", provider: "Fixture")
        let other = store.items[0].id, otherKey = try XCTUnwrap(store.items[0].taskID)
        store.useCompatibilityDownload(first)
        let compatibilityKey = try XCTUnwrap(store.items.first { $0.id == first }?.taskID)
        XCTAssertLessThan(compatibilityKey, 0)
        store.recordProgress(taskID: compatibilityKey, received: 50, expected: 200)
        store.recordProgress(taskID: firstKey, received: 999, expected: 1000)
        store.finish(taskID: firstKey, response: nil, error: URLError(.cancelled) as NSError)
        store.reconcile([])
        XCTAssertEqual(store.items.first { $0.id == first }?.taskID, compatibilityKey)
        XCTAssertEqual(store.items.first { $0.id == first }?.received, 50)
        XCTAssertEqual(store.items.first { $0.id == other }?.taskID, otherKey)
        XCTAssertEqual(store.items.first { $0.id == other }?.received, 0)
    }

    @MainActor func testConfirmedDiskFullDoesNotWasteBandwidthOnCompatibilityRetry() throws {
        let (store, captured, _) = try makeStore(); add(store)
        let error = NSError(domain: NSURLErrorDomain, code: URLError.cannotWriteToFile.rawValue,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 28)])
        store.finish(taskID: captured.values[0].taskIdentifier, response: nil, error: error)
        XCTAssertEqual(store.items[0].issue, .storage); XCTAssertEqual(store.items[0].state, .failed)
        XCTAssertNotEqual(store.items[0].compatibilityMode, true); XCTAssertEqual(captured.values.count, 1)
    }

    @MainActor private func verifyRealDownload(background: Bool, compatibility: Bool = false) async throws {
        let fixture = OfflineDownloadHTTPFixture(), url = try await fixture.start()
        defer { fixture.stop() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("offline-http-" + UUID().uuidString)
        let configuration = background ? OfflineDownloadStore.backgroundConfiguration(identifier: "com.animecompanion.tests." + UUID().uuidString) : .ephemeral
        let store = OfflineDownloadStore(directory: directory, configuration: configuration, observeSystem: false)
        addTeardownBlock { await store.reset(); try? FileManager.default.removeItem(at: directory) }
        store.enqueue(url: url, title: "HTTP fixture", filename: "episode.mkv", provider: "Local fixture")
        if compatibility { store.useCompatibilityDownload(try XCTUnwrap(store.items.first?.id)) }
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline && store.items[0].state != .ready && store.items[0].state != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        let item = try XCTUnwrap(store.items.first)
        XCTAssertEqual(item.state, .ready, "\(item.message ?? "No message"); \(item.failure?.summary ?? "No error code")")
        guard item.state == .ready else { return }
        XCTAssertEqual(item.compatibilityMode == true, compatibility, "The real background path must succeed without silently using its fallback")
        XCTAssertEqual(try Data(contentsOf: store.fileURL(item)), fixture.payload)
        XCTAssertEqual(item.received, Int64(fixture.payload.count)); XCTAssertNil(item.sourceURL)
        XCTAssertFalse(store.hasRetainedFile(item.id))
    }
    @MainActor func testRealBackgroundHTTPDownloadInstallsEveryByte() async throws {
        try await verifyRealDownload(background: true)
    }
    @MainActor func testRealInProcessHTTPDownloadInstallsEveryByte() async throws {
        try await verifyRealDownload(background: false)
    }
    @MainActor func testRealCompatibilityHTTPDownloadInstallsEveryByteAndIgnoresCancelledOriginal() async throws {
        try await verifyRealDownload(background: true, compatibility: true)
    }

}
