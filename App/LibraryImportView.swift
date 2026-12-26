import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AnimeCore

// MARK: Model

/// Choose a Tachimanga backup, preview what it adds, import it, and undo if needed.
@MainActor
final class LibraryImportModel: ObservableObject {
    enum Phase: Equatable { case choosing, reading, preview, importing, done, failed(String) }

    static let contentTypes: [UTType] = [UTType(filenameExtension: "tachibk"), UTType(filenameExtension: "tmb"),
                                         .gzip, .zip, .archive, .data, .content].compactMap { $0 }

    @Published var phase = Phase.choosing
    @Published var options = LibraryImportOptions()
    @Published private(set) var fileName = ""
    @Published private(set) var backup: TachimangaBackup?
    @Published private(set) var plan: LibraryImportPlan?
    @Published private(set) var undo: LibraryImportUndo?
    @Published private(set) var undone = false

    /// `copied` files were copied into AniNext by the picker and are deleted once read.
    func open(_ url: URL, copied: Bool = false, reading: MangaReadingStore, categories: SavedCategoryStore, extensions: MangaExtensionStore) async {
        fileName = url.lastPathComponent
        phase = .reading
        undone = false
        let access = url.startAccessingSecurityScopedResource()
        defer {
            if access { url.stopAccessingSecurityScopedResource() }
            if copied { try? FileManager.default.removeItem(at: url) }
        }
        do {
            let backup = try await Task.detached(priority: .userInitiated) { try TachimangaBackupReader.read(url) }.value
            await reading.load()
            await extensions.load(refreshCatalog: false)
            if extensions.catalog == nil, extensions.state.repositoryAdded { await extensions.refresh(quiet: true) }
            self.backup = backup
            options = LibraryImportOptions()
            rebuild(reading: reading, categories: categories, extensions: extensions)
            phase = .preview
        } catch {
            phase = .failed((error as? LocalizedError)?.errorDescription ?? "This backup couldn't be read. Export it again from Tachimanga and try once more.")
        }
    }

    func fail(_ error: Error) {
        phase = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
    }

    /// Recomputes the preview against the library and installed sources as they are now.
    func rebuild(reading: MangaReadingStore, categories: SavedCategoryStore, extensions: MangaExtensionStore) {
        guard let backup else { return }
        let sources = LibraryImportSources(installations: extensions.state.installations, catalog: extensions.catalog?.extensions ?? [])
        plan = LibraryImportPlan(backup: backup, records: reading.state.records, categories: categories.value, sources: sources)
        let ids = Set(plan?.items.map(\.id) ?? [])
        options.excluded.formIntersection(ids)
    }

    func run(reading: MangaReadingStore, categories: SavedCategoryStore, links: MangaSourceLinkStore, account: MangaBakaStore) async {
        guard let plan, phase == .preview else { return }
        phase = .importing
        let before = categories.value
        guard var undo = await reading.importLibrary(plan, options: options) else {
            phase = .failed(reading.error ?? "Your library couldn't be saved. Nothing was changed.")
            return
        }
        let assigned = categories.importBackup(plan, options: options)
        // Series linked as another source share their categories.
        for ids in undo.result.sourceLinks { categories.merge(ids) }
        undo.categories = before
        undo.result.categoriesCreated = assigned.created
        undo.result.categorized = assigned.assigned
        if options.links, account.connected, let accountID = account.profile?.id {
            await links.load()
            let imported = Set(undo.result.imported)
            for link in plan.links {
                guard let item = plan.items.first(where: { $0.id == link.backupID }), let title = item.title, imported.contains(title.id) else { continue }
                let target = MangaSourceLinkTarget(accountID: accountID, seriesID: link.seriesID, title: link.title,
                                                   searchTitles: LibraryImportModel.unique([link.title, item.series.title]))
                // An existing link is the person's choice; never replace it.
                guard links.link(for: target) == nil else { continue }
                if await links.setSource(title, for: target) { undo.links.append(target); undo.result.linked += 1 }
            }
        }
        self.undo = undo
        phase = .done
    }

    func revert(reading: MangaReadingStore, categories: SavedCategoryStore, links: MangaSourceLinkStore, extensions: MangaExtensionStore) async {
        guard let undo else { return }
        phase = .importing
        _ = await reading.undoImport(undo)
        if let previous = undo.categories { categories.restore(previous) }
        for target in undo.links { await links.setSource(nil, for: target) }
        self.undo = nil
        undone = true
        rebuild(reading: reading, categories: categories, extensions: extensions)
        phase = .preview
    }

    func reset() {
        backup = nil; plan = nil; undo = nil; undone = false; fileName = ""; options = LibraryImportOptions(); phase = .choosing
    }

    static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    static func language(_ code: String?) -> String? {
        guard let code, !code.isEmpty else { return nil }
        if code == "all" { return "Multilingual" }
        return Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code.uppercased()
    }
}

// MARK: Screen

struct LibraryImportView: View {
    /// Shows Close/Done when presented on its own, not when pushed from Settings.
    var presented = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var categories: SavedCategoryStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var account: MangaBakaStore
    @StateObject private var model = LibraryImportModel()

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch model.phase {
            case .choosing: LibraryImportIntro { choose() }.transition(.opacity)
            case .reading: working("Reading your backup…", detail: model.fileName)
            case .preview:
                if let plan = model.plan {
                    LibraryImportPreview(model: model, plan: plan, choose: { choose() }) {
                        Task { await model.run(reading: reading, categories: categories, links: links, account: account) }
                    }.transition(.opacity)
                }
            case .importing: working("Bringing your library over…", detail: "Nothing in AniNext is removed or replaced.")
            case .done:
                if let undo = model.undo, let plan = model.plan {
                    LibraryImportDone(model: model, plan: plan, undo: undo, finish: { dismiss() }) {
                        Task { await model.revert(reading: reading, categories: categories, links: links, extensions: extensions) }
                    }.transition(.opacity)
                }
            case .failed(let message): failure(message).transition(.opacity)
            }
        }
        .animation(AppMotion.content(reduceMotion), value: model.phase)
        .navigationTitle("Import from Tachimanga")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if presented {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.phase == .done ? "Done" : "Close") { dismiss() }
                        .disabled(model.phase == .importing)
                }
            }
        }
        .interactiveDismissDisabled(model.phase == .importing || model.phase == .reading)
        .onChange(of: extensions.state.installations.map(\.id)) { _, _ in
            if model.phase == .preview { model.rebuild(reading: reading, categories: categories, extensions: extensions) }
        }
        .accessibilityIdentifier("library-import")
    }

    /// The system document picker, presented by UIKit. SwiftUI's file importer
    /// never handed the chosen backup back from inside this sheet on the phone.
    private func choose() {
        BackupFilePicker.shared.present(types: LibraryImportModel.contentTypes) { url in
            guard let url else { return }
            Task { await model.open(url, copied: true, reading: reading, categories: categories, extensions: extensions) }
        }
    }

    private func working(_ title: String, detail: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Couldn't read this backup", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Choose another file") { model.reset(); choose() }.buttonStyle(.borderedProminent)
        }
    }
}

/// Picks one file with `UIDocumentPickerViewController`, copying it into AniNext.
/// Use this, not SwiftUI's `fileImporter`: that one didn't hand back the chosen
/// file, here and in Sync & backup. The copy also needs no lasting permission
/// outside the app, which some ways of signing it don't get.
@MainActor
final class BackupFilePicker: NSObject, UIDocumentPickerDelegate {
    static let shared = BackupFilePicker()
    private var completion: ((URL?) -> Void)?

    /// A folder can't be copied, so it is opened where it is.
    func present(types: [UTType], copies: Bool = true, completion: @escaping (URL?) -> Void) {
        guard let top = Self.topController() else { completion(nil); return }
        finish(nil)
        self.completion = completion
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: copies)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        #if DEBUG
        // A UI test starts in AniNext's own backups.
        if ProcessInfo.processInfo.arguments.contains("--ui-backup-picker") {
            picker.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(BackupFiles.folderName)
        }
        #endif
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls.first) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }

    private func finish(_ url: URL?) {
        let done = completion
        completion = nil
        done?(url)
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first,
              var top = window.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

/// The import screen in its own navigation stack, for sheets.
struct LibraryImportSheet: View {
    var body: some View { AppNavigationStack { LibraryImportView() } }
}

// MARK: Intro

private struct LibraryImportIntro: View {
    let choose: () -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 12) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 74, height: 74)
                        .background(LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: Theme.accent.opacity(0.3), radius: 14, y: 6)
                        .accessibilityHidden(true)
                    Text("Bring your Tachimanga library").font(.title2.bold()).multilineTextAlignment(.center)
                    Text("Saved series, reading progress, categories and bookmarks join what's already in AniNext. You'll see everything before it's imported.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding(.top, 12)

                VStack(spacing: 0) {
                    format("doc.zipper", "Full backup (.tmb)", "From Tachimanga's Backup & restore. Includes full chapter lists, history and tracking.")
                    Divider().padding(.leading, 60)
                    format("doc", "Library backup (.tachibk)", "The portable format Tachimanga also exports. Includes progress and categories.")
                }.libraryImportCard()

                Button(action: choose) {
                    Label("Choose backup file", systemImage: "folder").font(.headline).frame(maxWidth: .infinity).frame(minHeight: 50)
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("library-import-choose")

                Label {
                    Text("AniNext reads only your library. A .tmb also holds your Tachimanga account; it's never read, and the copy AniNext makes is deleted right after. Keep backup files private.")
                } icon: { Image(systemName: "lock.shield").foregroundStyle(.green) }
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
    }
    private func format(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32).background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }.padding(14)
    }
}

// MARK: Preview

private struct LibraryImportPreview: View {
    @ObservedObject var model: LibraryImportModel
    let plan: LibraryImportPlan
    let choose: () -> Void
    let confirm: () -> Void
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var contentPreferences: AppStore
    @State private var confirming = false

    private var chosen: [LibraryImportPlan.Item] { plan.selected(model.options) }
    private var newCount: Int { chosen.filter { $0.action != .update && !links($0) }.count }
    private var linkCount: Int { chosen.filter(links).count }
    private func links(_ item: LibraryImportPlan.Item) -> Bool { item.action == .duplicate && model.options.choice(for: item.id) == .link }
    private var updateCount: Int { chosen.filter { $0.action == .update }.count }
    private var readCount: Int { chosen.reduce(0) { $0 + $1.series.readCount } }
    private var newCategories: Int { plan.categories.filter { !$0.exists }.count }
    private var hiddenMature: Int {
        guard !contentPreferences.mangaBakaContent.allowsMatureSources else { return 0 }
        return chosen.filter { $0.title?.source.adult == true }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if model.undone {
                    Label("Import undone. Your library is back to how it was.", systemImage: "arrow.uturn.backward.circle.fill")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                }
                header
                stats
                options
                LibraryImportSourcesCard(plan: plan)
                NavigationLink { LibraryImportReview(model: model, plan: plan) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "list.bullet.rectangle").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(width: 32, height: 32).background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Review series").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text(model.options.excluded.isEmpty ? "Choose which of the \(plan.items.count) series to bring over"
                                 : "\(model.options.excluded.count) left out").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }.padding(14).contentShape(Rectangle())
                }.buttonStyle(.plain).libraryImportCard().accessibilityIdentifier("library-import-review")
                Label("Nothing in your library is removed or replaced. Read marks are kept, and the most recent page wins.",
                      systemImage: "checkmark.shield").font(.caption).foregroundStyle(.secondary)
            }.padding(20).padding(.bottom, 12).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .confirmationDialog("Import \(chosen.count) series?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Import \(chosen.count) series", action: confirm)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(summary)
        }
    }

    private var summary: String {
        var parts: [String] = []
        if newCount > 0 { parts.append("\(newCount) new") }
        if linkCount > 0 { parts.append("\(linkCount) linked as another source of a series you have") }
        if updateCount > 0 { parts.append("\(updateCount) merged with series you already have") }
        if model.options.categories && newCategories > 0 { parts.append("\(newCategories) new categor\(newCategories == 1 ? "y" : "ies")") }
        return parts.joined(separator: " · ") + ". You can undo right after."
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: plan.format == .tmb ? "doc.zipper" : "doc.fill")
                .font(.title3.weight(.semibold)).foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(model.fileName).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(plan.format.label + (plan.createdAt.map { " · " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Change", action: choose).font(.subheadline.weight(.semibold))
        }
    }

    private var stats: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
            LibraryImportStat(value: newCount, label: "New to AniNext", symbol: "plus.circle.fill", tint: Theme.accent)
            LibraryImportStat(value: updateCount, label: "Already here, merged", symbol: "arrow.triangle.merge", tint: .mint)
            LibraryImportStat(value: readCount, label: "Chapters read", symbol: "checkmark.circle.fill", tint: .green)
            LibraryImportStat(value: model.options.categories ? plan.categories.count : 0, label: newCategories > 0 ? "Categories · \(newCategories) new" : "Categories",
                              symbol: "folder.fill", tint: .orange)
        }
    }

    @ViewBuilder private var options: some View {
        let duplicates = plan.entries(.duplicate).count
        let history = plan.historyOnly.filter { $0.action != .duplicate }.count
        VStack(alignment: .leading, spacing: 10) {
            Text("What to bring over").font(.headline)
            VStack(spacing: 0) {
                LibraryImportToggle(title: "Categories", symbol: "folder", tint: .orange,
                                    detail: plan.categories.isEmpty ? "This backup has no categories"
                                        : plan.categories.map(\.name).prefix(4).joined(separator: ", ") + (plan.categories.count > 4 ? "…" : ""),
                                    isOn: $model.options.categories).disabled(plan.categories.isEmpty)
                if history > 0 {
                    Divider().padding(.leading, 60)
                    LibraryImportToggle(title: "Reading history", symbol: "clock.arrow.circlepath", tint: .blue,
                                        detail: "\(history) series you read but didn't add to your library. They stay out of Saved.",
                                        isOn: $model.options.includeHistory)
                }
                if duplicates > 0 {
                    Divider().padding(.leading, 60)
                    LibraryImportDuplicates(model: model, plan: plan, count: duplicates)
                }
                if !plan.links.isEmpty {
                    Divider().padding(.leading, 60)
                    LibraryImportToggle(title: "Link MangaBaka entries", symbol: "link", tint: .mint,
                                        detail: account.connected ? "Links \(plan.links.count) series to their MangaBaka page. This doesn't add them to your MangaBaka list: My Library → Local shows which are in it. Existing links stay."
                                            : "Connect MangaBaka to link \(plan.links.count) series to their MangaBaka page.",
                                        isOn: $model.options.links).disabled(!account.connected)
                }
            }.libraryImportCard()
            if hiddenMature > 0 {
                Text("\(hiddenMature) series are from mature sources and stay hidden until mature sources are turned on in Content preferences.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            Button { confirming = true } label: {
                Text(chosen.isEmpty ? "Nothing to import" : "Import \(chosen.count) series")
                    .font(.headline).frame(maxWidth: .infinity).frame(minHeight: 50)
            }.buttonStyle(.borderedProminent).disabled(chosen.isEmpty)
                .accessibilityIdentifier("library-import-confirm")
            let unavailable = plan.entries(.unavailable).count
            if unavailable > 0 {
                Text("\(unavailable) series can't come over: no extension reads their source.").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
        .frame(maxWidth: 720).frame(maxWidth: .infinity)
        .background(.bar)
    }
}

// MARK: Sources

/// Each backup source with how it reads in AniNext, and a way to install what's missing.
private struct LibraryImportSourcesCard: View {
    let plan: LibraryImportPlan
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @State private var installingAll = false
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var pending: [(id: String, adult: Bool)] {
        var seen = Set<String>()
        return plan.sources.compactMap { source -> (id: String, adult: Bool)? in
            guard case .installable(let id, _, let adult) = source.state, seen.insert(id).inserted, showMature || !adult else { return nil }
            return (id, adult)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Sources").font(.headline)
                Spacer()
                if pending.count > 1 {
                    Button(installingAll ? "Installing…" : "Install all (\(pending.count))") { Task { await installAll() } }.buttonStyle(SheetTap(.borderless))
                        .font(.subheadline.weight(.semibold)).disabled(installingAll || extensions.busy)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(plan.sources.enumerated()), id: \.element.id) { index, source in
                    if index > 0 { Divider().padding(.leading, 14) }
                    row(source)
                }
            }.libraryImportCard()
            if !extensions.state.repositoryAdded, !plan.installable.isEmpty || plan.sources.contains(where: { $0.state == .unavailable }) {
                Text("Add the extension repository in Sources to install missing sources.").font(.caption).foregroundStyle(.secondary)
            } else if plan.sources.contains(where: { $0.state == .unavailable }) {
                Text("Unavailable sources have no extension AniNext can install, so their series stay in your backup.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ source: LibraryImportPlan.Source) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(source.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(([LibraryImportModel.language(source.language)].compactMap { $0 } + ["\(source.count) series"]).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            state(source)
        }.padding(.horizontal, 14).padding(.vertical, 11)
    }

    @ViewBuilder private func state(_ source: LibraryImportPlan.Source) -> some View {
        switch source.state {
        case .installed:
            Label("Installed", systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(.green)
        case .languageOff(let id, let language):
            Button("Turn on \(LibraryImportModel.language(language) ?? language)") {
                Task {
                    guard let current = extensions.installed(id) else { return }
                    await extensions.setLanguages(id, (current.languages ?? Set(current.availableLanguages)).union([language]))
                }
            }.font(.caption.weight(.semibold)).buttonStyle(SheetTap(.bordered)).disabled(extensions.busy)
        case .installable(let id, _, let adult):
            if adult && !showMature {
                Text("Mature").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            } else if extensions.installing == id {
                ProgressView().controlSize(.small)
            } else {
                Button("Install") { Task { await install(id) } }
                    .font(.caption.weight(.semibold)).buttonStyle(SheetTap(.borderedProminent)).disabled(extensions.busy)
                    .accessibilityLabel("Install \(source.name)")
            }
        case .unavailable:
            Text("Unavailable").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    private func install(_ id: String) async {
        guard let descriptor = extensions.catalog?.extensions.first(where: { $0.id == id }) else { return }
        let needed = Set(plan.sources.compactMap { source -> String? in
            guard case .installable(let extensionID, _, _) = source.state, extensionID == id else { return nil }
            return source.language
        }).subtracting(["all"])
        await extensions.install(descriptor, languages: needed.isEmpty ? nil : needed)
    }

    private func installAll() async {
        installingAll = true
        defer { installingAll = false }
        for item in pending where extensions.installed(item.id) == nil { await install(item.id) }
    }
}

// MARK: Review

private struct LibraryImportReview: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @ObservedObject var model: LibraryImportModel
    let plan: LibraryImportPlan
    @State private var query = ""
    private let order: [LibraryImportPlan.Action] = [.add, .update, .duplicate, .unavailable]

    var body: some View {
        List {
            ForEach(order, id: \.self) { action in
                let items = plan.entries(action).filter { query.isEmpty || $0.series.title.localizedCaseInsensitiveContains(query) }
                if !items.isEmpty {
                    Section {
                        ForEach(items) { item in
                            if action == .duplicate { duplicateRow(item) } else { row(item, action: action) }
                        }
                    } header: {
                        Text(title(action) + " · \(items.count)")
                    } footer: {
                        Text(footer(action))
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Find a series")
        .navigationTitle("Review series").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Include all", systemImage: "checkmark.circle") { model.options.excluded = [] }
                    Button("Leave out all", systemImage: "circle") { model.options.excluded = Set(plan.items.map(\.id)) }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Select series")
            }
        }
    }

    private func row(_ item: LibraryImportPlan.Item, action: LibraryImportPlan.Action) -> some View {
        let enabled = action != .unavailable && (item.series.inLibrary || model.options.includeHistory || action == .duplicate)
        let included = enabled && !model.options.excluded.contains(item.id)
        return Button {
            guard enabled else { return }
            if model.options.excluded.contains(item.id) { model.options.excluded.remove(item.id) } else { model.options.excluded.insert(item.id) }
        } label: {
            HStack(spacing: 12) {
                cover(item).frame(width: 40, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.series.title).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                    Text(detail(item)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: included ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(included ? Theme.accent : Color.secondary.opacity(enabled ? 1 : 0.35))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled)
            .accessibilityAddTraits(included ? .isSelected : [])
    }

    /// A series already saved from another source: link it, add it separately or skip it.
    private func duplicateRow(_ item: LibraryImportPlan.Item) -> some View {
        let choice = model.options.excluded.contains(item.id) ? .skip : model.options.choice(for: item.id)
        let binding = Binding<LibraryImportOptions.DuplicateChoice>(get: { choice }, set: { value in
            model.options.excluded.remove(item.id)
            model.options.duplicateChoices[item.id] = value
        })
        return HStack(spacing: 12) {
            cover(item).frame(width: 40, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
                .opacity(choice == .skip ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.series.title).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                Text(duplicateDetail(item)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 6)
            Menu {
                Picker("For this series", selection: binding) {
                    Label("Link as another source", systemImage: "link").tag(LibraryImportOptions.DuplicateChoice.link)
                    Label("Add as a separate series", systemImage: "plus.square.on.square").tag(LibraryImportOptions.DuplicateChoice.separate)
                    Label("Skip", systemImage: "xmark.circle").tag(LibraryImportOptions.DuplicateChoice.skip)
                }
            } label: {
                HStack(spacing: 4) {
                    Text(Self.label(choice))
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(choice == .skip ? Color.secondary : Theme.accent)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background((choice == .skip ? Color.secondary : Theme.accent).opacity(0.12), in: Capsule())
            }
            .accessibilityLabel("\(item.series.title): \(Self.label(choice))")
        }
    }

    static func label(_ choice: LibraryImportOptions.DuplicateChoice) -> String {
        switch choice {
        case .link: return "Link"
        case .separate: return "Separate"
        case .skip: return "Skip"
        }
    }

    private func duplicateDetail(_ item: LibraryImportPlan.Item) -> String {
        if let twin = item.twinID.flatMap({ id in plan.items.first { $0.id == id } }) {
            return item.sourceName + " · also in this backup from " + twin.sourceName
        }
        if let existing = item.existingID.flatMap({ reading.record($0) }) {
            return item.sourceName + " · saved from " + existing.title.source.name
        }
        return item.sourceName + " · saved from another source"
    }

    @ViewBuilder private func cover(_ item: LibraryImportPlan.Item) -> some View {
        if let title = item.title { MangaCover(title: title, width: 40) }
        else { ZStack { Theme.surface; Image(systemName: "book.closed").foregroundStyle(.tertiary) } }
    }

    private func detail(_ item: LibraryImportPlan.Item) -> String {
        var parts = [item.sourceName]
        if item.series.readCount > 0 { parts.append("\(item.series.readCount) read") }
        if !item.series.inLibrary { parts.append("History") }
        if item.action == .update, item.newProgress > 0 { parts.append("+\(item.newProgress) progress") }
        return parts.joined(separator: " · ")
    }

    private func title(_ action: LibraryImportPlan.Action) -> String {
        switch action {
        case .add: return "New"
        case .update: return "Already in AniNext"
        case .duplicate: return "Saved from another source"
        case .unavailable: return "Can't import"
        }
    }

    private func footer(_ action: LibraryImportPlan.Action) -> String {
        switch action {
        case .add: return "Added to Saved with their progress. History-only series join Reading history instead."
        case .update: return "Progress, bookmarks and categories are merged in. Nothing already here changes."
        case .duplicate: return "Link joins the series you have as another source, so it stays one entry in Saved. Separate adds a second entry. Nothing you have is replaced."
        case .unavailable: return "No installed or installable extension reads these sources."
        }
    }
}

// MARK: Done

private struct LibraryImportDone: View {
    @ObservedObject var model: LibraryImportModel
    let plan: LibraryImportPlan
    let undo: LibraryImportUndo
    let finish: () -> Void
    let revert: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var confirmUndo = false
    /// A backup imported again adds nothing; say so instead of celebrating.
    private var unchanged: Bool {
        let result = undo.result
        return result.added + result.saved + result.progress + result.bookmarks + result.categorized + result.categoriesCreated
            + result.linked + result.joined == 0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark").font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 78, height: 78).background(Color.green.gradient, in: Circle())
                        .scaleEffect(appeared || reduceMotion ? 1 : 0.6).opacity(appeared ? 1 : 0)
                        .accessibilityHidden(true)
                    Text(unchanged ? "Already up to date" : "Library imported").font(.title2.bold())
                    Text(unchanged ? "Everything in this backup was already in AniNext." : "Your Tachimanga series are in My Library → Local.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding(.top, 10)
                .sensoryFeedback(.success, trigger: appeared)

                VStack(spacing: 0) {
                    line("plus.circle.fill", Theme.accent, "\(undo.result.added) added", undo.result.added)
                    line("arrow.triangle.merge", .mint, "\(undo.result.updated) merged with series you had", undo.result.updated)
                    line("square.stack.fill", .purple, "\(undo.result.joined) linked as another source", undo.result.joined)
                    line("checkmark.circle.fill", .green, "\(undo.result.progress) chapters of progress", undo.result.progress)
                    line("bookmark.fill", .orange, "\(undo.result.bookmarks) bookmarks", undo.result.bookmarks)
                    line("folder.fill", .orange, "\(undo.result.categorized) series sorted into categories" +
                         (undo.result.categoriesCreated > 0 ? " · \(undo.result.categoriesCreated) new" : ""), undo.result.categorized)
                    line("link", .mint, "\(undo.result.linked) linked to MangaBaka (not added to your list)", undo.result.linked)
                }.libraryImportCard()

                if plan.items.contains(where: { $0.needsInstall && undo.result.imported.contains($0.title?.id ?? "") }) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Some imported series need their source installed before they open.").font(.subheadline)
                        LibraryImportSourcesCard(plan: plan)
                    }
                }

                VStack(spacing: 10) {
                    Button(action: finish) { Text("Done").font(.headline).frame(maxWidth: .infinity).frame(minHeight: 50) }
                        .buttonStyle(.borderedProminent)
                    Button(role: .destructive) { confirmUndo = true } label: {
                        Label("Undo import", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity).frame(minHeight: 44)
                    }.buttonStyle(.bordered).accessibilityIdentifier("library-import-undo")
                }
            }.padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { appeared = true } }
        .confirmationDialog("Undo this import?", isPresented: $confirmUndo, titleVisibility: .visible) {
            Button("Undo import", role: .destructive, action: revert)
        } message: {
            Text("Series it added are removed, series it changed go back to how they were, and categories are restored.")
        }
    }

    @ViewBuilder private func line(_ symbol: String, _ tint: Color, _ text: String, _ value: Int) -> some View {
        if value > 0 {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 24)
                Text(text).font(.subheadline)
                Spacer()
            }.padding(.horizontal, 14).padding(.vertical, 12)
        }
    }
}

// MARK: Pieces

private struct LibraryImportStat: View {
    let value: Int
    let label: String
    let symbol: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                .frame(width: 30, height: 30).background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
            Text(value.formatted()).font(.title2.weight(.bold)).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .libraryImportCard()
        .accessibilityElement(children: .combine)
    }
}

/// What happens to series the person already has from another source:
/// link them, keep both, or skip them, for all at once or one by one.
private struct LibraryImportDuplicates: View {
    @ObservedObject var model: LibraryImportModel
    let plan: LibraryImportPlan
    let count: Int
    private typealias Choice = LibraryImportOptions.DuplicateChoice
    private var bulk: Binding<Choice> {
        Binding(get: { model.options.duplicates }, set: { value in
            withAnimation(.snappy) { model.options.duplicates = value; model.options.duplicateChoices = [:] }
        })
    }
    private var detail: String {
        switch model.options.duplicates {
        case .link: return "\(count) are saved already from another source. Each joins its series as another source, with its progress."
        case .separate: return "\(count) are added as their own series next to the ones you have."
        case .skip: return "\(count) are left out. The series you have stay as they are."
        }
    }
    private var custom: Int { model.options.duplicateChoices.filter { $0.value != model.options.duplicates }.count }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "square.on.square").font(.body.weight(.semibold)).foregroundStyle(.purple)
                    .frame(width: 32, height: 32).background(Color.purple.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Series you have from another source").font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
            }
            Picker("Series you have from another source", selection: bulk) {
                Text("Link all").tag(Choice.link)
                Text("Keep both").tag(Choice.separate)
                Text("Skip all").tag(Choice.skip)
            }
            .pickerStyle(.segmented).accessibilityIdentifier("library-import-duplicates")
            NavigationLink { LibraryImportReview(model: model, plan: plan) } label: {
                HStack(spacing: 4) {
                    Text(custom > 0 ? "\(custom) chosen one by one" : "Choose one by one")
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                }.font(.caption.weight(.semibold)).foregroundStyle(Theme.accent).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }
}

private struct LibraryImportToggle: View {
    let title: String
    let symbol: String
    let tint: Color
    let detail: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn.animation(.snappy)) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(tint)
                    .frame(width: 32, height: 32).background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.tint(Theme.accent).padding(.horizontal, 14).padding(.vertical, 11)
    }
}

private extension View {
    func libraryImportCard() -> some View {
        background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.border, lineWidth: 1).allowsHitTesting(false) }
    }
}
