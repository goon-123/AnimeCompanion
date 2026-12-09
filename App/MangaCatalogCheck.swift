import SwiftUI
import UIKit
import CryptoKit
import AnimeCore

/// A catalog package held only in memory: the reader's own runtime calls,
/// with default source settings and nothing saved.
@MainActor
final class MangaTemporarySource: MangaSourceChecking {
    let installation: InstalledMangaExtension
    let apk: Data
    init(installation: InstalledMangaExtension, apk: Data) { self.installation = installation; self.apk = apk }
    private var modern: Bool { installation.descriptor.modernAPI }
    private func runtimeSource(_ id: String) throws -> MangaRuntimeSource {
        guard let source = installation.sources.first(where: { $0.id == id }) else { throw MangaExtensionError.sourceUnavailable }
        return source
    }
    func browse(extensionID: String, sourceID: String, mode: String, query: String, page: Int, filters: [MangaSourceFilter]) async throws -> SourceMangaPage {
        try await MangaRuntime.browse(apk, source: runtimeSource(sourceID), modern: modern, mode: mode, query: query, page: page, filters: filters)
    }
    func book(_ title: MangaTitleReference) async throws -> MangaBook {
        try await MangaRuntime.book(apk, source: runtimeSource(title.source.sourceID), modern: modern, manga: title.manga)
    }
    func pages(_ source: MangaSourceReference, chapter: SourceMangaChapter) async throws -> [SourceMangaImage] {
        try await MangaRuntime.pages(apk, source: runtimeSource(source.sourceID), modern: modern, chapter: chapter)
    }
    func imageData(_ source: MangaSourceReference, image: SourceMangaImage) async throws -> Data {
        try await MangaRuntime.image(apk, source: runtimeSource(source.sourceID), modern: modern, image: image)
    }
}

/// One catalog source's last check, with what the report needs to name it.
struct MangaCatalogCheckEntry: Codable, Equatable, Sendable {
    var name: String
    var language: String
    var extensionName: String
    var record: MangaSourceCheckRecord
    /// The app build that made `record`; nil in files saved before 0.62.39,
    /// whose builds are the file's.
    var build: String?
    /// The package file checked, so the same file can be fetched again.
    var apk: String?
    /// The result before this one, from an earlier build, for the report's
    /// changes; kept without its debug part.
    var previous: MangaSourceCheckRecord?
    var previousBuild: String?
    /// The key the checked package's requests keep cookies under, and the
    /// source's front page: what verifying the website needs. Nil for a
    /// package that did not load and in files saved before 0.62.40.
    var sessionKey: String?
    var homeURL: String?
}

/// Catalog check results, in one file in Application Support so a long run
/// can stop and pick up where it left off. Results from earlier builds are
/// kept: a source that read stays counted as working, and the rest are
/// checked again once the runtime changes.
struct MangaCatalogCheckHistory {
    var url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("manga-catalog-check.json")
    var build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "development"
    /// The first build whose runtime and check behave like this one. Raise
    /// it whenever the runtime or the check changes: failures and
    /// verification requests from before it are checked again.
    var runtimeSince = 195

    private struct Snapshot: Codable {
        let build: String
        let entries: [String: MangaCatalogCheckEntry]
    }

    func load() -> [String: MangaCatalogCheckEntry] {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return [:] }
        return snapshot.entries.mapValues { entry in
            var entry = entry
            if entry.build == nil { entry.build = snapshot.build }
            return entry
        }
    }
    /// Whether a result was made with this build's runtime.
    func isCurrent(_ entry: MangaCatalogCheckEntry) -> Bool { entry.build.map(sameRuntime) ?? false }
    private func sameRuntime(_ saved: String) -> Bool {
        if saved == build { return true }
        guard let saved = Int(saved), let current = Int(build) else { return false }
        return (runtimeSince...max(runtimeSince, current)).contains(saved)
    }
    func save(_ entries: [String: MangaCatalogCheckEntry]) {
        guard let data = try? JSONEncoder().encode(Snapshot(build: build, entries: entries)) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func clear() { try? FileManager.default.removeItem(at: url) }
}

/// Checks catalog sources without installing them: each package is
/// downloaded and verified like an installation, kept in memory while its
/// sources are checked one at a time, then dropped.
@MainActor
final class MangaCatalogCheck: ObservableObject {
    nonisolated static let pause: Duration = .milliseconds(1500)
    static let packageStage = "Package download and inspection"

    @Published private(set) var entries: [String: MangaCatalogCheckEntry] = [:]
    @Published private(set) var running = false
    @Published private(set) var status = ""
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    /// Why the last run stopped early, when it was not the reader's choice.
    @Published private(set) var notice: String?
    private var task: Task<Void, Never>?
    private let history: MangaCatalogCheckHistory

    init(history: MangaCatalogCheckHistory = .init()) {
        self.history = history
        entries = history.load()
    }

    static func key(_ package: String, _ source: String) -> String { package + "/" + source }

    /// A package that could not be downloaded says nothing about its sources,
    /// so Continue tries it again; every other result stands for its version.
    static func isFinal(_ record: MangaSourceCheckRecord) -> Bool {
        !(record.result == .failed && record.stage == packageStage && record.origin == .website)
    }

    /// The sources a run covers: the language filter applies to each source.
    static func plan(_ catalog: [MangaExtensionDescriptor], language: String, includeAdult: Bool) -> [(MangaExtensionDescriptor, [MangaSourceDescriptor])] {
        catalog.filter { includeAdult || !$0.adult }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .compactMap { entry in
                let sources = entry.sources.filter { MangaLanguages.matches($0.language, filter: language) }
                return sources.isEmpty ? nil : (entry, sources)
            }
    }
    typealias Plan = [(MangaExtensionDescriptor, [MangaSourceDescriptor])]
    private func filtered(_ plan: Plan, _ keep: (MangaExtensionDescriptor, MangaCatalogCheckEntry?) -> Bool) -> Plan {
        plan.compactMap { entry, sources in
            let left = sources.filter { keep(entry, entries[Self.key(entry.id, $0.id)]) }
            return left.isEmpty ? nil : (entry, left)
        }
    }
    /// What Continue checks: sources never checked, with a new extension
    /// version or a package that could not be downloaded, and those that
    /// did not read with an earlier runtime. A source that read stays
    /// counted as working until its extension changes or "Check all again".
    func unchecked(_ plan: Plan) -> Plan {
        filtered(plan) { descriptor, entry in
            guard let entry else { return true }
            if entry.record.extensionVersion != descriptor.versionName || !Self.isFinal(entry.record) { return true }
            return entry.record.result != .read && !history.isCurrent(entry)
        }
    }
    /// Sources whose last result for this extension version did not read.
    func notRead(_ plan: Plan) -> Plan {
        filtered(plan) { descriptor, entry in
            guard let entry else { return false }
            return entry.record.result != .read && entry.record.extensionVersion == descriptor.versionName
        }
    }
    /// Sources that read with an earlier runtime and are not checked again.
    func keptRead(_ plan: Plan) -> Int {
        filtered(plan) { descriptor, entry in
            guard let entry else { return false }
            return entry.record.result == .read && entry.record.extensionVersion == descriptor.versionName && !history.isCurrent(entry)
        }.reduce(0) { $0 + $1.1.count }
    }

    /// A failure is checked once more, so a passing hiccup (a slow answer,
    /// a dropped connection) is told apart from one that repeats. Not after
    /// an HTTP 4xx answer, where the site refused and asking again at once
    /// would be rude, nor for a package that did not download.
    static func retries(_ record: MangaSourceCheckRecord) -> Bool {
        guard record.result == .failed, record.stage != packageStage else { return false }
        if let status = record.debug?.status, (400..<500).contains(status) { return false }
        return true
    }
    /// The second try's result, noting the first when it ended differently.
    static func merge(first: MangaSourceCheckRecord, second: MangaSourceCheckRecord) -> MangaSourceCheckRecord {
        var result = second
        var debug = second.debug ?? MangaCheckDebug()
        debug.attempts = 2
        if first.result != second.result || first.stage != second.stage || first.detail != second.detail {
            debug.firstTry = "\(first.stage ?? "Check"): \(first.detail)"
        }
        result.debug = debug
        return result
    }

    func start(_ plan: [(MangaExtensionDescriptor, [MangaSourceDescriptor])], store: MangaExtensionStore) {
        guard !running else { return }
        task = Task { await run(plan, load: { try await store.temporaryPackage($0) }) }
    }
    func stop() { task?.cancel() }

    func run(_ plan: [(MangaExtensionDescriptor, [MangaSourceDescriptor])],
             load: (MangaExtensionDescriptor) async throws -> (InstalledMangaExtension, Data),
             pause: Duration = MangaCatalogCheck.pause,
             imageSize: (Data) -> CGSize? = { UIImage(data: $0)?.size },
             source: ((InstalledMangaExtension, Data) -> any MangaSourceChecking)? = nil) async {
        guard !running else { return }
        running = true; notice = nil; done = 0; total = plan.reduce(0) { $0 + $1.1.count }
        // A long run keeps the screen on; it pauses if the app leaves the screen.
        UIApplication.shared.isIdleTimerDisabled = true
        defer { running = false; status = ""; UIApplication.shared.isIdleTimerDisabled = false; history.save(entries) }
        var first = true
        for (entry, sources) in plan {
            if Task.isCancelled { return }
            status = "Downloading \(entry.name) v\(entry.versionName)"
            let package: (InstalledMangaExtension, Data)
            do {
                guard entry.supportsRuntime else { throw MangaExtensionError.unsupportedAPI }
                package = try await load(entry)
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                // GitHub's hourly limit would fail every package that follows:
                // stop, keep the results, and let Continue resume later.
                if let limit = error as? MangaRepositoryLimit {
                    notice = (limit.errorDescription ?? "") + " Results so far are kept; tap Continue then."
                    return
                }
                // A package the repository serves wrong is the repository's; one
                // that downloads but will not load is AniNext's.
                let repository: [MangaExtensionError] = [.checksumMismatch, .checksumUnavailable, .packageMismatch, .invalidChecksums]
                let origin: MangaFailureOrigin = (error as? MangaExtensionError).map { repository.contains($0) } == true ? .website
                    : MangaFailureOrigin.of(error) == .unknown ? .aniNext : MangaFailureOrigin.of(error)
                for source in sources {
                    record(entry, source.id, name: source.name, language: source.language, MangaSourceCheckRecord(
                        result: .failed, stage: Self.packageStage, detail: error.localizedDescription,
                        extensionVersion: entry.versionName, checkedAt: Date(), origin: origin))
                }
                done += sources.count
                continue
            }
            let (installation, apk) = package
            // The runtime keys a source's cookies by its package's digest.
            let digest = SHA256.hash(data: apk).map { String(format: "%02x", $0) }.joined()
            let temporary: any MangaSourceChecking = source?(installation, apk) ?? MangaTemporarySource(installation: installation, apk: apk)
            for wanted in sources {
                if !first {
                    do { try await Task.sleep(for: pause) } catch { return }
                }
                first = false
                guard let runtime = installation.sources.first(where: { $0.id == wanted.id }) else {
                    record(entry, wanted.id, name: wanted.name, language: wanted.language, MangaSourceCheckRecord(
                        result: .failed, stage: Self.packageStage, detail: "The package does not contain this source.",
                        extensionVersion: entry.versionName, checkedAt: Date(), origin: .source))
                    done += 1; continue
                }
                status = "Checking \(runtime.name) (\(runtime.language))"
                let reference = MangaSourceReference(installation: installation, source: runtime)
                guard var result = await checkOnce(reference, using: temporary, version: entry.versionName, imageSize: imageSize) else { return }
                if Self.retries(result) {
                    status = "Checking \(runtime.name) (\(runtime.language)) again"
                    do { try await Task.sleep(for: pause) } catch { return }
                    guard let second = await checkOnce(reference, using: temporary, version: entry.versionName, imageSize: imageSize) else { return }
                    result = Self.merge(first: result, second: second)
                }
                record(entry, wanted.id, name: runtime.name, language: runtime.language, result,
                       site: (MangaRuntime.sessionKey(apkSHA256: digest, sourceID: runtime.id), reference.homeURL))
                done += 1
            }
            // Saved per package so a stopped run resumes after the last one.
            history.save(entries)
        }
    }

    /// One check, unattended: a source's own site check is refused as a
    /// website check, and no source stays loaded after its check.
    private func checkOnce(_ reference: MangaSourceReference, using temporary: any MangaSourceChecking, version: String,
                           imageSize: (Data) -> CGSize?) async -> MangaSourceCheckRecord? {
        let check = MangaSourceCheck()
        await MangaRuntime.$attended.withValue(false) {
            await check.run(reference, using: temporary, imageSize: imageSize)
        }
        return check.record(extensionVersion: version)
    }

    private func record(_ entry: MangaExtensionDescriptor, _ sourceID: String, name: String, language: String, _ record: MangaSourceCheckRecord,
                        site: (key: String, home: String)? = nil) {
        let key = Self.key(entry.id, sourceID)
        let old = entries[key]
        // What it did before, for the report's changes: a check again on the
        // same build keeps the comparison with the build before.
        var previous = old?.record, previousBuild = old?.build
        if let old, old.build == history.build { previous = old.previous; previousBuild = old.previousBuild }
        previous?.debug = nil
        entries[key] = MangaCatalogCheckEntry(name: name, language: language, extensionName: entry.name, record: record,
                                              build: history.build, apk: entry.apkURL.lastPathComponent,
                                              previous: previous, previousBuild: previousBuild,
                                              sessionKey: site?.key, homeURL: site?.home)
    }

    /// Sources whose website asked for a check, by name.
    var verificationKeys: [String] {
        entries.filter { $0.value.record.result == .verification }.keys.sorted {
            let a = entries[$0]!, b = entries[$1]!
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.language < b.language : order == .orderedAscending
        }
    }
    /// The run that checks one source again, from the current catalog.
    static func plan(for key: String, catalog: [MangaExtensionDescriptor]) -> Plan? {
        guard let slash = key.lastIndex(of: "/") else { return nil }
        let package = String(key[..<slash]), sourceID = String(key[key.index(after: slash)...])
        guard let entry = catalog.first(where: { $0.id == package }),
              let source = entry.sources.first(where: { $0.id == sourceID }) else { return nil }
        return [(entry, [source])]
    }
    /// What the website session needs to verify a source in the check, when
    /// the check recorded it.
    func website(for key: String) -> (source: MangaSourceReference, site: MangaWebsiteSite)? {
        guard let entry = entries[key], let sessionKey = entry.sessionKey, let value = entry.homeURL,
              let home = URL(string: value), let slash = key.lastIndex(of: "/") else { return nil }
        let source = MangaSourceReference(extensionID: String(key[..<slash]), sourceID: String(key[key.index(after: slash)...]),
                                          name: entry.name, language: entry.language, homeURL: value)
        return (source, MangaWebsiteSite(key: sessionKey, home: home))
    }

    func clear() { history.clear(); entries = [:] }

    func report(app: String) -> String {
        let keys = entries.keys.sorted {
            let a = entries[$0]!, b = entries[$1]!
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.language < b.language : order == .orderedAscending
        }
        let subjects = keys.map { MangaSourceBatchCheck.Subject(id: $0, name: entries[$0]!.name, language: entries[$0]!.language) }
        var lines = MangaSourceBatchCheck.report(subjects: subjects, records: entries.mapValues(\.record), app: app, title: "catalog check")
            .components(separatedBy: "\n")
        let kept = entries.values.filter { $0.record.result == .read && !history.isCurrent($0) }.count
        if kept > 0 {
            lines.insert("\(kept) of the sources that read did so on an earlier build and were not checked again.", at: min(2, lines.count))
        }
        lines += changes(keys) + secondTries(keys) + slowest(keys) + debugDetails(keys)
        return lines.joined(separator: "\n")
    }

    private func line(_ key: String) -> String {
        guard let entry = entries[key] else { return key }
        return "\(entry.name) (\(entry.language))"
    }
    private static func describe(_ record: MangaSourceCheckRecord) -> String {
        switch record.result {
        case .read: "read"
        case .verification: "needs verification at \(record.stage ?? "Check")"
        case .failed: "\(record.stage ?? "Check"): \(record.detail)"
        }
    }

    /// What changed since each source's result on an earlier build.
    private func changes(_ keys: [String]) -> [String] {
        var now: [String] = [], stopped: [String] = [], different: [String] = []
        for key in keys {
            guard let entry = entries[key], history.isCurrent(entry), let before = entry.previous else { continue }
            let was = "build \(entry.previousBuild ?? "?")"
            let after = entry.record
            if after.result == .read, before.result != .read {
                now.append("• \(line(key)) — was \(Self.describe(before)) (\(was))")
            } else if after.result != .read, before.result == .read {
                stopped.append("• \(line(key)) — \(Self.describe(after)); read on \(was)")
            } else if after.result != .read, Self.describe(after) != Self.describe(before) {
                different.append("• \(line(key)) — now \(Self.describe(after)); was \(Self.describe(before)) (\(was))")
            }
        }
        guard !(now.isEmpty && stopped.isEmpty && different.isEmpty) else { return [] }
        var lines = ["", "Changes since the previous check"]
        if !now.isEmpty { lines += ["Now read (\(now.count))"] + now }
        if !stopped.isEmpty { lines += ["Stopped reading (\(stopped.count))"] + stopped }
        if !different.isEmpty { lines += ["Still failing, differently (\(different.count))"] + different }
        return lines
    }

    /// Sources that failed once and read when checked again: often slow or
    /// unsteady websites, sometimes something AniNext gets wrong only now and then.
    private func secondTries(_ keys: [String]) -> [String] {
        let flaky = keys.filter { entries[$0]?.record.result == .read && entries[$0]?.record.debug?.attempts == 2 }
        guard !flaky.isEmpty else { return [] }
        return ["", "Read on the second try (\(flaky.count))"] + flaky.map { key in
            "• \(line(key)) — first try: \(entries[key]?.record.debug?.firstTry ?? "failed")"
        }
    }

    /// The ten sources that took longest to read.
    private func slowest(_ keys: [String]) -> [String] {
        let timed: [(String, Int)] = keys.compactMap { key -> (String, Int)? in
            guard let record = entries[key]?.record, record.result == .read, let times = record.debug?.milliseconds else { return nil }
            return (key, times.values.reduce(0, +))
        }.sorted { $0.1 > $1.1 }
        guard let first = timed.first, first.1 >= 10_000 else { return [] }
        return ["", "Slowest sources that read"] + timed.prefix(10).filter { $0.1 >= 10_000 }.map { item -> String in
            let (key, total) = item
            let steps = MangaSourceCheck.Stage.allCases.compactMap { stage in
                entries[key]?.record.debug?.milliseconds?[stage.rawValue].map { "\(stage.title) \(Self.seconds($0))" }
            }
            return "• \(line(key)) — \(Self.seconds(total)): " + steps.joined(separator: ", ")
        }
    }
    private static func seconds(_ milliseconds: Int) -> String {
        String(format: "%.1f s", Double(milliseconds) / 1000)
    }

    /// For each failure and verification request, everything needed to
    /// reproduce it: package, file, inputs, timings, the runtime's own
    /// diagnostic and the failing step's requests.
    private func debugDetails(_ keys: [String]) -> [String] {
        // AniNext's own failures first, then the other groups, then
        // verification requests; by name within each.
        let origins = MangaFailureOrigin.allCases
        func group(_ key: String) -> Int {
            guard let record = entries[key]?.record else { return origins.count + 1 }
            return record.result == .verification ? origins.count : origins.firstIndex(of: record.origin ?? .unknown) ?? 0
        }
        let position = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, $0) })
        let wanted = keys.filter { key in entries[key].map { $0.record.result != .read } ?? false }.sorted { a, b in
            group(a) != group(b) ? group(a) < group(b) : position[a, default: 0] < position[b, default: 0]
        }
        guard !wanted.isEmpty else { return [] }
        var lines = ["", "Debug details (for fixing AniNext; query values that look secret are hidden)",
                     "Device: \(UIDevice.current.model), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"]
        for key in wanted {
            guard let entry = entries[key] else { continue }
            let record = entry.record, debug = record.debug
            let heading = record.result == .verification ? "Needs verification" : (record.origin ?? .unknown).title
            lines.append("")
            let file = entry.apk ?? "v" + (record.extensionVersion ?? "?")
            lines.append("[\(heading)] \(entry.name) (\(entry.language)) · \(key) · \(file) · build \(entry.build ?? "?")")
            var step = "  step: \(record.stage ?? "Check")"
            if let times = debug?.milliseconds, !times.isEmpty {
                step += " · " + MangaSourceCheck.Stage.allCases.compactMap { stage in
                    times[stage.rawValue].map { "\(stage.title) \(Self.seconds($0))" }
                }.joined(separator: ", ")
            }
            if debug?.attempts == 2 { step += debug?.firstTry == nil ? " · failed twice the same way" : " · checked twice" }
            lines.append(step)
            if let first = debug?.firstTry { lines.append("  first try: \(first)") }
            lines.append("  error: \(record.detail)")
            let parts: [String?] = [debug?.kind, debug?.api, debug?.location.map { "at " + $0 }, debug?.status.map { "HTTP \($0)" }]
            let diagnostic = parts.compactMap { $0 }
            if !diagnostic.isEmpty { lines.append("  diagnostic: " + diagnostic.joined(separator: " · ")) }
            if let series = debug?.series { lines.append("  series: \(series)") }
            if let chapter = debug?.chapter { lines.append("  chapter: \(chapter)") }
            if let image = debug?.image { lines.append("  image: \(image)") }
            if let requests = debug?.requests, !requests.isEmpty {
                lines.append("  requests:")
                lines += requests.map { "    " + $0 }
            }
            if let before = entry.previous {
                lines.append("  before: build \(entry.previousBuild ?? "?"), \(Self.describe(before))")
            }
        }
        return lines
    }

    struct Counts: Equatable { var read = 0, verification = 0, failures: [MangaFailureOrigin: Int] = [:] }
    var counts: Counts {
        entries.values.reduce(into: Counts()) { counts, entry in
            switch entry.record.result {
            case .read: counts.read += 1
            case .verification: counts.verification += 1
            case .failed: counts.failures[entry.record.origin ?? .unknown, default: 0] += 1
            }
        }
    }
}

/// A source whose website the person verifies from the check's results.
private struct MangaCatalogVerifyTarget: Identifiable {
    let id: String
    let source: MangaSourceReference
    let site: MangaWebsiteSite
}

/// Checks every catalog source in a language without installing anything.
struct MangaCatalogCheckView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @StateObject private var check = MangaCatalogCheck()
    @AppStorage("manga.catalogCheck.language") private var language = "en"
    @State private var confirming: [(MangaExtensionDescriptor, [MangaSourceDescriptor])]?
    @State private var clearing = false
    @State private var verifyTarget: MangaCatalogVerifyTarget?

    private var appName: String {
        let info = Bundle.main.infoDictionary
        return "AniNext \(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }
    private var plan: [(MangaExtensionDescriptor, [MangaSourceDescriptor])] {
        MangaCatalogCheck.plan(extensions.catalog?.extensions ?? [], language: language,
                               includeAdult: contentPreferences.mangaBakaContent.allowsMatureSources)
    }

    var body: some View {
        let plan = self.plan
        let left = check.unchecked(plan)
        let sourceCount = plan.reduce(0) { $0 + $1.1.count }
        let leftCount = left.reduce(0) { $0 + $1.1.count }
        let notRead = check.notRead(plan)
        let notReadCount = notRead.reduce(0) { $0 + $1.1.count }
        let kept = check.keptRead(plan)
        Form {
            Section {
                Text("Checks catalog sources without installing them. Each extension is downloaded and verified like an install, kept in memory while its sources are checked the way the reader reads (popular list, a series, a chapter's pages, the first image), then discarded. One source at a time with a short pause between.")
                    .font(.subheadline).foregroundStyle(.secondary)
                MangaLanguageChips(selection: $language, codes: (extensions.catalog?.extensions ?? []).flatMap { $0.sources.map(\.language) })
                    .disabled(check.running)
                LabeledContent("Sources in this language", value: "\(sourceCount)")
                LabeledContent("Left to check", value: "\(leftCount)")
                if kept > 0 {
                    LabeledContent("Read before, not checked again", value: "\(kept)")
                        .accessibilityIdentifier("catalog-check-kept")
                }
            }
            Section {
                if check.running {
                    ProgressView(value: Double(check.done), total: Double(max(check.total, 1))) {
                        Text("\(check.done) of \(check.total)")
                    } currentValueLabel: { Text(check.status).lineLimit(1) }
                        .accessibilityIdentifier("catalog-check-progress")
                    Button("Stop", role: .destructive) { check.stop() }.accessibilityIdentifier("catalog-check-stop")
                } else {
                    if let notice = check.notice {
                        Label(notice, systemImage: "clock.badge.exclamationmark").font(.subheadline)
                            .accessibilityIdentifier("catalog-check-notice")
                    }
                    Button(leftCount == sourceCount ? "Check \(sourceCount) sources" : "Continue: check \(leftCount) left") {
                        if leftCount > 20 { confirming = left } else { check.start(left, store: extensions) }
                    }.disabled(leftCount == 0 || extensions.catalog == nil).accessibilityIdentifier("catalog-check-run")
                    if notReadCount > 0 {
                        Button("Check the \(notReadCount) that did not read") {
                            if notReadCount > 20 { confirming = notRead } else { check.start(notRead, store: extensions) }
                        }.disabled(extensions.catalog == nil).accessibilityIdentifier("catalog-check-not-read")
                    }
                    if leftCount < sourceCount {
                        Button("Check all \(sourceCount) again") { confirming = plan }
                    }
                }
            } footer: {
                Text("Keep AniNext open on this screen; the screen stays on while it runs. Sources that read stay counted as working, also after an AniNext update. Continue checks the rest: new sources, new extension versions, extensions that could not be downloaded, and, after an update, sources that failed or asked for verification. A failure is checked once more before it counts. Check all again runs the full check. Sites that ask for verification are marked and skipped; nothing is solved automatically.")
            }
            let counts = check.counts
            if !check.entries.isEmpty {
                Section {
                    LabeledContent("Read", value: "\(counts.read)")
                    ForEach(MangaFailureOrigin.allCases, id: \.self) { origin in
                        if let count = counts.failures[origin] {
                            LabeledContent("Failed — \(origin.title)", value: "\(count)")
                        }
                    }
                    LabeledContent("Needs verification", value: "\(counts.verification)")
                    MangaCheckReportActions(name: "AniNext catalog check", identifier: "catalog-check") {
                        check.report(app: appName)
                    }
                    Button("Clear results", role: .destructive) { clearing = true }.disabled(check.running)
                } header: { Text("Results, all languages") } footer: {
                    Text("Failures are grouped by who can fix them. Save to Files keeps a copy in the Files app under AniNext › Check results. Sharing sends a text list of source names, versions and errors, and for failures the addresses the check used and the requests of the step that failed (no cookies, passwords or page contents), nothing from your library.")
                }
                let verify = check.verificationKeys
                if !verify.isEmpty {
                    Section {
                        ForEach(verify, id: \.self) { key in
                            if let entry = check.entries[key] { verificationRow(key, entry) }
                        }
                    } header: { Text("Needs verification") } footer: {
                        Text("These websites showed a security check, such as Cloudflare or a captcha, while they were checked. The check never solves one itself, so it skipped them. Tap Verify, complete the check on the website, then tap Use session: AniNext checks that source again with your session, which lasts until AniNext closes.")
                    }
                }
                Section("Failed") {
                    ForEach(failedKeys, id: \.self) { key in
                        if let entry = check.entries[key] { row(entry) }
                    }
                }
            }
        }.scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle("Check the catalog").navigationBarTitleDisplayMode(.inline)
            .task { await extensions.load() }
            .confirmationDialog("Check \(confirming.map { $0.reduce(0) { $0 + $1.1.count } } ?? 0) sources?",
                                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible) {
                Button("Start") { if let confirming { check.start(confirming, store: extensions) } }
            } message: {
                let count = confirming.map { $0.reduce(0) { $0 + $1.1.count } } ?? 0
                Text("This downloads \(confirming?.count ?? 0) extensions and sends about \(count * 5) requests to their websites, one source at a time. It can take a while; you can stop and continue later.")
            }
            .sheet(item: $verifyTarget) { target in
                MangaSourceSessionView(source: target.source, verifying: true, site: target.site) {
                    if let plan = MangaCatalogCheck.plan(for: target.id, catalog: extensions.catalog?.extensions ?? []) {
                        check.start(plan, store: extensions)
                    }
                }
            }
            .confirmationDialog("Clear catalog check results?", isPresented: $clearing, titleVisibility: .visible) {
                Button("Clear results", role: .destructive) { check.clear() }
            }
            .onDisappear { check.stop() }
    }

    private var failedKeys: [String] {
        let failed = check.entries.filter { $0.value.record.result == .failed }
        return failed.keys.sorted {
            let a = failed[$0]!, b = failed[$1]!
            let origins = MangaFailureOrigin.allCases
            let oa = origins.firstIndex(of: a.record.origin ?? .unknown) ?? 0, ob = origins.firstIndex(of: b.record.origin ?? .unknown) ?? 0
            if oa != ob { return oa < ob }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
    private func verificationRow(_ key: String, _ entry: MangaCatalogCheckEntry) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name)
                    Text(entry.language.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
                Text("Asked at: \(entry.record.stage ?? "Check")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let website = check.website(for: key) {
                Button("Verify") {
                    verifyTarget = MangaCatalogVerifyTarget(id: key, source: website.source, site: website.site)
                }.buttonStyle(.bordered).disabled(check.running || extensions.catalog == nil)
                    .accessibilityIdentifier("catalog-check-verify")
            } else {
                Text("Check again first").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func row(_ entry: MangaCatalogCheckEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(entry.name)
                Text(entry.language.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text((entry.record.origin ?? .unknown).title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text("\(entry.record.stage ?? "Check"): \(entry.record.detail)").font(.caption).foregroundStyle(.secondary)
                .lineLimit(3).textSelection(.enabled)
        }.accessibilityElement(children: .combine)
    }
}
