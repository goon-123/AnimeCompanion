import XCTest
@testable import AnimeCore

final class MangaExtensionLanguageTests: XCTestCase {
    func testDescriptorListsSelectableLanguagesWithoutMultilingual() throws {
        let entry = try descriptor()
        XCTAssertEqual(entry.selectableLanguages, ["ar", "en", "es"])
    }

    func testDefaultInstallationKeepsEverySource() throws {
        let installed = try InstalledMangaExtension(descriptor: descriptor(), inspection: inspection())
        XCTAssertNil(installed.languages)
        XCTAssertEqual(installed.activeSources.count, 4)
        XCTAssertEqual(installed.availableLanguages, ["ar", "en", "es"])
    }

    func testChosenLanguagesFilterSourcesAndKeepMultilingual() throws {
        let installed = try InstalledMangaExtension(descriptor: descriptor(), inspection: inspection(), languages: ["en"])
        XCTAssertEqual(installed.languages, ["en"])
        XCTAssertEqual(installed.activeSources.map(\.language).sorted(), ["all", "en"])
        XCTAssertEqual(installed.sources.count, 4, "Every source stays available for links that already use it")
    }

    func testSelectionCoveringEveryLanguageOrNoneIsStoredAsAll() {
        let available = ["ar", "en", "es"]
        XCTAssertNil(InstalledMangaExtension.normalized(Set(available), available: available))
        XCTAssertNil(InstalledMangaExtension.normalized([], available: available))
        XCTAssertNil(InstalledMangaExtension.normalized(["fr"], available: available))
        XCTAssertNil(InstalledMangaExtension.normalized(["en"], available: ["en"]))
        XCTAssertEqual(InstalledMangaExtension.normalized(["en", "fr"], available: available), ["en"])
    }

    func testInstallationsSavedBeforeLanguageSelectionDecode() throws {
        let installed = try InstalledMangaExtension(descriptor: descriptor(), inspection: inspection(), languages: ["es"])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(installed)) as? [String: Any])
        object.removeValue(forKey: "languages")
        let legacy = try JSONDecoder().decode(InstalledMangaExtension.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(legacy.languages)
        XCTAssertEqual(legacy.activeSources.count, 4)
    }

    func testStorageSavesLanguageSelection() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = MangaExtensionStorage(directory: directory)
        let installed = try InstalledMangaExtension(descriptor: descriptor(), inspection: inspection())
        _ = try await storage.commit(installed, apk: Data([1, 2, 3]))
        var state = try await storage.setLanguages(installed.id, languages: ["ar"])
        XCTAssertEqual(state.installations.first?.languages, ["ar"])
        let reloaded = try await MangaExtensionStorage(directory: directory).load()
        XCTAssertEqual(reloaded.installations.first?.activeSources.map(\.language).sorted(), ["all", "ar"])
        state = try await storage.setLanguages(installed.id, languages: ["ar", "en", "es"])
        XCTAssertNil(state.installations.first?.languages)
    }

    func testBulkSearchUsesOnlyChosenLanguages() throws {
        let installed = try InstalledMangaExtension(descriptor: descriptor(), inspection: inspection(), languages: ["en"])
        let sources = MangaBulkSearch.sources(in: [installed], allowMature: true, pinned: [], pinnedOnly: false)
        XCTAssertEqual(sources.map(\.language).sorted(), ["all", "en"])
    }
}

private let languages = [("1001", "en"), ("1002", "ar"), ("1003", "es"), ("1004", "all")]

private func descriptor() throws -> MangaExtensionDescriptor {
    let object: [String: Any] = [
        "name": "Multi", "packageName": "eu.kanade.tachiyomi.extension.all.multi", "apiVersion": "1.5",
        "versionCode": 1, "versionName": "1.5.1",
        "apkURL": "https://github.com/keiyoushi/extensions/releases/download/multi/multi-v1.5.1.apk",
        "contentWarning": 0, "sha256": String(repeating: "b", count: 64),
        "sources": languages.map { ["id": $0.0, "name": "Multi", "language": $0.1, "homeURL": "https://example.com"] }
    ]
    return try JSONDecoder().decode(MangaExtensionDescriptor.self, from: JSONSerialization.data(withJSONObject: object))
}

private func inspection() throws -> MangaExtensionInspection {
    let object: [String: Any] = [
        "packageName": "eu.kanade.tachiyomi.extension.all.multi", "versionName": "1.5.1",
        "sources": languages.enumerated().map { index, value in
            ["index": index, "id": value.0, "name": "Multi", "language": value.1, "homeURL": "https://example.com", "supportsLatest": true]
        }
    ]
    return try JSONDecoder().decode(MangaExtensionInspection.self, from: JSONSerialization.data(withJSONObject: object))
}
