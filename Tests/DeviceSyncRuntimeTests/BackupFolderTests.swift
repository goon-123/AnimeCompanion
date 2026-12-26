import XCTest
import AnimeCore
@testable import AnimeCompanion

/// Backups in the app's own folder, and the encryption of GitHub sync.
final class BackupFolderTests: XCTestCase {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true) }
    private func backup(at date: Date = Date()) throws -> DeviceSyncBackup {
        var payload = DeviceSyncPayload(); payload.preferences["appearance.scheme.v1"] = .string("dark")
        _ = payload.categories.create("Weekly")
        return DeviceSyncBackup(values: try payload.encodedValues(), createdAt: date, device: "iPhone")
    }
    func testBackupsAreListedReadAndCleared() async throws {
        let directory = folder(); defer { try? FileManager.default.removeItem(at: directory) }
        let backups = BackupFolder(directory: directory)
        var none = await backups.files(); XCTAssertEqual(none, [])
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for day in 0..<9 { try await backups.save(backup(at: start.addingTimeInterval(Double(day) * 86_400)), as: .automatic) }
        let files = try await backups.save(backup(), as: .manual)
        XCTAssertEqual(files.filter { $0.kind == .automatic }.count, 7); XCTAssertEqual(files.filter { $0.kind == .manual }.count, 1)
        let mine = try XCTUnwrap(files.first { $0.kind == .manual })
        let read = try await backups.read(mine.url, copied: false)
        XCTAssertEqual(try DeviceSyncPayload(values: read.values).categories.categories.map(\.name), ["Weekly"]); XCTAssertEqual(read.device, "iPhone")
        XCTAssertTrue(FileManager.default.fileExists(atPath: mine.url.path), "The person's own file stays")
        // One dropped in by hand is listed under its own name; other files aren't.
        try FileManager.default.copyItem(at: mine.url, to: directory.appendingPathComponent("From my iPad.json"))
        try Data().write(to: directory.appendingPathComponent("notes.txt"))
        let all = await backups.files()
        XCTAssertEqual(all.count, 9); XCTAssertEqual(all.first { $0.kind == nil }?.title, "From my iPad")
        none = try await backups.remove(mine); XCTAssertEqual(none.count, 8)
    }
    func testACopyFromThePickerIsDeletedOnceRead() async throws {
        let directory = folder(); defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let copy = directory.appendingPathComponent("copy.json")
        try DeviceSyncCoding.encode(backup()).write(to: copy)
        _ = try await BackupFolder(directory: directory).read(copy, copied: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
    }
    func testGitHubFilesOpenOnlyWithTheSameToken() throws {
        let data = try DeviceSyncCoding.encode(backup()), key = GitHubSyncFolder.key("ghp_madeUpTokenForTests")
        let text = try GitHubSyncFolder.seal(data, key)
        XCTAssertFalse(text.contains("appearance"))
        XCTAssertEqual(GitHubSyncFolder.open(text, GitHubSyncFolder.key("ghp_madeUpTokenForTests")), data)
        XCTAssertNil(GitHubSyncFolder.open(text, GitHubSyncFolder.key("ghp_anotherTokenForTests")))
        XCTAssertNil(GitHubSyncFolder.open("not sealed", key))
    }
    func testAnUnreadableJournalStartsOverInsteadOfStoppingSync() async throws {
        let directory = folder(); defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: directory.appendingPathComponent("journal.json"))
        let id = UUID().uuidString, journal = await DeviceSyncFiles(journalDirectory: directory).loadJournal(deviceID: id)
        XCTAssertEqual(journal.deviceID, id); XCTAssertTrue(journal.bootstrapping)
    }
}
