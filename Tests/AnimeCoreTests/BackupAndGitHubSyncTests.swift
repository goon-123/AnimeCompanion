import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AnimeCore

final class BackupAndGitHubSyncTests: XCTestCase {
    private let first = "00000000-0000-0000-0000-000000000001", second = "00000000-0000-0000-0000-000000000002"
    private func title(_ url: String = "/story") -> MangaTitleReference {
        .init(source: .init(extensionID: "example.extension", sourceID: "en", name: "Example", language: "en", homeURL: "https://example.com"),
              manga: .init(url: url, title: "Story"))
    }

    // MARK: Files from other versions

    /// Build 248 renamed iPad's layout setting. Every file with the old name was
    /// then refused as a whole: backups, the other device's file and the journal.
    func testARenamedSettingNoLongerRefusesTheFile() throws {
        var payload = DeviceSyncPayload(); payload.reading.save(title("/a"), saved: true)
        var values = try payload.encodedValues()
        let kept = values
        values["preference.display.ipad.layout"] = try DeviceSyncCoding.encode(DeviceSyncPreference.string("sidebar"))
        values["from.a.later.version"] = Data("{}".utf8)
        let backup = try DeviceSyncBackup.read(DeviceSyncCoding.encode(DeviceSyncBackup(values: values)))
        XCTAssertEqual(backup.values, kept); XCTAssertEqual(backup.skipped, 2)

        var document = DeviceSyncDocument()
        for (key, value) in values { document.entries[key] = .init(clock: 5, author: first, value: value) }
        document.entries["preference.removed.setting"] = .init(clock: 5, author: first, value: nil)
        XCTAssertEqual(try DeviceSyncDocument.read(DeviceSyncCoding.encode(document)).values, kept)

        var old = DeviceSyncJournal(deviceID: first); old.observe(values); old.finishBootstrap()
        var journal = try DeviceSyncJournal.read(DeviceSyncCoding.encode(old))
        XCTAssertEqual(journal.observed, kept)
        journal.observe(kept)
        XCTAssertEqual(Set(journal.document.entries.keys), Set(kept.keys), "The old name must not become a deletion")
        XCTAssertNoThrow(try journal.document.validate())
    }
    func testWrongFilesSayWhatToDo() {
        XCTAssertThrowsError(try DeviceSyncBackup.read(Data([0x1F, 0x8B, 8, 0]))) { XCTAssertEqual($0 as? DeviceSyncBackupError, .notABackup(true)) }
        XCTAssertThrowsError(try DeviceSyncBackup.read(Data("{}".utf8))) { XCTAssertEqual($0 as? DeviceSyncBackupError, .notABackup(false)) }
    }

    // MARK: Categories and what a backup holds

    func testCategoriesBookmarksAndDeviceChoicesComeBack() throws {
        var payload = DeviceSyncPayload(); payload.reading.save(title("/a"), saved: true)
        payload.reading.records[0].bookmarks = ["/a/2", "/a/1"]
        let id = payload.reading.records[0].id
        let late = payload.categories.create("Later")!, now = payload.categories.create("Now")!
        payload.categories.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        payload.categories.set([id], in: late.id, included: true)
        let saved = DeviceSyncBackup(values: try payload.encodedValues(), device: "iPhone",
                                     deviceValues: [HomePictureLook.storageKey: .string("full"), "anilist.clientID": .string("no")])
        let read = try DeviceSyncBackup.read(DeviceSyncCoding.encode(saved)), back = try DeviceSyncPayload(values: read.values)
        XCTAssertEqual(back.categories, payload.categories); XCTAssertEqual(back.categories.categories.map(\.id), [now.id, late.id])
        XCTAssertEqual(back.reading.records.first?.bookmarks, ["/a/1", "/a/2"])
        XCTAssertNotNil(back.reading.records.first?.savedAt)
        XCTAssertEqual(read.device, "iPhone"); XCTAssertEqual(read.deviceValues, [HomePictureLook.storageKey: .string("full")])
        let library = read.values(for: [.library])
        XCTAssertTrue(library.keys.contains { $0.hasPrefix("category.") } && library.keys.contains { $0.hasPrefix("book.title.") })
        XCTAssertFalse(library.keys.contains { $0.hasPrefix("reader.") || $0.hasPrefix("extension") || $0.hasPrefix("preference.") })
        XCTAssertEqual(read.values(for: Set(DeviceSyncBackupPart.allCases)), read.values)
        XCTAssertTrue(DeviceSyncPreferences.deviceKeys.isDisjoint(with: DeviceSyncPreferences.keys))
    }
    func testTheSameCategoryMadeOnTwoDevicesBecomesOne() throws {
        func state(_ category: String, _ series: String) throws -> [String: Data] {
            try DeviceSyncPayload.categoryValues(SavedCategories(categories: [.init(id: UUID(uuidString: category)!, name: "Weekly")], assignments: [series: [UUID(uuidString: category)!]]))
        }
        let both = try state(first, "a").merging(state(second, "b")) { $1 }
        let value = try DeviceSyncPayload(values: both).categories
        XCTAssertEqual(value.categories.map(\.id.uuidString), [first])
        XCTAssertEqual(value.assignments, ["a": [UUID(uuidString: first)!], "b": [UUID(uuidString: first)!]])

        // Each device applies what it can show; both end with the same.
        var a = DeviceSyncJournal(deviceID: first), b = DeviceSyncJournal(deviceID: second)
        a.observe(try state(first, "a")); a.finishBootstrap(); b.observe(try state(second, "b")); b.finishBootstrap()
        for _ in 0..<3 {
            for turn in 0..<2 {
                var journal = turn == 0 ? a : b
                let baseline = journal.observed
                try journal.document.merge(turn == 0 ? b.document : a.document)
                let desired = journal.document.values
                journal.acceptApplied(try DeviceSyncPayload.categoryValues(DeviceSyncPayload(values: desired).categories), baseline: baseline, desired: desired)
                if turn == 0 { a = journal } else { b = journal }
            }
        }
        XCTAssertEqual(a.observed, b.observed); XCTAssertEqual(a.document, b.document)
        XCTAssertEqual(try DeviceSyncPayload(values: a.observed).categories, value)
    }

    // MARK: Backup folder

    func testOnlyOldAutomaticBackupsAreCleared() {
        let zone = TimeZone(identifier: "UTC")!, day = Date(timeIntervalSince1970: 1_800_000_000)
        let daily = (0..<10).map { BackupFiles.name(.automatic, at: day.addingTimeInterval(Double($0) * 86_400), timeZone: zone) }
        let mine = (0..<10).map { BackupFiles.name(.manual, at: day.addingTimeInterval(Double($0) * 86_400), timeZone: zone) }
        XCTAssertEqual(daily[0], "AniNext Daily 2027-01-15 08.00.00.json")
        XCTAssertEqual(Set(BackupFiles.surplus((daily + mine + ["notes.txt", "AniNext Daily notes.txt"]).shuffled())), Set(daily.prefix(3)))
        XCTAssertTrue(BackupFiles.isDue(last: nil)); XCTAssertFalse(BackupFiles.isDue(last: day, now: day.addingTimeInterval(3600)))
        XCTAssertTrue(BackupFiles.isDue(last: day, now: day.addingTimeInterval(80_000)))
        XCTAssertTrue(BackupFiles.isDue(last: day.addingTimeInterval(90_000), now: day), "A clock moved back must not stop them")
    }

    // MARK: GitHub

    /// Enough of GitHub's gists to sync through.
    private final class FakeGitHub: @unchecked Sendable {
        private let lock = NSLock()
        var gists: [(id: String, title: String, files: [String: String])] = [("other", "Notes", ["a.txt": "x"])]
        var log: [String] = [], status: Int?, longFiles = false
        func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
            lock.lock(); defer { lock.unlock() }
            let url = request.url!, method = request.httpMethod ?? "GET"
            log.append("\(method) \(url.host!)\(url.path)")
            func reply(_ code: Int, _ json: Any = [String: String](), tag: String? = nil) throws -> (Data, HTTPURLResponse) {
                (try JSONSerialization.data(withJSONObject: json), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: tag.map { ["ETag": $0] })!)
            }
            if let status { return try reply(status) }
            if url.host == "gist.githubusercontent.com" {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"), "The token only goes to GitHub's API")
                let text = gists.flatMap(\.files).first { $0.key == url.lastPathComponent }!.value
                return (Data(text.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ghp_madeUpTokenForTests")
            func json(_ index: Int) -> [String: Any] {
                var files: [String: Any] = [:]
                for (name, text) in gists[index].files {
                    files[name] = longFiles ? ["truncated": true, "content": "cut", "raw_url": "https://gist.githubusercontent.com/x/" + name] as [String: Any]
                                            : ["truncated": false, "content": text] as [String: Any]
                }
                return ["id": gists[index].id, "description": gists[index].title, "created_at": "2026-01-0\(index + 1)T00:00:00Z", "files": files]
            }
            let body = try request.httpBody.map { try JSONSerialization.jsonObject(with: $0) as! [String: Any] }
            if url.path == "/gists" {
                if method == "GET" { return try reply(200, gists.indices.map(json)) }
                XCTAssertEqual(body?["public"] as? Bool, false)
                gists.append(("made", body!["description"] as! String, (body!["files"] as! [String: [String: String]]).mapValues { $0["content"]! }))
                return try reply(201, json(gists.count - 1))
            }
            guard let index = gists.firstIndex(where: { $0.id == url.lastPathComponent }) else { return try reply(404) }
            if method == "PATCH" {
                for (name, file) in body!["files"] as! [String: [String: String]] { gists[index].files[name] = file["content"]! }
                return try reply(200, json(index))
            }
            let tag = "\"\(gists[index].files.values.sorted().joined().hashValue)\""
            if request.value(forHTTPHeaderField: "If-None-Match") == tag { return try reply(304) }
            return try reply(200, json(index), tag: tag)
        }
    }
    private func sync(_ hub: FakeGitHub) -> GitHubSync { GitHubSync(token: "ghp_madeUpTokenForTests") { try hub.answer($0) } }

    func testTwoDevicesShareOneSecretGist() async throws {
        let hub = FakeGitHub(), phone = sync(hub), tablet = sync(hub)
        try await phone.connect(); try await tablet.connect()
        XCTAssertEqual(hub.gists.filter { $0.title == GitHubSync.title }.count, 1)
        try await phone.write("from phone", device: first)
        try await tablet.write("from tablet", device: second)
        let files = try await phone.read()
        XCTAssertEqual(files.files, [first + ".aninext": "from phone", second + ".aninext": "from tablet"]); XCTAssertTrue(files.changed)
        let again = try await phone.read()
        XCTAssertEqual(again.files, files.files); XCTAssertFalse(again.changed)
        let before = hub.log.count
        try await phone.write("from phone", device: first)
        XCTAssertEqual(hub.log.count, before, "An unchanged library isn't sent again")
        XCTAssertEqual(hub.gists[0].files, ["a.txt": "x"])
        hub.longFiles = true
        let long = try await sync(hub).read()
        XCTAssertEqual(long.files, files.files)
    }
    func testADeletedGistIsMadeAgainAndErrorsArePlain() async throws {
        let hub = FakeGitHub(), phone = sync(hub)
        try await phone.write("one", device: first)
        hub.gists.removeAll { $0.title == GitHubSync.title }
        do { _ = try await phone.read(); XCTFail("The missing gist must be noticed") } catch {}
        try await phone.write("one", device: first)
        XCTAssertEqual(hub.gists.last?.files[first + ".aninext"], "one")
        for (code, expected) in [(401, GitHubSyncError.token), (403, .permission), (429, .busy), (502, .offline)] {
            hub.status = code
            do { _ = try await phone.read(); XCTFail("\(code)") } catch { XCTAssertEqual(error as? GitHubSyncError, expected) }
        }
        do { try await phone.write(String(repeating: "a", count: GitHubSync.maximumText + 1), device: first); XCTFail("Too large") }
        catch { XCTAssertEqual(error as? GitHubSyncError, .tooLarge) }
    }
    func testPastedTokensAreCleaned() {
        XCTAssertEqual(GitHubSync.clean("  ghp_madeUpTokenForTests\n"), "ghp_madeUpTokenForTests")
        for wrong in ["", "short", "https://github.com/settings/tokens", "ghp_made up token for tests"] { XCTAssertNil(GitHubSync.clean(wrong), wrong) }
        XCTAssertEqual(DeviceSyncLocation.restored(saved: "github", hasFolderBookmark: false), .github)
    }
}
