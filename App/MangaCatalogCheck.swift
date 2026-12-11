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
    var runtimeSince = 206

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
    /// Sources verified while a run was going, checked again when it ends.
    @Published private(set) var queued: [String] = []
    private var task: Task<Void, Never>?
    /// A run or its queue is going; `running` covers a run alone.
    private var busy = false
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
    /// Sources whose last result for this extension version failed on
    /// AniNext's side, or without saying whose side: the ones worth
    /// checking again when websites or sources are known to be down.
    /// Website, source and connection failures and verification requests
    /// are left as they are.
    func aniNextSide(_ plan: Plan) -> Plan {
        filtered(plan) { descriptor, entry in
            guard let entry, entry.record.result == .failed, entry.record.extensionVersion == descriptor.versionName else { return false }
            return Self.isAniNextSide(entry.record)
        }
    }
    /// A failure AniNext may be able to fix: its own, or unclassified.
    static func isAniNextSide(_ record: MangaSourceCheckRecord) -> Bool {
        guard record.result == .failed else { return false }
        return [.aniNext, .unknown].contains(record.origin ?? .unknown)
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
        guard !busy else { return }
        busy = true
        task = Task {
            await run(plan, load: { try await store.temporaryPackage($0) })
            await drain(store)
            busy = false
        }
    }
    func stop() { queued = []; task?.cancel() }

    /// Checks sources again: now, or after the run going on, so the person
    /// can verify one website after another without waiting for each check.
    func checkAgain(_ keys: [String], store: MangaExtensionStore) {
        queued += keys.filter { !queued.contains($0) }
        guard !busy else { return }
        busy = true
        task = Task {
            await drain(store)
            busy = false
        }
    }
    private func drain(_ store: MangaExtensionStore) async {
        while !queued.isEmpty, !Task.isCancelled {
            let plan = Self.plan(for: queued, catalog: store.catalog?.extensions ?? [])
            queued = []
            if !plan.isEmpty { await run(plan, load: { try await store.temporaryPackage($0) }) }
        }
    }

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

    /// A results row: the sources with one outcome.
    enum Group: Hashable, Identifiable {
        case read, verification, failed(MangaFailureOrigin)
        var id: String {
            switch self {
            case .read: "read"
            case .verification: "verification"
            case .failed(let origin): "failed-" + origin.rawValue
            }
        }
        var title: String {
            switch self {
            case .read: "Read"
            case .verification: "Needs verification"
            case .failed(let origin): "Failed — \(origin.title)"
            }
        }
        func contains(_ record: MangaSourceCheckRecord) -> Bool {
            switch self {
            case .read: record.result == .read
            case .verification: record.result == .verification
            case .failed(let origin): record.result == .failed && (record.origin ?? .unknown) == origin
            }
        }
    }
    /// The sources in a group, by name.
    func keys(in group: Group) -> [String] {
        sortedKeys.filter { entries[$0].map { group.contains($0.record) } ?? false }
    }
    private var sortedKeys: [String] {
        entries.keys.sorted {
            let a = entries[$0]!, b = entries[$1]!
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? (a.language == b.language ? $0 < $1 : a.language < b.language) : order == .orderedAscending
        }
    }
    /// Sources whose website asked for a check, by name.
    var verificationKeys: [String] { keys(in: .verification) }
    /// The run that checks one source again, from the current catalog.
    static func plan(for key: String, catalog: [MangaExtensionDescriptor]) -> Plan? {
        guard let slash = key.lastIndex(of: "/") else { return nil }
        let package = String(key[..<slash]), sourceID = String(key[key.index(after: slash)...])
        guard let entry = catalog.first(where: { $0.id == package }),
              let source = entry.sources.first(where: { $0.id == sourceID }) else { return nil }
        return [(entry, [source])]
    }
    /// The run that checks several sources again, one package at a time.
    static func plan(for keys: [String], catalog: [MangaExtensionDescriptor]) -> Plan {
        var result: Plan = []
        for key in keys {
            guard let one = Self.plan(for: key, catalog: catalog)?.first, let source = one.1.first else { continue }
            if let index = result.firstIndex(where: { $0.0.id == one.0.id }) {
                if !result[index].1.contains(where: { $0.id == source.id }) { result[index].1.append(source) }
            } else {
                result.append((one.0, [source]))
            }
        }
        return result
    }

    /// One website to verify, with every source in the results that asked
    /// for a check on it: the person completes the check once, and the
    /// session goes to each of those sources.
    struct VerifySite: Identifiable, Equatable {
        var id: String { host }
        let host: String
        let keys: [String]
        let source: MangaSourceReference
        let site: MangaWebsiteSite
    }
    /// The websites that asked for a check, in the order of their first
    /// source by name. Sources whose result does not say which session to
    /// use are left out (they are checked again first).
    var verificationSites: [VerifySite] {
        var order: [String] = []
        var groups: [String: [String]] = [:]
        for key in verificationKeys {
            guard website(for: key) != nil, let value = entries[key]?.homeURL,
                  let host = URL(string: value)?.host?.lowercased() else { continue }
            let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            if groups[site] == nil { order.append(site) }
            groups[site, default: []].append(key)
        }
        return order.compactMap { host in
            guard let keys = groups[host], let first = keys.first, let website = website(for: first) else { return nil }
            var sharing: [String] = []
            for key in keys.dropFirst() {
                if let other = entries[key]?.sessionKey, other != website.site.key, !sharing.contains(other) { sharing.append(other) }
            }
            return VerifySite(host: host, keys: keys, source: website.source,
                              site: MangaWebsiteSite(key: website.site.key, home: website.site.home, sharing: sharing))
        }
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

    /// The shared summary, focused on what AniNext can fix: its own and
    /// unclassified failures in full, with debug details, then one line for
    /// each website, source and connection failure and verification
    /// request, which say what happened without the detail.
    func report(app: String, now: Date = Date()) -> String {
        let keys = sortedKeys
        let stamp = Date.FormatStyle(date: .abbreviated, time: .shortened)
        let records = entries.mapValues(\.record)
        func count(_ group: Group) -> Int { keys.filter { records[$0].map(group.contains) ?? false }.count }
        let ours = keys.filter { records[$0].map(Self.isAniNextSide) ?? false }
        var lines = ["\(app) · catalog check · \(now.formatted(stamp))",
                     "\(count(.read)) of \(keys.count) checked sources read a chapter end to end."]
        let others: [String] = [MangaFailureOrigin.website, .source, .connection].compactMap { origin -> String? in
            let number = count(.failed(origin))
            return number == 0 ? nil : "\(origin.title.lowercased()) \(number)"
        } + (count(.verification) == 0 ? [] : ["needs verification \(count(.verification))"])
        lines.append("To fix in AniNext: \(ours.count)" + (others.isEmpty ? "." : ". Not AniNext's: " + others.joined(separator: ", ") + "."))
        let kept = entries.values.filter { $0.record.result == .read && !history.isCurrent($0) }.count
        if kept > 0 {
            lines.append("\(kept) of the sources that read did so on an earlier build and were not checked again.")
        }
        for origin in [MangaFailureOrigin.aniNext, .unknown] {
            let matching = keys.filter { records[$0].map(Group.failed(origin).contains) ?? false }
            guard !matching.isEmpty else { continue }
            let note = origin == .unknown ? " Listed here in case it is AniNext's." : ""
            lines += ["", "\(origin.title) (\(matching.count))", origin.explanation + note]
            lines += matching.map { "• \(versioned($0)) — \(records[$0]?.stage ?? "Check"): \(records[$0]?.detail ?? "")" }
        }
        if ours.isEmpty { lines += ["", "Nothing to fix in AniNext from this check."] }
        lines += changes(keys) + secondTries(keys) + slowest(keys)
        if !ours.isEmpty {
            lines += ["", "Debug details for the AniNext side (query values that look secret are hidden)",
                      "Device: \(UIDevice.current.model), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"]
            for key in ours { lines += [""] + details(for: key) }
        }
        let theirs: [Group] = [.failed(.website), .failed(.source), .failed(.connection), .verification]
        if theirs.contains(where: { count($0) > 0 }) {
            lines += ["", "Not AniNext's to fix (one line each; open a source in Check the catalog for its details)"]
            for group in theirs {
                let matching = keys.filter { records[$0].map(group.contains) ?? false }
                guard !matching.isEmpty else { continue }
                lines += ["", "\(group == .verification ? "Needs website verification" : group.title) (\(matching.count))"]
                lines += matching.map { key in
                    guard let record = records[key] else { return "• " + key }
                    if record.result == .verification { return "• \(versioned(key)) — \(record.stage ?? "Check")" }
                    return "• \(versioned(key)) — \(record.stage ?? "Check"): \(MangaRequestTrail.clip(record.detail, 120))" + Self.diagnostic(record)
                }
            }
        }
        let read = keys.filter { records[$0]?.result == .read }
        if !read.isEmpty {
            lines += ["", "Read (\(read.count))", read.map { line($0) }.joined(separator: ", ")]
        }
        return lines.joined(separator: "\n")
    }
    /// The runtime's own words on a failure, short: " · kind · api · HTTP 404".
    private static func diagnostic(_ record: MangaSourceCheckRecord) -> String {
        let debug = record.debug
        let parts = [debug?.kind, debug?.api, debug?.location.map { "at " + $0 }, debug?.status.map { "HTTP \($0)" }].compactMap { $0 }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: " · ")
    }
    /// A source with its language and extension version.
    private func versioned(_ key: String) -> String {
        guard let entry = entries[key] else { return key }
        let version = entry.record.extensionVersion.map { ", v\($0)" } ?? ""
        return "\(entry.name) (\(entry.language)\(version))"
    }

    private func line(_ key: String) -> String {
        guard let entry = entries[key] else { return key }
        return "\(entry.name) (\(entry.language))"
    }
    static func describe(_ record: MangaSourceCheckRecord) -> String {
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

    /// For one source, everything needed to reproduce what happened:
    /// package, file, inputs, timings, the runtime's own diagnostic and the
    /// failing step's requests.
    func details(for key: String) -> [String] {
        guard let entry = entries[key] else { return [] }
        let record = entry.record, debug = record.debug
        let heading = switch record.result {
        case .read: "Read"
        case .verification: "Needs verification"
        case .failed: (record.origin ?? .unknown).title
        }
        var lines: [String] = []
        let file = entry.apk ?? "v" + (record.extensionVersion ?? "?")
        lines.append("[\(heading)] \(entry.name) (\(entry.language)) · \(key) · \(file) · build \(entry.build ?? "?")")
        var step = "  step: \(record.stage ?? (record.result == .read ? "All" : "Check"))"
        if let times = debug?.milliseconds, !times.isEmpty {
            step += " · " + MangaSourceCheck.Stage.allCases.compactMap { stage in
                times[stage.rawValue].map { "\(stage.title) \(Self.seconds($0))" }
            }.joined(separator: ", ")
        }
        if debug?.attempts == 2 { step += debug?.firstTry == nil ? " · failed twice the same way" : " · checked twice" }
        lines.append(step)
        if let first = debug?.firstTry { lines.append("  first try: \(first)") }
        lines.append(record.result == .read ? "  result: \(record.detail)" : "  error: \(record.detail)")
        let parts: [String?] = [debug?.kind, debug?.api, debug?.location.map { "at " + $0 }, debug?.status.map { "HTTP \($0)" }]
        let diagnostic = parts.compactMap { $0 }
        if !diagnostic.isEmpty { lines.append("  diagnostic: " + diagnostic.joined(separator: " · ")) }
        if let series = debug?.series { lines.append("  series: \(series)") }
        if let chapter = debug?.chapter { lines.append("  chapter: \(chapter)") }
        if let image = debug?.image { lines.append("  image: \(image)") }
        if let search = debug?.search { lines.append("  search: “\(search)”") }
        if let requests = debug?.requests, !requests.isEmpty {
            lines.append("  requests:")
            lines += requests.map { "    " + $0 }
        }
        if let before = entry.previous {
            lines.append("  before: build \(entry.previousBuild ?? "?"), \(Self.describe(before))")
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

/// The websites one run through verification covers, fixed when it starts.
private struct MangaCatalogVerifyRun: Identifiable {
    let id = UUID()
    let sites: [MangaCatalogCheck.VerifySite]
}

/// Verifying several websites in a row: each opens in turn, the person
/// completes its check, and the sources on it are checked again in the
/// background while the next website opens. Nothing is solved for them.
private struct MangaCatalogVerifyQueueView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var extensions: MangaExtensionStore
    @ObservedObject var check: MangaCatalogCheck
    let sites: [MangaCatalogCheck.VerifySite]
    @State private var index = 0

    var body: some View {
        if sites.indices.contains(index) {
            let item = sites[index]
            MangaSourceSessionView(source: item.source, verifying: true, site: item.site, continuesWhenPassed: true,
                                   progress: progress(item), onSkip: { next() }) {
                check.checkAgain(item.keys, store: extensions)
                next()
            }.id(item.host)
        }
    }
    private func progress(_ item: MangaCatalogCheck.VerifySite) -> String {
        var text = "Website \(index + 1) of \(sites.count) · \(item.host)"
        if item.keys.count > 1 { text += " · \(item.keys.count) sources" }
        if check.running || !check.queued.isEmpty { text += " · checking the ones you verified" }
        return text
    }
    private func next() {
        if index + 1 < sites.count { index += 1 } else { dismiss() }
    }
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
    @State private var verifyRun: MangaCatalogVerifyRun?
    @State private var listing: MangaCatalogCheck.Group?
    @State private var inspecting: MangaCatalogInspectTarget?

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
        let ours = check.aniNextSide(plan)
        let oursCount = ours.reduce(0) { $0 + $1.1.count }
        Form {
            Section {
                Text("Checks catalog sources without installing them. Each extension is downloaded and verified like an install, kept in memory while its sources are checked the way the reader reads (popular list, a series, a chapter's pages, the first image, then a search), then discarded. One source at a time with a short pause between.")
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
                    if oursCount > 0 {
                        Button("Check only AniNext's side (\(oursCount))") {
                            if oursCount > 20 { confirming = ours } else { check.start(ours, store: extensions) }
                        }.disabled(extensions.catalog == nil).accessibilityIdentifier("catalog-check-aninext")
                    }
                    if leftCount < sourceCount {
                        Button("Check all \(sourceCount) again") { confirming = plan }
                    }
                }
            } footer: {
                Text("Keep AniNext open on this screen; the screen stays on while it runs. Sources that read stay counted as working, also after an AniNext update. Continue checks the rest: new sources, new extension versions, extensions that could not be downloaded, and, after an update, sources that failed or asked for verification. A failure is checked once more before it counts. Check only AniNext's side checks again just the failures AniNext can fix (and unclassified ones), leaving sources whose website or extension is known to be down. Check all again runs the full check. Sites that ask for verification are marked and skipped; nothing is solved automatically.")
            }
            let counts = check.counts
            if !check.entries.isEmpty {
                Section {
                    groupRow(.read, count: counts.read)
                    ForEach(MangaFailureOrigin.allCases, id: \.self) { origin in
                        if let count = counts.failures[origin] { groupRow(.failed(origin), count: count) }
                    }
                    groupRow(.verification, count: counts.verification)
                    MangaCheckReportActions(name: "AniNext catalog check", identifier: "catalog-check") {
                        check.report(app: appName)
                    }
                    Button("Clear results", role: .destructive) { clearing = true }.disabled(check.running)
                } header: { Text("Results, all languages") } footer: {
                    Text("Tap a row to see its sources, and a source for everything the check recorded. Failures are grouped by who can fix them; the shared results put AniNext's side first in full and list website and source problems one line each. Save to Files keeps a copy in the Files app under AniNext › Check results. Sharing sends a text list of source names, versions and errors, and for failures the addresses the check used and the requests of the step that failed (no cookies, passwords or page contents), nothing from your library.")
                }
                let verify = check.verificationKeys
                if !verify.isEmpty {
                    let sites = check.verificationSites
                    Section {
                        if !sites.isEmpty {
                            Button {
                                verifyRun = MangaCatalogVerifyRun(sites: sites)
                            } label: {
                                Label(sites.count == 1 ? "Verify 1 website" : "Verify \(sites.count) websites one after another",
                                      systemImage: "checkmark.shield")
                            }.disabled(extensions.catalog == nil).accessibilityIdentifier("catalog-check-verify-all")
                        }
                        if !check.queued.isEmpty {
                            Text("\(check.queued.count) verified \(check.queued.count == 1 ? "source waits" : "sources wait") to be checked again.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(verify, id: \.self) { key in
                            if let entry = check.entries[key] { verificationRow(key, entry) }
                        }
                    } header: { Text("Needs verification") } footer: {
                        Text("These websites showed a security check, such as Cloudflare or a captcha, while they were checked. The check never solves one itself, so it skipped them. Verify websites one after another opens each website in turn, once for all the sources on it. Complete each check yourself: AniNext notices when it is gone, saves your session and opens the next website, while the sources you verified are checked again in the background. Skip moves on; a website that blocks the connection says so. Sessions last until AniNext closes.")
                    }
                }
                Section("Failed") {
                    ForEach(failedKeys, id: \.self) { key in
                        if let entry = check.entries[key] {
                            Button { inspecting = MangaCatalogInspectTarget(id: key) } label: {
                                HStack(spacing: 8) {
                                    MangaCatalogCheckRow(entry: entry)
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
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
                Text("This downloads \(confirming?.count ?? 0) extensions and sends about \(count * 6) requests to their websites, one source at a time. It can take a while; you can stop and continue later.")
            }
            .sheet(item: $verifyTarget) { target in
                MangaSourceSessionView(source: target.source, verifying: true, site: target.site, continuesWhenPassed: true) {
                    check.checkAgain([target.id], store: extensions)
                }.environmentObject(extensions)
            }
            .sheet(item: $verifyRun) { run in
                MangaCatalogVerifyQueueView(check: check, sites: run.sites).environmentObject(extensions)
            }
            .sheet(item: $listing) { group in
                MangaCatalogCheckListView(check: check, group: group).environmentObject(extensions)
            }
            .sheet(item: $inspecting) { target in
                NavigationStack { MangaCatalogCheckEntryView(check: check, key: target.id, closes: true) }
                    .environmentObject(extensions)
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
    private func groupRow(_ group: MangaCatalogCheck.Group, count: Int) -> some View {
        Button { listing = group } label: {
            HStack {
                LabeledContent(group.title, value: "\(count)")
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(count == 0)
            .accessibilityIdentifier("catalog-check-group-" + group.id)
    }
    private func verificationRow(_ key: String, _ entry: MangaCatalogCheckEntry) -> some View {
        HStack(spacing: 8) {
            Button { inspecting = MangaCatalogInspectTarget(id: key) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.name)
                            Text(entry.language.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        }
                        Text("Asked at: \(entry.record.stage ?? "Check")").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("catalog-check-inspect")
            if let website = check.website(for: key) {
                Button("Verify") {
                    verifyTarget = MangaCatalogVerifyTarget(id: key, source: website.source, site: website.site)
                }.buttonStyle(.bordered).disabled(extensions.catalog == nil || check.queued.contains(key))
                    .accessibilityIdentifier("catalog-check-verify")
            } else {
                Text("Check again first").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// A source whose results the person opens from the check.
private struct MangaCatalogInspectTarget: Identifiable { let id: String }

/// One source's result in a list: name, language, who can fix it, and where
/// and why it stopped.
struct MangaCatalogCheckRow: View {
    let entry: MangaCatalogCheckEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(entry.name)
                Text(entry.language.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(tag).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(3)
        }.accessibilityElement(children: .combine)
    }
    private var tag: String {
        switch entry.record.result {
        case .read: "Read"
        case .verification: "Needs verification"
        case .failed: (entry.record.origin ?? .unknown).title
        }
    }
    private var summary: String {
        let record = entry.record
        switch record.result {
        case .read: return record.detail.isEmpty ? "Read" : "First page \(record.detail)"
        case .verification: return "Asked at: \(record.stage ?? "Check")"
        case .failed: return "\(record.stage ?? "Check"): \(record.detail)"
        }
    }
}

/// The sources behind one row of the results.
struct MangaCatalogCheckListView: View {
    @ObservedObject var check: MangaCatalogCheck
    let group: MangaCatalogCheck.Group
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            let keys = check.keys(in: group)
            List {
                if case .failed(let origin) = group {
                    Section { Text(origin.explanation).font(.subheadline).foregroundStyle(.secondary) }
                } else if group == .verification {
                    Section {
                        Text("These websites showed a security check while they were checked. Open one and tap Verify on the website to complete it yourself; the check never solves one.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Section {
                    if keys.isEmpty { Text("None now.").foregroundStyle(.secondary) }
                    ForEach(keys, id: \.self) { key in
                        if let entry = check.entries[key] {
                            NavigationLink { MangaCatalogCheckEntryView(check: check, key: key) } label: { MangaCatalogCheckRow(entry: entry) }
                        }
                    }
                }
            }
            .navigationTitle("\(group.title) (\(keys.count))").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Everything the check recorded for one source, with what can be done
/// about it from here: verify its website, check it again, copy the details.
struct MangaCatalogCheckEntryView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @ObservedObject var check: MangaCatalogCheck
    let key: String
    /// Shows Done, for the root of a sheet.
    var closes = false
    @Environment(\.dismiss) private var dismiss
    @State private var verifyTarget: MangaCatalogVerifyTarget?
    @State private var copied = false

    var body: some View {
        Form {
            if let entry = check.entries[key] {
                content(entry)
            } else {
                Text("This source is no longer in the results.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(check.entries[key]?.name ?? "Source").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if closes { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheet(item: $verifyTarget) { target in
            MangaSourceSessionView(source: target.source, verifying: true, site: target.site, continuesWhenPassed: true) { checkAgain() }
                .environmentObject(extensions)
        }
    }

    private var plan: MangaCatalogCheck.Plan? { MangaCatalogCheck.plan(for: key, catalog: extensions.catalog?.extensions ?? []) }
    /// The labelled values that are set, in order.
    private static func present(_ items: [(String, String?)]) -> [(label: String, value: String)] {
        items.compactMap { item -> (label: String, value: String)? in
            guard let value = item.1 else { return nil }
            return (label: item.0, value: value)
        }
    }
    private func checkAgain() {
        if plan != nil { check.checkAgain([key], store: extensions) }
    }

    @ViewBuilder private func content(_ entry: MangaCatalogCheckEntry) -> some View {
        let record = entry.record
        Section {
            MangaCatalogCheckRow(entry: entry)
            if record.result == .failed {
                Text(record.detail).font(.callout).textSelection(.enabled)
                Text((record.origin ?? .unknown).explanation).font(.caption).foregroundStyle(.secondary)
            }
        } header: { Text("Result") }
        Section {
            if record.result == .verification {
                if let website = check.website(for: key) {
                    Button("Verify on the website") {
                        verifyTarget = MangaCatalogVerifyTarget(id: key, source: website.source, site: website.site)
                    }.disabled(extensions.catalog == nil || check.queued.contains(key)).accessibilityIdentifier("catalog-entry-verify")
                } else {
                    Text("Check this source again first: results from before 0.62.40 do not say which website session to use.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button(check.queued.contains(key) ? "Waiting to check again" : "Check this source again") { checkAgain() }
                .disabled(plan == nil || check.queued.contains(key)).accessibilityIdentifier("catalog-entry-check")
            if check.running {
                ProgressView { Text(check.status.isEmpty ? "Checking" : check.status).lineLimit(1) }
            }
            Button(copied ? "Details copied" : "Copy details") {
                UIPasteboard.general.string = check.details(for: key).joined(separator: "\n")
                copied = true
            }.accessibilityIdentifier("catalog-entry-copy")
        } footer: {
            Text(record.result == .verification
                 ? "Verify opens the website; complete its check yourself, then tap Use session and AniNext checks this source again with your session."
                 : "Check again runs the check for this source only. Copy details copies the lines below to paste into a message.")
        }
        Section("Package") {
            LabeledContent("Extension", value: entry.extensionName)
            LabeledContent("Version", value: record.extensionVersion ?? "?")
            if let apk = entry.apk { LabeledContent("File", value: apk) }
            LabeledContent("Source", value: key)
            LabeledContent("Checked", value: record.checkedAt.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("AniNext build", value: entry.build ?? "?")
        }
        if let debug = record.debug {
            let diagnostic = Self.present([("Kind", debug.kind), ("API", debug.api), ("Thrown at", debug.location),
                                           ("HTTP status", debug.status.map { "\($0)" })])
            if !diagnostic.isEmpty {
                Section("Diagnostic") {
                    ForEach(diagnostic.indices, id: \.self) { index in
                        LabeledContent(diagnostic[index].label) { Text(diagnostic[index].value).textSelection(.enabled) }
                    }
                }
            }
            let used = Self.present([("Series", debug.series), ("Chapter", debug.chapter), ("First image", debug.image),
                                     ("Searched for", debug.search)])
            if !used.isEmpty {
                Section("What the check used") {
                    ForEach(used.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(used[index].label).font(.caption).foregroundStyle(.secondary)
                            Text(used[index].value).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                }
            }
            if let times = debug.milliseconds, !times.isEmpty {
                Section("Time per step") {
                    ForEach(MangaSourceCheck.Stage.allCases) { stage in
                        if let time = times[stage.rawValue] {
                            LabeledContent(stage.title, value: String(format: "%.1f s", Double(time) / 1000))
                        }
                    }
                    if debug.attempts == 2 {
                        Text(debug.firstTry.map { "Checked twice. First try: \($0)" } ?? "Failed twice the same way.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let requests = debug.requests, !requests.isEmpty {
                Section("Requests of the step that stopped") {
                    ForEach(Array(requests.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption2.monospaced()).textSelection(.enabled)
                    }
                }
            }
        }
        if let before = entry.previous {
            Section("Before") {
                LabeledContent("Build", value: entry.previousBuild ?? "?")
                Text(MangaCatalogCheck.describe(before)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
