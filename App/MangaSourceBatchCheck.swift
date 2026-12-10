import SwiftUI
import UIKit
import AnimeCore

/// Gets a check report off the device. Saving needs no share sheet: the
/// report is written to AniNext's folder in the Files app, then the system
/// Save dialog offers any other place. The share sheet stays as a third way;
/// SwiftUI's ShareLink opened it empty on iPad.
enum MangaCheckReportSharing {
    /// `Files › On My iPad › AniNext › Check results` (Documents is shown
    /// there through `UIFileSharingEnabled`).
    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Check results", isDirectory: true)
    }

    /// Writes `<name> <date and time>.txt`; repeated saves never overwrite.
    static func save(name: String, text: String, at date: Date = Date(), in folder: URL = folder) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(name) \(formatter.string(from: date))").appendingPathExtension("txt")
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }

    @MainActor
    private static func topController() -> (UIWindow, UIViewController)? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first,
              var top = window.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return (window, top)
    }

    /// The system "Save to Files" dialog for a saved report. It is a full
    /// sheet, not a popover, so it cannot open empty the way the share
    /// sheet did.
    @MainActor
    static func export(_ url: URL) {
        guard let (_, top) = topController() else { return }
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.modalPresentationStyle = .formSheet
        top.present(picker, animated: true)
    }

    @MainActor
    static func share(_ url: URL) {
        guard let (window, top) = topController() else { return }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = window
            popover.sourceRect = CGRect(x: window.bounds.midX, y: window.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        top.present(controller, animated: true)
    }
}

/// Save to Files, Copy and Share for a check report, with a line saying what
/// happened. `identifier` prefixes the buttons' accessibility identifiers.
struct MangaCheckReportActions: View {
    let name: String
    let identifier: String
    let report: () -> String
    @State private var status: String?

    var body: some View {
        Group {
            Button {
                do {
                    let url = try MangaCheckReportSharing.save(name: name, text: report())
                    status = "Saved “\(url.lastPathComponent)” in Files › On My \(UIDevice.current.model) › AniNext › Check results."
                    MangaCheckReportSharing.export(url)
                } catch {
                    status = "Could not save the results: \(error.localizedDescription)"
                }
            } label: {
                Label("Save to Files", systemImage: "folder")
            }.accessibilityIdentifier("\(identifier)-save")
            Button {
                UIPasteboard.general.string = report()
                status = "Results copied. Paste them into a message or note."
            } label: {
                Label("Copy results", systemImage: "doc.on.doc")
            }.accessibilityIdentifier("\(identifier)-copy")
            Button {
                do {
                    MangaCheckReportSharing.share(try MangaCheckReportSharing.save(name: name, text: report()))
                } catch {
                    status = "Could not prepare the results: \(error.localizedDescription)"
                }
            } label: {
                Label("Share results", systemImage: "square.and.arrow.up")
            }.accessibilityIdentifier("\(identifier)-share")
            if let status {
                Text(status).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(identifier)-status")
            }
        }
    }
}

/// The last check of one source on this device: whether a series read end to
/// end, and if not, the step that stopped it and why.
struct MangaSourceCheckRecord: Codable, Equatable, Sendable {
    enum Result: String, Codable, Sendable { case read, failed, verification }
    var result: Result
    /// The step that failed or asked for website verification.
    var stage: String?
    /// The error, or for a source that read, the first page's size.
    var detail: String
    /// The extension version that was checked, so a later update can be told apart.
    var extensionVersion: String?
    var checkedAt: Date
    /// Who can fix a failure: AniNext, the website or the extension. Nil for
    /// sources that read and for records kept before this was recorded.
    var origin: MangaFailureOrigin?
    /// Inputs, timings and the failing step's requests; nil in records kept
    /// before 0.62.39.
    var debug: MangaCheckDebug?
}

extension MangaSourceCheck {
    /// The finished check as a record; nil while running or after a stop.
    func record(extensionVersion: String?, at date: Date = Date()) -> MangaSourceCheckRecord? {
        guard finished else { return nil }
        if allPassed {
            let size: String
            if case .passed(let text) = outcome(.image) { size = text } else { size = "" }
            return MangaSourceCheckRecord(result: .read, stage: nil, detail: size, extensionVersion: extensionVersion, checkedAt: date,
                                          debug: debug)
        }
        for stage in Stage.allCases {
            switch outcome(stage) {
            case .failed(let message):
                return MangaSourceCheckRecord(result: .failed, stage: stage.title, detail: message, extensionVersion: extensionVersion,
                                              checkedAt: date, origin: origin ?? .unknown, debug: debug)
            case .verification:
                return MangaSourceCheckRecord(result: .verification, stage: stage.title, detail: "The website asked for verification.",
                                              extensionVersion: extensionVersion, checkedAt: date, origin: .website, debug: debug)
            default: continue
            }
        }
        return nil
    }
}

/// Source check results kept on this device, by source.
struct MangaSourceCheckHistory {
    static let storageKey = "manga.sourceChecks.v1"
    var defaults: UserDefaults = .standard

    func all() -> [String: MangaSourceCheckRecord] {
        guard let data = defaults.data(forKey: Self.storageKey) else { return [:] }
        return (try? JSONDecoder().decode([String: MangaSourceCheckRecord].self, from: data)) ?? [:]
    }
    func save(_ record: MangaSourceCheckRecord, for sourceID: String) {
        var records = all(); records[sourceID] = record
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.storageKey) }
    }
    func clear(_ sourceIDs: [String]) {
        var records = all()
        for id in sourceIDs { records[id] = nil }
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.storageKey) }
    }
}

/// Checks many sources one at a time, the way "Check this source" checks
/// one, pausing between sources. It runs only when asked and stops when
/// asked or when its screen closes.
@MainActor
final class MangaSourceBatchCheck: ObservableObject {
    /// Pause between sources, so a run never bursts requests.
    nonisolated static let pause: Duration = .milliseconds(1500)

    @Published private(set) var records: [String: MangaSourceCheckRecord] = [:]
    @Published private(set) var current: String?
    @Published private(set) var running = false
    @Published private(set) var checked = 0
    /// Sources in the current or last run.
    @Published private(set) var total = 0
    private var task: Task<Void, Never>?
    private let history: MangaSourceCheckHistory

    init(history: MangaSourceCheckHistory = .init()) {
        self.history = history
        records = history.all()
    }

    func start(_ sources: [MangaSourceReference], using store: any MangaSourceChecking,
               extensionVersion: @escaping @MainActor (MangaSourceReference) -> String?) {
        guard !running else { return }
        task = Task { await run(sources, using: store, extensionVersion: extensionVersion) }
    }
    func stop() { task?.cancel() }

    func run(_ sources: [MangaSourceReference], using store: any MangaSourceChecking,
             extensionVersion: @MainActor (MangaSourceReference) -> String?, pause: Duration = MangaSourceBatchCheck.pause,
             imageSize: (Data) -> CGSize? = { UIImage(data: $0)?.size }) async {
        guard !running else { return }
        running = true; checked = 0; total = sources.count
        defer { running = false; current = nil }
        for (offset, source) in sources.enumerated() {
            if offset > 0 {
                do { try await Task.sleep(for: pause) } catch { return }
            }
            if Task.isCancelled { return }
            current = source.id
            let check = MangaSourceCheck()
            // Nobody watches each source: a source's own site check is not shown.
            await MangaRuntime.$attended.withValue(false) {
                await check.run(source, using: store, imageSize: imageSize)
            }
            // A stopped check leaves no record and ends the run.
            guard let record = check.record(extensionVersion: extensionVersion(source)) else { return }
            records[source.id] = record
            history.save(record, for: source.id)
            checked += 1
        }
    }

    func forget(_ sources: [MangaSourceReference]) {
        history.clear(sources.map(\.id))
        for source in sources { records[source.id] = nil }
    }

    struct Counts: Equatable { var read = 0, failed = 0, verification = 0, unchecked = 0 }
    /// Failures by who can fix them, in report order.
    func failures(_ sources: [MangaSourceReference]) -> [(MangaFailureOrigin, Int)] {
        MangaFailureOrigin.allCases.compactMap { origin in
            let count = sources.filter { records[$0.id]?.result == .failed && (records[$0.id]?.origin ?? .unknown) == origin }.count
            return count == 0 ? nil : (origin, count)
        }
    }
    func counts(_ sources: [MangaSourceReference]) -> Counts {
        sources.reduce(into: Counts()) { counts, source in
            switch records[source.id]?.result {
            case .read: counts.read += 1
            case .failed: counts.failed += 1
            case .verification: counts.verification += 1
            case nil: counts.unchecked += 1
            }
        }
    }

    /// What a report lists for one source; catalog checks report sources
    /// that are not installed.
    struct Subject: Equatable {
        let id: String, name: String, language: String
    }

    static func report(_ sources: [MangaSourceReference], records: [String: MangaSourceCheckRecord],
                       app: String, now: Date = Date()) -> String {
        report(subjects: sources.map { Subject(id: $0.id, name: $0.name, language: $0.language) }, records: records, app: app, now: now)
    }

    /// A plain-text summary to share: failures first, grouped by who can fix
    /// them, with the step and the error, then sources that need
    /// verification, then the ones that read.
    static func report(subjects sources: [Subject], records: [String: MangaSourceCheckRecord],
                       app: String, title: String = "source check", now: Date = Date()) -> String {
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted)
        let stamp = Date.FormatStyle(date: .abbreviated, time: .shortened)
        func name(_ source: Subject) -> String {
            let version = records[source.id]?.extensionVersion.map { ", v\($0)" } ?? ""
            let date = records[source.id].map { Calendar.current.isDate($0.checkedAt, inSameDayAs: now) ? "" : ", checked \($0.checkedAt.formatted(day))" } ?? ""
            return "\(source.name) (\(source.language)\(version)\(date))"
        }
        func section(_ title: String, _ result: MangaSourceCheckRecord.Result?, line: (Subject, MangaSourceCheckRecord?) -> String) -> [String] {
            let matching = sources.filter { records[$0.id]?.result == result }
            guard !matching.isEmpty else { return [] }
            return ["", "\(title) (\(matching.count))"] + matching.map { "• " + line($0, records[$0.id]) }
        }
        let read = sources.filter { records[$0.id]?.result == .read }.count
        let checked = sources.filter { records[$0.id] != nil }.count
        var lines = ["\(app) · \(title) · \(now.formatted(stamp))",
                     "\(read) of \(checked) checked sources read a chapter end to end."]
        // Failures grouped by who can fix them, AniNext's own first.
        let failed = sources.filter { records[$0.id]?.result == .failed }
        for origin in MangaFailureOrigin.allCases {
            let matching = failed.filter { (records[$0.id]?.origin ?? .unknown) == origin }
            guard !matching.isEmpty else { continue }
            lines += ["", "Failed — \(origin.title) (\(matching.count))", origin.explanation]
            lines += matching.map { source in
                let record = records[source.id]
                return "• \(name(source)) — \(record?.stage ?? "Check"): \(record?.detail ?? "")"
            }
        }
        lines += section("Needs website verification", .verification) { source, record in
            "\(name(source)) — \(record?.stage ?? "Check")"
        }
        lines += section("Read", .read) { source, _ in name(source) }
        lines += section("Not checked", nil) { source, _ in "\(source.name) (\(source.language))" }
        return lines.joined(separator: "\n")
    }
}

/// Runs the source check over a list of sources and shows where each stopped.
struct MangaSourceBatchCheckView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    let sources: [MangaSourceReference]
    @StateObject private var batch = MangaSourceBatchCheck()
    @State private var confirming = false

    private var appName: String {
        let info = Bundle.main.infoDictionary
        return "AniNext \(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        let counts = batch.counts(sources)
        Form {
            Section {
                Text("Reads one series from each source the way the reader does: popular list, series and chapters, the oldest chapter's pages and its first image, then runs a search. One source at a time with a short pause between, about six requests each. It stops if you leave this screen.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if batch.running {
                    ProgressView(value: Double(batch.checked), total: Double(max(batch.total, 1))) {
                        Text("Checking \(min(batch.checked + 1, batch.total)) of \(batch.total)")
                    }.accessibilityIdentifier("source-check-all-progress")
                    Button("Stop", role: .destructive) { batch.stop() }.accessibilityIdentifier("source-check-all-stop")
                } else {
                    Button(counts.unchecked == sources.count ? "Check \(sources.count == 1 ? "1 source" : "\(sources.count) sources")" : "Check all again") {
                        if sources.count > 20 { confirming = true } else { start() }
                    }.disabled(sources.isEmpty).accessibilityIdentifier("source-check-all-run")
                    let unread = sources.filter { batch.records[$0.id].map { $0.result != .read } ?? false }
                    if !unread.isEmpty {
                        Button(unread.count == 1 ? "Check the 1 that did not read" : "Check the \(unread.count) that did not read") {
                            start(unread)
                        }.accessibilityIdentifier("source-check-all-retry")
                    }
                }
            }
            if counts.unchecked < sources.count {
                Section {
                    LabeledContent("Read", value: "\(counts.read)")
                    LabeledContent("Failed", value: "\(counts.failed)")
                    ForEach(batch.failures(sources), id: \.0) { origin, count in
                        LabeledContent(origin.title, value: "\(count)").font(.subheadline).padding(.leading, 16)
                            .accessibilityIdentifier("source-check-all-origin-\(origin.rawValue)")
                    }
                    LabeledContent("Needs verification", value: "\(counts.verification)")
                    if counts.unchecked > 0 { LabeledContent("Not checked", value: "\(counts.unchecked)") }
                    MangaCheckReportActions(name: "AniNext source check", identifier: "source-check-all") {
                        MangaSourceBatchCheck.report(sources, records: batch.records, app: appName)
                    }
                } header: { Text("Results") } footer: {
                    Text("Failures are grouped by who can fix them: AniNext, the website, or the extension itself. Results stay on this device. Save to Files keeps a copy in the Files app under AniNext › Check results. Sharing sends a text list of source names, versions and errors, nothing from your library.")
                }
            }
            if counts.verification > 0 {
                Section {
                    Text("Open each source marked with a shield, tap the globe button and complete the website's check, then check again.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Sources") {
                ForEach(sources) { source in row(source) }
            }
        }.scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle("Check sources").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Check \(sources.count) sources?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Check \(sources.count) sources") { start() }
            } message: {
                Text("This sends about \(sources.count * 6) requests to \(sources.count) websites, one source at a time. Narrow the list with the language chips or search on the sources page to check fewer.")
            }
            .onDisappear { batch.stop() }
    }

    private func start(_ list: [MangaSourceReference]? = nil) {
        batch.start(list ?? sources, using: extensions) { [extensions] source in
            extensions.installed(source.extensionID)?.descriptor.versionName
        }
    }

    private func row(_ source: MangaSourceReference) -> some View {
        let record = batch.records[source.id]
        let isCurrent = batch.current == source.id
        let content = HStack(alignment: .firstTextBaseline, spacing: 12) {
            Group {
                if isCurrent { ProgressView() }
                else {
                    switch record?.result {
                    case .read: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                    case .verification: Image(systemName: "shield.lefthalf.filled").foregroundStyle(.orange)
                    case nil: Image(systemName: "circle").foregroundStyle(.secondary)
                    }
                }
            }.frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(source.name).foregroundStyle(Color.primary)
                    Text(source.language.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
                if let line = detail(record) {
                    Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
        }
        return Group {
            if batch.running { content }
            else { NavigationLink { MangaSourceCheckView(source: source) } label: { content } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("source-check-all-\(source.sourceID)")
        .accessibilityValue(isCurrent ? "Checking" : label(record))
    }
    private func detail(_ record: MangaSourceCheckRecord?) -> String? {
        guard let record else { return nil }
        let when = record.checkedAt.formatted(.relative(presentation: .named))
        switch record.result {
        case .read: return "Read · \(record.detail) · \(when)"
        case .failed: return "\((record.origin ?? .unknown).title) · \(record.stage ?? "Check"): \(record.detail) · \(when)"
        case .verification: return "\(record.stage ?? "Check") asked for website verification · \(when)"
        }
    }
    private func label(_ record: MangaSourceCheckRecord?) -> String {
        switch record?.result {
        case .read: "Read"
        case .failed: "Failed"
        case .verification: "Needs verification"
        case nil: "Not checked"
        }
    }
}
