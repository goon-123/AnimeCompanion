import XCTest
import CryptoKit
import AnimeCore
@testable import AnimeCompanion

@MainActor
final class MangaSourceCheckTests: XCTestCase {
    private let source = MangaSourceReference(extensionID: "owned", sourceID: "1", name: "Owned", language: "en", homeURL: "https://owned.invalid")

    func testSavedReportsGetDatedNamesAndNeverOverwriteEachOther() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let date = Date(timeIntervalSince1970: 1_765_000_000)
        let first = try MangaCheckReportSharing.save(name: "AniNext catalog check", text: "one", at: date, in: folder)
        let second = try MangaCheckReportSharing.save(name: "AniNext catalog check", text: "two", at: date.addingTimeInterval(1), in: folder)
        XCTAssertEqual(first.pathExtension, "txt")
        XCTAssertTrue(first.lastPathComponent.hasPrefix("AniNext catalog check 20"))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "one")
        XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "two")
    }

    func testCatalogHistoryKeepsResultsFromEarlierBuildsAndKnowsWhichAreCurrent() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let entry = MangaCatalogCheckEntry(name: "Owned", language: "en", extensionName: "Example",
                                          record: .init(result: .failed, stage: "Popular list", detail: "Old failure",
                                                        extensionVersion: "1.0", checkedAt: Date(), origin: .aniNext))
        let entries = ["owned/1": entry]
        // The original on-disk format did not record which app ran the checks.
        try JSONEncoder().encode(entries).write(to: url)
        XCTAssertTrue(MangaCatalogCheck(history: MangaCatalogCheckHistory(url: url, build: "173")).entries.isEmpty)
        // Files saved before 0.62.39 hold one build for all their entries.
        MangaCatalogCheckHistory(url: url, build: "172").save(entries)
        let later = MangaCatalogCheckHistory(url: url, build: "175", runtimeSince: 175)
        let loaded = try XCTUnwrap(later.load()["owned/1"])
        XCTAssertEqual(loaded.build, "172")
        XCTAssertEqual(loaded.record, entry.record)
        XCTAssertFalse(later.isCurrent(loaded), "Kept, but from an earlier runtime")
        XCTAssertTrue(MangaCatalogCheckHistory(url: url, build: "174", runtimeSince: 172).isCurrent(loaded))
        XCTAssertTrue(MangaCatalogCheckHistory(url: url, build: "172").isCurrent(loaded))
    }

    func testCatalogRunKeepsEarlierReadsChecksTheRestAndExplainsWhatChanged() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let names = ["1": "One", "2": "Two", "3": "Three", "4": "Four", "5": "Five", "6": "Six"]
        let ids = names.keys.sorted()
        let descriptor = try JSONDecoder().decode(MangaExtensionDescriptor.self, from: JSONSerialization.data(withJSONObject: [
            "name": "Owned", "packageName": "eu.owned", "apiVersion": "1.5", "versionCode": 1, "versionName": "1.0",
            "apkURL": "https://owned.invalid/owned-v1.0.apk", "contentWarning": 0, "sha256": String(repeating: "c", count: 64),
            "sources": ids.map { ["id": $0, "name": names[$0]!, "language": "en", "homeURL": "https://owned.invalid"] },
        ] as [String: Any]))
        let inspection = try JSONDecoder().decode(MangaExtensionInspection.self, from: JSONSerialization.data(withJSONObject: [
            "packageName": "eu.owned", "versionName": "1.0",
            "sources": ids.enumerated().map { index, id in
                ["index": index, "id": id, "name": names[id]!, "language": "en", "homeURL": "https://owned.invalid", "supportsLatest": true] as [String: Any]
            },
        ] as [String: Any]))
        let installation = try InstalledMangaExtension(descriptor: descriptor, inspection: inspection)
        func earlier(_ result: MangaSourceCheckRecord.Result, _ detail: String, origin: MangaFailureOrigin? = nil) -> MangaCatalogCheckEntry {
            MangaCatalogCheckEntry(name: "Earlier", language: "en", extensionName: "Owned", record: .init(
                result: result, stage: result == .read ? nil : "Popular list", detail: detail,
                extensionVersion: "1.0", checkedAt: Date(), origin: origin))
        }
        MangaCatalogCheckHistory(url: url, build: "193").save([
            "eu.owned/1": earlier(.read, "1 × 1"),
            "eu.owned/2": earlier(.failed, "Old gap", origin: .aniNext),
            "eu.owned/3": earlier(.read, "1 × 1"),
            "eu.owned/4": earlier(.verification, "The website asked for verification.", origin: .website),
        ])
        let current = MangaCatalogCheckHistory(url: url, build: "194", runtimeSince: 194)
        let check = MangaCatalogCheck(history: current)
        let plan: MangaCatalogCheck.Plan = [(descriptor, descriptor.sources)]
        let left = check.unchecked(plan)
        XCTAssertEqual(left.first?.1.map(\.id), ["2", "4", "5", "6"], "Earlier reads stay; the rest is checked again")
        XCTAssertEqual(check.keptRead(plan), 2)
        XCTAssertEqual(check.notRead(plan).first?.1.map(\.id), ["2", "4"])

        let store = OwnedSource()
        store.failOnce = ["2"]; store.verificationSources = ["4"]
        store.sourceErrors = ["5": MangaRuntimeIssue(kind: "runtimeGap", api: "java.lang.NoSuchMethodError", location: "Owned.parse"),
                              "6": MangaRuntimeIssue(kind: "httpStatus", status: 404)]
        await check.run(left, load: { _ in (installation, Data()) }, pause: .zero,
                        imageSize: { _ in CGSize(width: 1, height: 1) }, source: { _, _ in store })
        let two = try XCTUnwrap(check.entries["eu.owned/2"])
        XCTAssertEqual(two.record.result, .read)
        XCTAssertEqual(two.record.debug?.attempts, 2)
        XCTAssertEqual(two.record.debug?.firstTry?.hasPrefix("Popular list: "), true)
        XCTAssertEqual(two.record.debug?.series, "/a “A”")
        XCTAssertNotNil(two.record.debug?.milliseconds?["image"])
        XCTAssertEqual(two.previous?.detail, "Old gap")
        XCTAssertEqual(two.previousBuild, "193")
        XCTAssertEqual(two.build, "194")
        XCTAssertEqual(two.apk, "owned-v1.0.apk")
        XCTAssertEqual(check.entries["eu.owned/4"]?.record.result, .verification)
        // Verifying from the results opens the website with the key the
        // check's requests kept cookies under, then checks that source alone.
        let digest = SHA256.hash(data: Data()).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(check.verificationKeys, ["eu.owned/4"])
        let website = try XCTUnwrap(check.website(for: "eu.owned/4"))
        XCTAssertEqual(website.site, MangaWebsiteSite(key: digest + ":4", home: try XCTUnwrap(URL(string: "https://owned.invalid"))))
        XCTAssertEqual(website.source.extensionID, "eu.owned")
        XCTAssertEqual(website.source.sourceID, "4")
        XCTAssertEqual(MangaCatalogCheck.plan(for: "eu.owned/4", catalog: [descriptor])?.first?.1.map(\.id), ["4"])
        XCTAssertNil(MangaCatalogCheck.plan(for: "eu.owned/9", catalog: [descriptor]))
        XCTAssertEqual(MangaCatalogCheck.plan(for: ["eu.owned/4", "eu.owned/2", "eu.owned/4", "eu.owned/9"], catalog: [descriptor])
            .map { $0.1.map(\.id) }, [["4", "2"]], "Several sources again: one package, each source once")
        XCTAssertNil(MangaCatalogCheck(history: MangaCatalogCheckHistory(url: url.appendingPathExtension("none"))).website(for: "eu.owned/4"))
        XCTAssertEqual(store.browsed.filter { $0 == "5" }.count, 2, "A failure is checked once more")
        XCTAssertEqual(store.browsed.filter { $0 == "6" }.count, 1, "Not after the site refused")
        XCTAssertEqual(store.browsed.filter { $0 == "4" }.count, 1, "Not a verification request")
        XCTAssertEqual(check.entries["eu.owned/5"]?.record.debug?.attempts, 2)
        XCTAssertNil(check.entries["eu.owned/5"]?.record.debug?.firstTry, "The same failure both times")
        XCTAssertEqual(check.entries["eu.owned/1"]?.build, "193", "Kept, not checked again")
        XCTAssertTrue(check.unchecked(plan).isEmpty)

        let report = check.report(app: "AniNext")
        XCTAssertTrue(report.contains("To fix in AniNext: 1. Not AniNext's: website side 1, needs verification 1."), report)
        XCTAssertTrue(report.contains("2 of the sources that read did so on an earlier build and were not checked again."), report)
        XCTAssertTrue(report.contains("AniNext side (1)\n\(MangaFailureOrigin.aniNext.explanation)\n• Five (en, v1.0) — Popular list: "), report)
        XCTAssertTrue(report.contains("Now read (1)\n• Two (en) — was Popular list: Old gap (build 193)"), report)
        XCTAssertTrue(report.contains("Read on the second try (1)\n• Two (en) — first try: Popular list: "), report)
        XCTAssertTrue(report.contains("[AniNext side] Five (en) · eu.owned/5 · owned-v1.0.apk · build 194"), report)
        XCTAssertTrue(report.contains("  diagnostic: runtimeGap · java.lang.NoSuchMethodError · at Owned.parse"), report)
        XCTAssertTrue(report.contains("failed twice the same way"), report)
        // Website and source problems get one line each, without debug details.
        XCTAssertTrue(report.contains("Failed — Website side (1)\n• Six (en, v1.0) — Popular list: "), report)
        XCTAssertTrue(report.contains(" · httpStatus · HTTP 404"), report)
        XCTAssertFalse(report.contains("[Website side]"), report)
        XCTAssertTrue(report.contains("Needs website verification (1)\n• Four (en, v1.0) — Series details and chapters"), report)
        XCTAssertTrue(report.contains("\nRead (3)\n"), report)
        XCTAssertLessThan(try XCTUnwrap(report.range(of: "[AniNext side] Five")).lowerBound,
                          try XCTUnwrap(report.range(of: "Not AniNext's to fix")).lowerBound, "AniNext's side comes first")
        // Results open by group, and each source opens with its details.
        XCTAssertEqual(check.keys(in: .failed(.aniNext)), ["eu.owned/5"])
        XCTAssertEqual(check.keys(in: .failed(.website)), ["eu.owned/6"])
        XCTAssertEqual(check.keys(in: .verification), ["eu.owned/4"])
        XCTAssertEqual(check.keys(in: .read).count, 3)
        let details = check.details(for: "eu.owned/2")
        XCTAssertEqual(details.first, "[Read] Two (en) · eu.owned/2 · owned-v1.0.apk · build 194")
        XCTAssertTrue(details.contains("  search: “A”"), "\(details)")
        XCTAssertTrue(check.details(for: "eu.owned/9").isEmpty)
        // Checking only AniNext's side leaves website, source and verification results alone.
        XCTAssertEqual(check.aniNextSide(plan).first?.1.map(\.id), ["5"])
        // The next visit reads the same results back.
        XCTAssertEqual(MangaCatalogCheck(history: current).entries, check.entries)
    }

    func testVerificationGoesWebsiteByWebsiteWithOneSessionForSourcesOnTheSameSite() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        func asked(_ name: String, key: String?, home: String) -> MangaCatalogCheckEntry {
            MangaCatalogCheckEntry(name: name, language: "en", extensionName: "Owned", record: .init(
                result: .verification, stage: "Popular list", detail: "The website asked for verification.",
                extensionVersion: "1.0", checkedAt: Date(), origin: .website), sessionKey: key, homeURL: home)
        }
        MangaCatalogCheckHistory(url: url, build: "199").save([
            "eu.owned/1": asked("Alpha", key: "a:1", home: "https://www.shared.invalid"),
            "eu.other/2": asked("Beta", key: "b:2", home: "https://shared.invalid/manga"),
            "eu.owned/3": asked("Gamma", key: "a:3", home: "https://alone.invalid"),
            "eu.owned/4": asked("Delta", key: nil, home: "https://shared.invalid"),
        ])
        let check = MangaCatalogCheck(history: MangaCatalogCheckHistory(url: url, build: "199"))
        let sites = check.verificationSites
        XCTAssertEqual(sites.map(\.host), ["shared.invalid", "alone.invalid"], "One stop per website, in name order")
        XCTAssertEqual(sites.first?.keys, ["eu.owned/1", "eu.other/2"], "Without a session key a source is checked again first")
        XCTAssertEqual(sites.first?.site.key, "a:1")
        XCTAssertEqual(sites.first?.site.sharing, ["b:2"], "The session goes to every source on the website")
        XCTAssertEqual(sites.last?.site.sharing, [])
        XCTAssertTrue(check.queued.isEmpty)
    }

    func testRequestTrailHidesSecretQueryValuesAndKeepsTheLastLines() {
        XCTAssertEqual(MangaRequestTrail.address("https://user:pw@site.invalid/api/list?page=2&token=abc&apiKey=xyz#top"),
                       "https://site.invalid/api/list?page=2&token=hidden&apiKey=hidden")
        XCTAssertEqual(MangaRequestTrail.address("/manga/one"), "/manga/one")
        let trail = MangaRequestTrail()
        for index in 0..<20 { trail.add("line \(index)") }
        XCTAssertEqual(trail.lines(from: 15), ["line 15", "line 16", "line 17", "line 18", "line 19"])
        XCTAssertEqual(trail.lines(from: 2, last: 3), ["… 15 earlier requests", "line 17", "line 18", "line 19"])
        XCTAssertEqual(MangaRequestTrail.title(Data("<html><head><title>\n Just a moment...\n</title>".utf8), type: "text/html"), "Just a moment...")
        XCTAssertNil(MangaRequestTrail.title(Data("{\"title\":\"x\"}".utf8), type: "application/json"))
        XCTAssertEqual(MangaRequestTrail.reason(URLError(.timedOut)), "URLError -1001")
        XCTAssertEqual(MangaRequestTrail.reason(MangaExtensionError.timeLimit), "MangaExtensionError.timeLimit")
    }

    func testPassesEveryStepReadingTheOldestChapterAndItsFirstPage() async {
        let store = OwnedSource()
        let check = MangaSourceCheck()
        await check.run(source, using: store, imageSize: { _ in CGSize(width: 800, height: 1200) })
        XCTAssertTrue(check.allPassed)
        XCTAssertEqual(check.outcome(.catalog), .passed("2 titles"))
        XCTAssertEqual(check.outcome(.series), .passed("“A”, 2 chapters"))
        XCTAssertEqual(check.outcome(.pages), .passed("“Chapter 1”, 2 pages"))
        XCTAssertEqual(check.outcome(.image), .passed("800 × 1200"))
        XCTAssertEqual(check.outcome(.search), .passed("1 result"))
        XCTAssertEqual(store.searched, ["A"], "A word from the series it read")
        XCTAssertEqual(check.debug.search, "A")
        XCTAssertEqual(store.pagesRequested, ["/a/1"], "The oldest chapter is read")
        XCTAssertEqual(store.imagesRequested, [0], "The first page by index is downloaded")
        XCTAssertFalse(check.running)
        XCTAssertEqual(check.debug.series, "/a “A”")
        XCTAssertEqual(check.debug.chapter, "/a/1 “Chapter 1”")
        XCTAssertEqual(check.debug.image, "https://owned.invalid/0")
        XCTAssertEqual(Set(check.debug.milliseconds?.keys.map { $0 } ?? []), ["catalog", "series", "pages", "image", "search"])
    }

    func testSearchErrorsFailTheCheckButNoResultsDoNot() async {
        let store = OwnedSource()
        store.searchError = MangaRuntimeIssue(kind: "runtimeGap", api: "java.lang.ClassCastException")
        let check = MangaSourceCheck()
        await check.run(source, using: store, imageSize: { _ in CGSize(width: 1, height: 1) })
        XCTAssertEqual(check.outcome(.image), .passed("1 × 1"))
        guard case .failed = check.outcome(.search) else { return XCTFail("\(check.outcome(.search))") }
        XCTAssertEqual(check.origin, .aniNext)
        let record = check.record(extensionVersion: "1.0")
        XCTAssertEqual(record?.result, .failed)
        XCTAssertEqual(record?.stage, MangaSourceCheck.Stage.search.title)

        let quiet = OwnedSource()
        quiet.searchFinds = false
        await check.run(source, using: quiet, imageSize: { _ in CGSize(width: 1, height: 1) })
        XCTAssertEqual(check.outcome(.search), .passed("No results for “A”"))
        XCTAssertTrue(check.allPassed)

        // An extension that has no text search reads all the same.
        for refusal in [MangaRuntimeIssue(kind: "notOffered", api: "java.lang.UnsupportedOperationException", location: "i0.getSearchManga"),
                        MangaRuntimeIssue(kind: "sourceError", api: "java.lang.Exception", message: "Search not available for this source"),
                        MangaRuntimeIssue(kind: "sourceError", api: "java.lang.Exception", message: "No search")] {
            let webcomic = OwnedSource()
            webcomic.searchError = refusal
            await check.run(source, using: webcomic, imageSize: { _ in CGSize(width: 1, height: 1) })
            XCTAssertEqual(check.outcome(.search), .passed("The source doesn’t offer search"), "\(refusal)")
            XCTAssertTrue(check.allPassed)
        }
        let said = OwnedSource()
        said.searchError = MangaRuntimeIssue(kind: "sourceError", api: "java.lang.Exception", message: "Log in to search")
        await check.run(source, using: said, imageSize: { _ in CGSize(width: 1, height: 1) })
        guard case .failed = check.outcome(.search) else { return XCTFail("\(check.outcome(.search))") }
        XCTAssertEqual(check.origin, .source)
        XCTAssertEqual(MangaSourceCheck.searchQuery("Solo Leveling: Ragnarok"), "Solo")
        XCTAssertEqual(MangaSourceCheck.searchQuery("A Returner's Magic"), "Returner")
        XCTAssertEqual(MangaSourceCheck.searchQuery("鬼滅の刃"), "鬼滅の刃")
    }

    func testTriesTheNextTitleWhenOneHasNoChapters() async {
        let store = OwnedSource()
        store.chapters["/a"] = []
        let check = MangaSourceCheck()
        await check.run(source, using: store, imageSize: { _ in CGSize(width: 1, height: 1) })
        XCTAssertEqual(store.booksRequested, ["/a", "/b"])
        XCTAssertEqual(check.outcome(.series), .passed("“B”, 2 chapters"))
        XCTAssertTrue(check.allPassed)
    }

    func testVerificationStopsTheCheckAndSkipsLaterSteps() async {
        let store = OwnedSource()
        store.bookError = MangaExtensionError.websiteVerification
        let check = MangaSourceCheck()
        await check.run(source, using: store, imageSize: { _ in nil })
        XCTAssertEqual(check.outcome(.catalog), .passed("2 titles"))
        XCTAssertEqual(check.outcome(.series), .verification)
        XCTAssertEqual(check.outcome(.pages), .skipped)
        XCTAssertEqual(check.outcome(.image), .skipped)
        XCTAssertTrue(check.needsVerification)
        XCTAssertTrue(store.pagesRequested.isEmpty)
    }

    func testReportsAnEmptyCatalogAndAnUnreadableImage() async {
        let empty = OwnedSource(); empty.titles = []
        let check = MangaSourceCheck()
        await check.run(source, using: empty, imageSize: { _ in nil })
        guard case .failed = check.outcome(.catalog) else { return XCTFail("\(check.outcome(.catalog))") }
        XCTAssertEqual(check.outcome(.series), .skipped)
        await check.run(source, using: OwnedSource(), imageSize: { _ in nil })
        guard case .failed = check.outcome(.image) else { return XCTFail("\(check.outcome(.image))") }
        XCTAssertFalse(check.allPassed)
    }

    // MARK: Checking many sources

    private func owned(_ id: String, _ name: String) -> MangaSourceReference {
        MangaSourceReference(extensionID: "owned", sourceID: id, name: name, language: "en", homeURL: "https://owned.invalid")
    }
    private func history() -> MangaSourceCheckHistory {
        let suite = "source-check-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return MangaSourceCheckHistory(defaults: defaults)
    }

    func testBatchChecksEachSourceInTurnKeepsTheResultsAndReportsFailuresFirst() async {
        let (one, two, three, four) = (owned("1", "One"), owned("2", "Two"), owned("3", "Three"), owned("4", "Four"))
        let store = OwnedSource()
        store.emptySources = ["2"]; store.verificationSources = ["3"]
        let saved = history()
        let batch = MangaSourceBatchCheck(history: saved)
        await batch.run([one, two, three], using: store, extensionVersion: { _ in "1.4.2" }, pause: .zero,
                        imageSize: { _ in CGSize(width: 800, height: 1200) })
        XCTAssertFalse(batch.running)
        XCTAssertNil(batch.current)
        XCTAssertEqual(batch.checked, 3)
        XCTAssertEqual(batch.records[one.id]?.result, .read)
        XCTAssertEqual(batch.records[one.id]?.detail, "800 × 1200")
        XCTAssertEqual(batch.records[two.id]?.result, .failed)
        XCTAssertEqual(batch.records[two.id]?.stage, "Popular list")
        XCTAssertEqual(batch.records[three.id]?.result, .verification)
        XCTAssertEqual(batch.records[three.id]?.stage, "Series details and chapters")
        XCTAssertEqual(batch.records[three.id]?.extensionVersion, "1.4.2")
        XCTAssertEqual(batch.counts([one, two, three, four]), .init(read: 1, failed: 1, verification: 1, unchecked: 1))
        // Kept on the device for the next visit.
        XCTAssertEqual(MangaSourceBatchCheck(history: saved).records, batch.records)

        let report = MangaSourceBatchCheck.report([one, two, three, four], records: batch.records, app: "AniNext 1.0 (1)")
        let lines = report.components(separatedBy: "\n")
        XCTAssertTrue(lines[0].hasPrefix("AniNext 1.0 (1) · source check · "))
        XCTAssertEqual(lines[1], "1 of 3 checked sources read a chapter end to end.")
        XCTAssertEqual(batch.records[two.id]?.origin, .source, "An empty list comes from what the site sent")
        XCTAssertEqual(batch.records[three.id]?.origin, .website)
        XCTAssertTrue(report.contains("Failed — Source side (1)\n\(MangaFailureOrigin.source.explanation)\n• Two (en, v1.4.2) — Popular list: The source listed no titles."), report)
        XCTAssertTrue(report.contains("Needs website verification (1)\n• Three (en, v1.4.2) — Series details and chapters"), report)
        XCTAssertTrue(report.contains("Read (1)\n• One (en, v1.4.2)"), report)
        XCTAssertTrue(report.contains("Not checked (1)\n• Four (en)"), report)
        let order = ["Failed — ", "Needs website verification", "Read (1)", "Not checked"].map { report.range(of: $0)!.lowerBound }
        XCTAssertEqual(order, order.sorted())

        batch.forget([two])
        XCTAssertNil(batch.records[two.id])
        XCTAssertNil(MangaSourceBatchCheck(history: saved).records[two.id])
    }

    func testStoppingABatchKeepsFinishedSourcesAndChecksNoMore() async {
        let (one, two) = (owned("1", "One"), owned("2", "Two"))
        let store = OwnedSource()
        let batch = MangaSourceBatchCheck(history: history())
        let run = Task {
            await batch.run([one, two], using: store, extensionVersion: { _ in nil }, pause: .seconds(30),
                            imageSize: { _ in CGSize(width: 1, height: 1) })
        }
        for _ in 0..<10_000 where batch.checked < 1 { await Task.yield() }
        XCTAssertEqual(batch.checked, 1)
        run.cancel(); await run.value
        XCTAssertFalse(batch.running)
        XCTAssertEqual(batch.records[one.id]?.result, .read)
        XCTAssertNil(batch.records[two.id])
        XCTAssertEqual(store.booksRequested, ["/a"], "The second source was never asked")
    }

    func testFailuresAreGroupedByWhoCanFixThem() async {
        let (gap, site, parse, offline) = (owned("1", "Gap"), owned("2", "Site"), owned("3", "Parse"), owned("4", "Offline"))
        let store = OwnedSource()
        store.sourceErrors = [
            "1": MangaRuntimeIssue(kind: "runtimeGap", api: "java.lang.NoSuchMethodError"),
            "2": MangaRuntimeIssue(kind: "httpStatus", status: 503),
            "3": MangaRuntimeIssue(kind: "sourceError", api: "java.lang.NullPointerException"),
            "4": URLError(.notConnectedToInternet),
        ]
        let batch = MangaSourceBatchCheck(history: history())
        await batch.run([gap, site, parse, offline], using: store, extensionVersion: { _ in nil }, pause: .zero,
                        imageSize: { _ in CGSize(width: 1, height: 1) })
        XCTAssertEqual(batch.records[gap.id]?.origin, .aniNext)
        XCTAssertEqual(batch.records[site.id]?.origin, .website)
        XCTAssertEqual(batch.records[site.id]?.detail.contains("HTTP 503"), true)
        XCTAssertEqual(batch.records[parse.id]?.origin, .source)
        XCTAssertEqual(batch.records[parse.id]?.detail.contains("NullPointerException"), true)
        XCTAssertEqual(batch.records[offline.id]?.origin, .connection)
        XCTAssertEqual(batch.records[gap.id]?.debug?.kind, "runtimeGap")
        XCTAssertEqual(batch.records[gap.id]?.debug?.api, "java.lang.NoSuchMethodError")
        XCTAssertEqual(batch.records[site.id]?.debug?.status, 503)
        XCTAssertEqual(batch.records[offline.id]?.debug?.kind, "URLError -1009")
        XCTAssertEqual(batch.failures([gap, site, parse, offline]).map(\.0), [.aniNext, .website, .source, .connection])
        let report = MangaSourceBatchCheck.report([gap, site, parse, offline], records: batch.records, app: "AniNext")
        let order = ["Failed — AniNext side", "Failed — Website side", "Failed — Source side", "Failed — Your connection"]
            .map { report.range(of: $0)!.lowerBound }
        XCTAssertEqual(order, order.sorted(), report)
    }

    func testASingleCheckRecordsWhereItStopped() async {
        let store = OwnedSource()
        store.bookError = MangaExtensionError.websiteVerification
        let check = MangaSourceCheck()
        XCTAssertNil(check.record(extensionVersion: nil), "Nothing to record before a run")
        await check.run(source, using: store, imageSize: { _ in nil })
        let record = check.record(extensionVersion: "2.0")
        XCTAssertEqual(record?.result, .verification)
        XCTAssertEqual(record?.stage, MangaSourceCheck.Stage.series.title)
        XCTAssertEqual(record?.extensionVersion, "2.0")
    }
}

@MainActor
private final class OwnedSource: MangaSourceChecking {
    var titles = [SourceManga(url: "/a", title: "A"), SourceManga(url: "/b", title: "B")]
    var chapters: [String: [SourceMangaChapter]] = [:]
    var bookError: Error?
    /// Sources that list nothing, and sources whose website asks for verification.
    var emptySources: Set<String> = [], verificationSources: Set<String> = []
    /// Errors a source's popular list throws, by source; sources whose
    /// popular list fails only the first time.
    var sourceErrors: [String: Error] = [:], failOnce: Set<String> = []
    var booksRequested: [String] = [], pagesRequested: [String] = [], imagesRequested: [Int] = []
    /// Sources whose popular list was asked for, in order.
    var browsed: [String] = []
    /// What the check searched for; what a search throws; whether it finds titles.
    var searched: [String] = [], searchError: Error?, searchFinds = true
    func browse(extensionID: String, sourceID: String, mode: String, query: String, page: Int, filters: [MangaSourceFilter]) async throws -> SourceMangaPage {
        if mode == "search" {
            searched.append(query)
            if let searchError { throw searchError }
            return SourceMangaPage(mangas: searchFinds ? titles.filter { $0.title.contains(query) } : [], hasNext: false)
        }
        XCTAssertEqual(mode, "popular")
        browsed.append(sourceID)
        if failOnce.remove(sourceID) != nil { throw MangaRuntimeIssue(kind: "runtimeGap", api: "java.lang.NoSuchMethodError") }
        if let error = sourceErrors[sourceID] { throw error }
        return SourceMangaPage(mangas: emptySources.contains(sourceID) ? [] : titles, hasNext: false)
    }
    func book(_ title: MangaTitleReference) async throws -> MangaBook {
        booksRequested.append(title.manga.url)
        if let bookError { throw bookError }
        if verificationSources.contains(title.source.sourceID) { throw MangaExtensionError.websiteVerification }
        let list = chapters[title.manga.url] ?? [2, 1].map {
            SourceMangaChapter(url: title.manga.url + "/\($0)", name: "Chapter \($0)", uploadedAt: 0, scanlator: "", chapterNumber: Double($0))
        }
        return MangaBook(manga: title.manga, chapters: list)
    }
    func pages(_ source: MangaSourceReference, chapter: SourceMangaChapter) async throws -> [SourceMangaImage] {
        pagesRequested.append(chapter.url)
        return [SourceMangaImage(index: 1, imageURL: "https://owned.invalid/1"), SourceMangaImage(index: 0, imageURL: "https://owned.invalid/0")]
    }
    func imageData(_ source: MangaSourceReference, image: SourceMangaImage) async throws -> Data {
        imagesRequested.append(image.index)
        return Data([1, 2, 3])
    }
}
