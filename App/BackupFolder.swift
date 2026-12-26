import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AnimeCore

struct BackupFile: Identifiable, Equatable, Sendable {
    let url: URL
    let date: Date
    let size: Int
    var id: String { url.lastPathComponent }
    var kind: BackupFiles.Kind? { BackupFiles.Kind(fileName: id) }
    var title: String {
        switch kind {
        case .automatic: return "Daily backup"
        case .manual: return "Backup"
        case .beforeRestore: return "Before the last restore"
        case nil: return url.deletingPathExtension().lastPathComponent
        }
    }
}

/// Backups in AniNext's own folder: Files, On My iPhone, AniNext, Backups.
/// Nothing here depends on how the app was signed.
actor BackupFolder {
    private let lifetime = AppDataSession()
    private let directory: URL
    init(directory: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(BackupFiles.folderName, isDirectory: true)) { self.directory = directory }

    func files() -> [BackupFile] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return urls.filter { $0.pathExtension.lowercased() == "json" }.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return BackupFile(url: url, date: values.contentModificationDate ?? .distantPast, size: values.fileSize ?? 0)
        }.sorted { $0.date > $1.date }
    }
    @discardableResult
    func save(_ backup: DeviceSyncBackup, as kind: BackupFiles.Kind) throws -> [BackupFile] {
        let data = try DeviceSyncCoding.encode(backup)
        guard data.count <= DeviceSyncCoding.maximumBytes else { throw DeviceSyncError.tooLarge }
        try lifetime.perform { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        try lifetime.write(data, to: directory.appendingPathComponent(BackupFiles.name(kind, at: backup.createdAt)))
        for name in BackupFiles.surplus(files().map(\.id)) { try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }
        return files()
    }
    func remove(_ file: BackupFile) throws -> [BackupFile] {
        try lifetime.perform { try FileManager.default.removeItem(at: file.url) }
        return files()
    }
    /// `copied` files were copied into AniNext by the picker and are deleted once read.
    func read(_ url: URL, copied: Bool) throws -> DeviceSyncBackup {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
            if copied { try? FileManager.default.removeItem(at: url) }
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= DeviceSyncCoding.maximumBytes else { throw DeviceSyncError.tooLarge }
        return try DeviceSyncBackup.read(Data(contentsOf: url))
    }
}

/// A backup that was opened and waits for the person's choice.
struct OpenedBackup: Identifiable {
    let id = UUID()
    let name: String
    let backup: DeviceSyncBackup
}

/// Shows what a backup holds, and restores the parts that are left on.
struct RestoreBackupView: View {
    @EnvironmentObject private var sync: DeviceSyncStore
    @Environment(\.dismiss) private var dismiss
    let opened: OpenedBackup
    @State private var parts = Set(DeviceSyncBackupPart.allCases)
    @State private var restoring = false
    @State private var failure: String?
    private var backup: DeviceSyncBackup { opened.backup }
    var body: some View {
        AppNavigationStack {
            Form {
                Section {
                    LabeledContent("Made", value: backup.createdAt.formatted(date: .abbreviated, time: .shortened))
                    if let device = backup.device { LabeledContent("On", value: device) }
                    if let version = backup.appVersion { LabeledContent("AniNext", value: version) }
                } footer: { Text(opened.name) }
                Section {
                    if let payload = try? DeviceSyncPayload(values: backup.values) {
                        part(.library, "Library", detail: library(payload), symbol: "books.vertical")
                        part(.sources, "Sources", detail: count(payload.extensions.count, "extension") + ", pinned sources", symbol: "puzzlepiece.extension")
                        part(.settings, "Settings", detail: "Theme, layouts, Home, feeds and reader", symbol: "slider.horizontal.3")
                    }
                } header: { Text("Restore") } footer: {
                    Text("What the backup has replaces the same thing on this device. Everything else stays. AniNext makes a backup of this device first.")
                }
                if backup.skipped > 0 {
                    Section { Label("\(count(backup.skipped, "entry", "entries")) from another version can't be used and will be left out.", systemImage: "info.circle").font(.footnote) }
                }
                if restoring {
                    Section { HStack(spacing: 12) { ProgressView(); Text(sync.message ?? "Restoring…").foregroundStyle(.secondary) } }
                }
                if let failure { Section { Label(failure, systemImage: "exclamationmark.circle").foregroundStyle(.orange).accessibilityIdentifier("backup-restore-error") } }
            }
            .navigationTitle("Restore backup").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(restoring) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Restore") { restore() }.disabled(restoring || parts.isEmpty || !sync.ready || sync.syncing).accessibilityIdentifier("backup-restore-confirm")
                }
            }
        }.interactiveDismissDisabled(restoring)
    }
    private func part(_ part: DeviceSyncBackupPart, _ title: String, detail: String, symbol: String) -> some View {
        Toggle(isOn: Binding(get: { parts.contains(part) }, set: { if $0 { parts.insert(part) } else { parts.remove(part) } })) {
            Label { VStack(alignment: .leading, spacing: 2) { Text(title); Text(detail).font(.footnote).foregroundStyle(.secondary) } } icon: { Image(systemName: symbol) }
        }.disabled(restoring).accessibilityIdentifier("backup-part-" + part.rawValue)
    }
    private func library(_ payload: DeviceSyncPayload) -> String {
        [count(payload.reading.records.count, "manga title"), count(payload.categories.categories.count, "category", "categories"),
         count(payload.links.links.count, "MangaBaka link"), "progress"].joined(separator: ", ")
    }
    private func count(_ value: Int, _ one: String, _ many: String? = nil) -> String { "\(value) \(value == 1 ? one : many ?? one + "s")" }
    private func restore() {
        restoring = true; failure = nil
        Task {
            failure = await sync.restore(backup, parts: parts)
            restoring = false
            if failure == nil { dismiss() }
        }
    }
}

extension View {
    /// Asks about a backup opened from the list, the picker or another app.
    func asksAboutOpenedBackups(when shown: Bool) -> some View { modifier(OpenedBackupQuestions(shown: shown)) }
}
private struct OpenedBackupQuestions: ViewModifier {
    @EnvironmentObject private var sync: DeviceSyncStore
    let shown: Bool
    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { shown ? sync.opened : nil }, set: { if $0 == nil, shown { sync.opened = nil } })) { RestoreBackupView(opened: $0) }
            .alert("Couldn't open this backup", isPresented: Binding(get: { shown && sync.openError != nil }, set: { if !$0, shown { sync.openError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(sync.openError ?? "") }
    }
}
/// Settings asks about backups itself while it is open.
struct OutsideBackups: ViewModifier {
    @ObservedObject var settings: SettingsPresentationState
    func body(content: Content) -> some View { content.asksAboutOpenedBackups(when: !settings.isPresented) }
}
