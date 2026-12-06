import SwiftUI
import UIKit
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
}

/// Catalog check results, in one file in Application Support so a long run
/// can stop and pick up where it left off.
struct MangaCatalogCheckHistory {
    var url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("manga-catalog-check.json")
    var build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "development"
    /// The first build whose runtime and check behave like this one. Results
    /// from that build onward are kept; raise it whenever the runtime or the
    /// check changes, so an update with new fixes starts a fresh check.
    var runtimeSince = 173

    private struct Snapshot: Codable {
        let build: String
        let entries: [String: MangaCatalogCheckEntry]
    }

    func load() -> [String: MangaCatalogCheckEntry] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              sameRuntime(snapshot.build) else { return [:] }
        return snapshot.entries
    }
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
    /// Sources with no result for the catalog's current version of their package.
    func unchecked(_ plan: [(MangaExtensionDescriptor, [MangaSourceDescriptor])]) -> [(MangaExtensionDescriptor, [MangaSourceDescriptor])] {
        plan.compactMap { entry, sources in
            let left = sources.filter { source in
                guard let record = entries[Self.key(entry.id, source.id)]?.record else { return true }
                return record.extensionVersion != entry.versionName || !Self.isFinal(record)
            }
            return left.isEmpty ? nil : (entry, left)
        }
    }

    func start(_ plan: [(MangaExtensionDescriptor, [MangaSourceDescriptor])], store: MangaExtensionStore) {
        guard !running else { return }
        task = Task { await run(plan, load: { try await store.temporaryPackage($0) }) }
    }
    func stop() { task?.cancel() }

    func run(_ plan: [(MangaExtensionDescriptor, [MangaSourceDescriptor])],
             load: (MangaExtensionDescriptor) async throws -> (InstalledMangaExtension, Data),
             pause: Duration = MangaCatalogCheck.pause,
             imageSize: (Data) -> CGSize? = { UIImage(data: $0)?.size }) async {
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
            let temporary = MangaTemporarySource(installation: installation, apk: apk)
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
                let check = MangaSourceCheck()
                await check.run(MangaSourceReference(installation: installation, source: runtime), using: temporary, imageSize: imageSize)
                guard let result = check.record(extensionVersion: entry.versionName) else { return }
                record(entry, wanted.id, name: runtime.name, language: runtime.language, result)
                done += 1
            }
            // Saved per package so a stopped run resumes after the last one.
            history.save(entries)
        }
    }

    private func record(_ entry: MangaExtensionDescriptor, _ sourceID: String, name: String, language: String, _ record: MangaSourceCheckRecord) {
        entries[Self.key(entry.id, sourceID)] = MangaCatalogCheckEntry(name: name, language: language, extensionName: entry.name, record: record)
    }

    func clear() { history.clear(); entries = [:] }

    func report(app: String) -> String {
        let keys = entries.keys.sorted {
            let a = entries[$0]!, b = entries[$1]!
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.language < b.language : order == .orderedAscending
        }
        let subjects = keys.map { MangaSourceBatchCheck.Subject(id: $0, name: entries[$0]!.name, language: entries[$0]!.language) }
        return MangaSourceBatchCheck.report(subjects: subjects, records: entries.mapValues(\.record), app: app, title: "catalog check")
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

/// Checks every catalog source in a language without installing anything.
struct MangaCatalogCheckView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @StateObject private var check = MangaCatalogCheck()
    @AppStorage("manga.catalogCheck.language") private var language = "en"
    @State private var confirming: [(MangaExtensionDescriptor, [MangaSourceDescriptor])]?
    @State private var clearing = false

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
        Form {
            Section {
                Text("Checks catalog sources without installing them. Each extension is downloaded and verified like an install, kept in memory while its sources are checked the way the reader reads (popular list, a series, a chapter's pages, the first image), then discarded. One source at a time with a short pause between.")
                    .font(.subheadline).foregroundStyle(.secondary)
                MangaLanguageChips(selection: $language, codes: (extensions.catalog?.extensions ?? []).flatMap { $0.sources.map(\.language) })
                    .disabled(check.running)
                LabeledContent("Sources in this language", value: "\(sourceCount)")
                LabeledContent("Left to check", value: "\(leftCount)")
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
                    if leftCount < sourceCount {
                        Button("Check all \(sourceCount) again") { confirming = plan }
                    }
                }
            } footer: {
                Text("Keep AniNext open on this screen; the screen stays on while it runs. Continue resumes checks made on this build and retries extensions that could not be downloaded. Updating AniNext starts a fresh check. Sites that ask for verification are marked and skipped; nothing is solved automatically.")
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
                    ShareLink(item: MangaCheckReportFile(name: "AniNext catalog check", text: check.report(app: appName)),
                              preview: SharePreview("AniNext catalog check results")) {
                        Label("Share results", systemImage: "square.and.arrow.up")
                    }.accessibilityIdentifier("catalog-check-share")
                    Button("Clear results", role: .destructive) { clearing = true }.disabled(check.running)
                } header: { Text("Results, all languages") } footer: {
                    Text("Failures are grouped by who can fix them. Sharing sends a text list of source names, versions and errors, nothing from your library.")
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
