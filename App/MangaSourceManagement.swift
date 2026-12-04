import SwiftUI
import AnimeCore

/// The repository, every installed extension and their updates, managed in
/// place: update, choose languages, turn off or remove from the row's menu or
/// with a long press.
struct MangaManageExtensionsPanel: View {
    @EnvironmentObject private var store: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    let query: String
    let language: String
    let onAdd: () -> Void
    @State private var removing: InstalledMangaExtension?
    @State private var editingLanguages: InstalledMangaExtension?
    @State private var removingRepository = false
    @State private var updateTask: Task<Void, Never>?
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var installed: [InstalledMangaExtension] {
        store.state.installations
            .filter { $0.descriptor.matches(query: query, language: language, includeAdult: showMature) }
            .sorted { first, second in
                let a = store.update(for: first) != nil, b = store.update(for: second) != nil
                if a != b { return a }
                return first.descriptor.name.localizedStandardCompare(second.descriptor.name) == .orderedAscending
            }
    }
    private var updateable: [MangaExtensionDescriptor] { store.updates.filter { $0.supportsRuntime && (showMature || !$0.adult) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MangaRepositoryCard(removing: $removingRepository)
            MangaExtensionStatus()
            if store.updatingAll {
                HStack {
                    ProgressView()
                    Text(store.updateProgress).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Stop") { updateTask?.cancel() }
                }.padding(14).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("manga-update-progress")
            } else if !updateable.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(MangaStyle.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(updateable.count == 1 ? "1 update ready" : "\(updateable.count) updates ready").font(.headline)
                        Text("Updated sources keep their settings and languages.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Update all") { updateTask = Task { await store.updateAll(includeAdult: showMature) } }
                        .buttonStyle(.borderedProminent).disabled(store.busy).accessibilityIdentifier("manga-update-all")
                }.padding(14).background(MangaStyle.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Installed extensions").font(.headline)
                Text("\(installed.count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button(action: onAdd) { Label("Add", systemImage: "plus") }.font(.subheadline.weight(.semibold))
            }
            if installed.isEmpty {
                ContentUnavailableView {
                    Label(store.state.installations.isEmpty ? "No extensions yet" : "No extensions match", systemImage: "puzzlepiece.extension")
                } description: {
                    Text(store.state.installations.isEmpty ? "Add an extension from Keiyoushi to start reading." : "Try another name or language.")
                } actions: { Button("Add sources", action: onAdd).buttonStyle(.borderedProminent) }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(installed.enumerated()), id: \.element.id) { index, entry in
                        row(entry)
                        if index < installed.count - 1 { Divider().padding(.leading, 70) }
                    }
                }.background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 18))
                Text("Touch and hold an extension for more options.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(item: $editingLanguages) { entry in
            AppNavigationStack {
                MangaLanguageSelectionView(name: entry.descriptor.name, languages: entry.availableLanguages,
                                           initial: entry.languages, confirmTitle: "Save") { languages in
                    Task { await store.setLanguages(entry.id, languages) }
                }
            }
        }
        .confirmationDialog("Remove \(removing?.descriptor.name ?? "extension")?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { entry in
            Button("Remove extension", role: .destructive) { Task { await store.remove(entry.id) } }
        } message: { entry in
            Text(entry.activeSources.count == 1 ? "This deletes the extension and its source from this device."
                 : "This deletes the extension and its \(entry.activeSources.count) sources from this device.")
        }
        .confirmationDialog("Remove Keiyoushi repository?", isPresented: $removingRepository) {
            Button("Remove repository", role: .destructive) { Task { await store.removeRepository() } }
        } message: { Text("Installed extensions stay on this device. Add the repository again to install more or get updates.") }
        .onDisappear { updateTask?.cancel() }
    }

    private func row(_ entry: InstalledMangaExtension) -> some View {
        let update = store.update(for: entry)
        return HStack(spacing: 10) {
            NavigationLink { MangaExtensionDetailView(store: store, descriptor: entry.descriptor) } label: {
                HStack(spacing: 12) {
                    MangaExtensionIcon(entry: entry.descriptor, size: 44).opacity(entry.enabled ? 1 : 0.4)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.descriptor.name).font(.body.weight(.semibold)).lineLimit(1)
                            if update != nil { pill("Update", color: MangaStyle.accent) }
                            if !entry.enabled { pill("Off", color: .secondary) }
                            if entry.descriptor.adult { pill("18+", color: .red) }
                        }
                        Text(summary(entry)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("manga-installed-" + entry.id)
            if store.installing == entry.id { ProgressView().frame(width: 44, height: 44) }
            else if let update {
                Button("Update") { Task { await store.install(update) } }.buttonStyle(.borderedProminent).controlSize(.small)
                    .disabled(store.busy || !update.supportsRuntime).accessibilityIdentifier("manga-update-" + entry.id)
            }
            Menu { menu(entry) } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Options for \(entry.descriptor.name)")
        }.padding(.leading, 14).padding(.trailing, 4)
            .contextMenu { menu(entry) }
    }
    @ViewBuilder private func menu(_ entry: InstalledMangaExtension) -> some View {
        if let update = store.update(for: entry) {
            Button { Task { await store.install(update) } } label: { Label("Update to \(update.versionName)", systemImage: "arrow.down.circle") }
                .disabled(store.busy || !update.supportsRuntime)
        }
        if entry.availableLanguages.count > 1 {
            Button { editingLanguages = entry } label: { Label("Choose languages…", systemImage: "globe") }.disabled(store.busy)
        }
        Button { Task { await store.setEnabled(entry.id, !entry.enabled) } } label: {
            Label(entry.enabled ? "Turn off" : "Turn on", systemImage: entry.enabled ? "pause.circle" : "play.circle")
        }.disabled(store.busy)
        if let url = entry.sources.lazy.compactMap({ URL(string: $0.homeURL) }).first(where: { $0.scheme == "https" }) {
            Link(destination: url) { Label("Open website", systemImage: "safari") }
        }
        Divider()
        Button(role: .destructive) { removing = entry } label: { Label("Remove", systemImage: "trash") }.disabled(store.busy)
    }
    private func summary(_ entry: InstalledMangaExtension) -> String {
        let count = entry.activeSources.count
        return [count == 1 ? "1 source" : "\(count) sources",
                MangaLanguages.summary(entry.activeSources.map(\.language)),
                "v" + entry.descriptor.versionName].joined(separator: " · ")
    }
    private func pill(_ text: String, color: Color) -> some View {
        Text(text).font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule()).foregroundStyle(color)
    }
}

/// Every extension in the repository that is not installed yet. Rows are
/// emitted one by one so the caller's lazy stack only builds what is visible.
struct MangaAddExtensionsPanel: View {
    @EnvironmentObject private var store: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    let query: String
    let language: String
    @State private var choosingLanguages: MangaExtensionDescriptor?
    @State private var showingContentPreferences = false
    @AppStorage("manga.extensions.hideKnownIssues") private var hideKnownIssues = false
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var available: [MangaExtensionDescriptor] {
        (store.catalog?.extensions ?? []).filter { entry in
            store.installed(entry.id) == nil
                && entry.matches(query: query, language: language, includeAdult: showMature)
                && !(hideKnownIssues && MangaCompatibilityData.status(entry) == .knownIssue)
        }
    }

    var body: some View {
        let rows = available
        header(count: rows.count)
            .sheet(isPresented: $showingContentPreferences) {
                AppNavigationStack {
                    MangaBakaContentSettingsView().toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showingContentPreferences = false } }
                    }
                }
            }
            .sheet(item: $choosingLanguages) { descriptor in
                AppNavigationStack {
                    MangaLanguageSelectionView(name: descriptor.name, languages: descriptor.selectableLanguages,
                                               initial: MangaLanguageSelectionView.suggested(for: descriptor.selectableLanguages),
                                               confirmTitle: "Install") { languages in
                        Task { await store.install(descriptor, languages: languages) }
                    }
                }
            }
        ForEach(rows) { entry in row(entry) }
        if rows.isEmpty && store.catalog != nil {
            ContentUnavailableView("No extensions match", systemImage: "magnifyingglass",
                                   description: Text("Try another name or language, or check the filters."))
        }
    }

    @ViewBuilder private func header(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !store.state.repositoryAdded { MangaRepositoryCard(removing: .constant(false)) }
            MangaExtensionStatus()
            if store.loading || (store.refreshing && store.catalog == nil) {
                ProgressView("Loading extensions…").frame(maxWidth: .infinity)
            }
            if store.catalog != nil {
                HStack(alignment: .firstTextBaseline) {
                    Text("Available").font(.headline)
                    Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Toggle("Hide sources with known issues", isOn: $hideKnownIssues)
                        Button { showingContentPreferences = true } label: { Label("Content preferences", systemImage: "eye") }
                    } label: {
                        Label("Filters", systemImage: "line.3.horizontal.decrease").font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6).background(MangaStyle.surface, in: Capsule())
                    }.accessibilityIdentifier("manga-add-filters")
                }
            }
        }
    }
    private func row(_ entry: MangaExtensionDescriptor) -> some View {
        HStack(spacing: 10) {
            NavigationLink { MangaExtensionDetailView(store: store, descriptor: entry) } label: {
                HStack(spacing: 12) {
                    MangaExtensionIcon(entry: entry, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.name).font(.body.weight(.semibold)).lineLimit(1)
                            if entry.adult {
                                Text("18+").font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.red.opacity(0.16), in: Capsule()).foregroundStyle(.red)
                            }
                        }
                        HStack(spacing: 6) {
                            if let status = MangaCompatibilityData.status(entry) { MangaCompatibilityBadge(status: status, compact: true) }
                            Text(MangaLanguages.summary(entry.sources.map(\.language)) + " · v" + entry.versionName)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if store.installing == entry.id { ProgressView().frame(width: 72) }
            else {
                Button("Install") { install(entry) }.buttonStyle(.bordered).controlSize(.small)
                    .disabled(store.busy || !entry.supportsRuntime).accessibilityIdentifier("manga-install-" + entry.id)
            }
        }.padding(12).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 16))
            .contextMenu {
                Button { install(entry) } label: { Label("Install", systemImage: "plus.circle") }
                    .disabled(store.busy || !entry.supportsRuntime)
                if let url = entry.sources.lazy.compactMap({ URL(string: $0.homeURL) }).first(where: { $0.scheme == "https" }) {
                    Link(destination: url) { Label("Open website", systemImage: "safari") }
                }
            }
    }
    /// Multi-language packages ask which languages to keep first.
    private func install(_ entry: MangaExtensionDescriptor) {
        if entry.selectableLanguages.count > 1 { choosingLanguages = entry }
        else { Task { await store.install(entry) } }
    }
}

/// The single repository all extensions come from.
struct MangaRepositoryCard: View {
    @EnvironmentObject private var store: MangaExtensionStore
    @Binding var removing: Bool
    @State private var link = "https://keiyoushi.github.io"
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "shippingbox.fill").font(.title3).foregroundStyle(MangaStyle.accent)
                    .frame(width: 44, height: 44).background(MangaStyle.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keiyoushi repository").font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                if store.state.repositoryAdded {
                    if store.refreshing { ProgressView().frame(width: 44, height: 44) }
                    else {
                        Button { Task { await store.refresh() } } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                        }.disabled(store.busy).accessibilityLabel("Check for updates").accessibilityIdentifier("manga-refresh")
                    }
                    Menu {
                        Link(destination: URL(string: "https://keiyoushi.github.io")!) { Label("Keiyoushi website", systemImage: "safari") }
                        Button(role: .destructive) { removing = true } label: { Label("Remove repository", systemImage: "trash") }
                            .disabled(store.busy)
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                        .accessibilityLabel("Repository options")
                }
            }
            if !store.state.repositoryAdded {
                Text("All extensions come from one repository. Add it once to browse, install and update sources. No server is needed.")
                    .font(.subheadline).foregroundStyle(.secondary)
                TextField("Repository link", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(.URL).textFieldStyle(.roundedBorder).accessibilityIdentifier("manga-repository-link")
                Button { Task { await store.refresh(link: link) } } label: {
                    Label("Add Keiyoushi repository", systemImage: "plus.circle").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).disabled(store.busy || link.isEmpty).accessibilityIdentifier("manga-add-repository")
            }
        }.padding(14).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 18))
    }
    private var subtitle: String {
        guard store.state.repositoryAdded else { return "Not added" }
        var parts = ["keiyoushi.github.io"]
        if let count = store.catalog?.extensions.count { parts.append("\(count.formatted()) extensions") }
        if let date = store.lastRefresh { parts.append("checked " + date.formatted(.relative(presentation: .named))) }
        return parts.joined(separator: " · ")
    }
}

/// The store's latest notice or error, with retry.
struct MangaExtensionStatus: View {
    @EnvironmentObject private var store: MangaExtensionStore
    var body: some View {
        if let notice = store.notice {
            Label(notice, systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(MangaStyle.accent)
        }
        if let error = store.error {
            VStack(alignment: .leading, spacing: 10) {
                Label("Extension action couldn't finish", systemImage: "exclamationmark.triangle").font(.headline)
                Text(error).font(.subheadline).textSelection(.enabled)
                HStack {
                    Button("Retry") { Task { if store.unreadableState { await store.retryLoad() } else { await store.refresh() } } }
                        .disabled(store.busy)
                    Spacer()
                    Button("Dismiss") { store.error = nil }
                }
            }.foregroundStyle(.orange).padding(14).background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
