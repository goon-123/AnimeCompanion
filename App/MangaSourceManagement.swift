import SwiftUI
import AnimeCore

/// Every extension in one list: updates first, then what is installed, then
/// what the repository offers. Installed rows can be selected together to
/// update, turn off or remove at once. Rows are emitted one by one, so the
/// caller's lazy stack only builds what is visible.
struct MangaExtensionsPanel: View {
    @EnvironmentObject private var store: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    let query: String
    let language: String
    @Binding var selecting: Bool
    @Binding var selected: Set<String>
    @AppStorage("manga.extensions.filter") private var filter = Filter.all.rawValue
    @AppStorage("manga.extensions.hideKnownIssues") private var hideKnownIssues = false
    @State private var removing: InstalledMangaExtension?
    @State private var editingLanguages: InstalledMangaExtension?
    @State private var choosingLanguages: MangaExtensionDescriptor?
    @State private var removingRepository = false
    @State private var showingContentPreferences = false
    @State private var updateTask: Task<Void, Never>?

    enum Filter: String, CaseIterable {
        case all, installed, updates, available
        var label: String {
            switch self { case .all: "All"; case .installed: "Installed"; case .updates: "Updates"; case .available: "Available" }
        }
    }
    private var selectedFilter: Filter { Filter(rawValue: filter) ?? .all }
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }

    /// Installed extensions matching the search and language, updates first.
    static func installed(_ store: MangaExtensionStore, query: String, language: String, includeAdult: Bool) -> [InstalledMangaExtension] {
        store.state.installations
            .filter { $0.descriptor.matches(query: query, language: language, includeAdult: includeAdult) }
            .sorted { first, second in
                let a = store.update(for: first) != nil, b = store.update(for: second) != nil
                if a != b { return a }
                return first.descriptor.name.localizedStandardCompare(second.descriptor.name) == .orderedAscending
            }
    }
    private var installed: [InstalledMangaExtension] {
        let all = Self.installed(store, query: query, language: language, includeAdult: showMature)
        return selectedFilter == .updates ? all.filter { store.update(for: $0) != nil } : all
    }
    private var available: [MangaExtensionDescriptor] {
        (store.catalog?.extensions ?? []).filter { entry in
            store.installed(entry.id) == nil
                && entry.matches(query: query, language: language, includeAdult: showMature)
                && !(hideKnownIssues && MangaCompatibilityData.status(entry) == .knownIssue)
        }
    }
    private var updateable: [MangaExtensionDescriptor] { store.updates.filter { $0.supportsRuntime && (showMature || !$0.adult) } }

    var body: some View {
        let installed = self.installed
        let available = selectedFilter == .all || selectedFilter == .available ? self.available : []
        header(installedCount: Self.installed(store, query: query, language: language, includeAdult: showMature).count)
            .sheet(item: $editingLanguages) { entry in
                AppNavigationStack {
                    MangaLanguageSelectionView(name: entry.descriptor.name, languages: entry.availableLanguages,
                                               initial: entry.languages, confirmTitle: "Save") { languages in
                        Task { await store.setLanguages(entry.id, languages) }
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
            .sheet(isPresented: $showingContentPreferences) {
                AppNavigationStack {
                    MangaBakaContentSettingsView().toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showingContentPreferences = false } }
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
        if selectedFilter != .available {
            installedSection(installed)
        }
        if !available.isEmpty || selectedFilter == .available {
            sectionHeading(selectedFilter == .available ? "Available" : "Add from Keiyoushi", count: available.count)
                .padding(.top, 6)
            ForEach(available) { entry in availableRow(entry) }
            if available.isEmpty && store.catalog != nil {
                ContentUnavailableView("No extensions match", systemImage: "magnifyingglass",
                                       description: Text("Try another name or language, or check the filters."))
            }
        }
    }

    // MARK: Header

    @ViewBuilder private func header(installedCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MangaRepositoryCard(removing: $removingRepository)
            MangaExtensionStatus()
            if store.updatingAll {
                HStack {
                    ProgressView()
                    Text(store.updateProgress).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Stop") { updateTask?.cancel() }
                }.padding(14).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("manga-update-progress")
            } else if let progress = store.bulkProgress {
                HStack { ProgressView(); Text(progress).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading) }
                    .padding(14).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 16))
            } else if !updateable.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(MangaStyle.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(updateable.count == 1 ? "1 update ready" : "\(updateable.count) updates ready").font(.headline)
                        Text("Updated sources keep their settings and languages.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Update all") { updateTask = Task { await store.updateAll(includeAdult: showMature) } }
                        .buttonStyle(SheetTap(.borderedProminent)).disabled(store.busy).accessibilityIdentifier("manga-update-all")
                }.padding(14).background(MangaStyle.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            }
            if store.loading || (store.refreshing && store.catalog == nil) {
                ProgressView("Loading extensions…").frame(maxWidth: .infinity)
            }
            filterChips(installedCount: installedCount)
            HStack(spacing: 8) {
                NavigationLink { MangaCatalogCheckView() } label: {
                    Label("Check the catalog", systemImage: "stethoscope").font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6).background(MangaStyle.surface, in: Capsule())
                }.buttonStyle(.plain).disabled(store.catalog == nil).accessibilityIdentifier("manga-check-catalog")
                Spacer(minLength: 0)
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
    private func filterChips(installedCount: Int) -> some View {
        let counts: [Filter: Int] = [.installed: installedCount, .updates: updateable.count,
                                     .available: store.catalog == nil ? 0 : available.count]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases, id: \.rawValue) { option in
                    if option != .updates || (counts[.updates] ?? 0) > 0 {
                        Button { filter = option.rawValue; if option == .available { selecting = false } } label: {
                            HStack(spacing: 5) {
                                Text(option.label)
                                if let count = counts[option] { Text("\(count)").monospacedDigit().opacity(0.7) }
                            }.font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                                .background(selectedFilter == option ? MangaStyle.accent.opacity(0.22) : MangaStyle.surface, in: Capsule())
                                .foregroundStyle(selectedFilter == option ? MangaStyle.accent : Color.primary)
                        }.buttonStyle(.plain).accessibilityIdentifier("manga-extensions-filter-\(option.rawValue)")
                    }
                }
            }.padding(.horizontal, 1)
        }
    }

    // MARK: Installed

    @ViewBuilder private func installedSection(_ installed: [InstalledMangaExtension]) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(selectedFilter == .updates ? "Updates" : "Installed").font(.headline)
            Text("\(installed.count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            if !installed.isEmpty {
                Button(selecting ? "Done" : "Select") {
                    withAnimation(.snappy) { selecting.toggle(); if !selecting { selected = [] } }
                }.font(.subheadline.weight(.semibold)).accessibilityIdentifier("manga-extensions-select")
            }
        }
        if installed.isEmpty {
            ContentUnavailableView {
                Label(store.state.installations.isEmpty ? "No extensions yet" : "No extensions match", systemImage: "puzzlepiece.extension")
            } description: {
                Text(store.state.installations.isEmpty ? "Install one from the list below to start reading." : "Try another name or language.")
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(installed.enumerated()), id: \.element.id) { index, entry in
                    installedRow(entry)
                    if index < installed.count - 1 { Divider().padding(.leading, selecting ? 104 : 70) }
                }
            }.background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 18))
            if !selecting {
                Text("Tap Select to update, turn off or remove several at once.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func installedRow(_ entry: InstalledMangaExtension) -> some View {
        let update = store.update(for: entry)
        let isSelected = selected.contains(entry.id)
        let label = HStack(spacing: 12) {
            if selecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(isSelected ? MangaStyle.accent : .secondary).frame(width: 22)
            }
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
        return HStack(spacing: 10) {
            if selecting {
                Button {
                    if isSelected { selected.remove(entry.id) } else { selected.insert(entry.id) }
                } label: { label }.buttonStyle(SheetTap(.plain))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("manga-installed-" + entry.id)
            } else {
                PageLink { MangaExtensionDetailView(store: store, descriptor: entry.descriptor) } label: { label }
                    .buttonStyle(.plain).accessibilityIdentifier("manga-installed-" + entry.id)
                if store.installing == entry.id { ProgressView().frame(width: 44, height: 44) }
                else if let update {
                    Button("Update") { Task { await store.install(update) } }.buttonStyle(SheetTap(.borderedProminent)).controlSize(.small)
                        .disabled(store.busy || !update.supportsRuntime).accessibilityIdentifier("manga-update-" + entry.id)
                }
                Menu { menu(entry) } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Options for \(entry.descriptor.name)")
            }
        }.padding(.leading, 14).padding(.trailing, 4)
            .contextMenu { if !selecting { menu(entry) } }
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
        Button { selecting = true; selected = [entry.id] } label: { Label("Select", systemImage: "checkmark.circle") }
        Divider()
        Button(role: .destructive) { removing = entry } label: { Label("Remove", systemImage: "trash") }.disabled(store.busy)
    }
    private func summary(_ entry: InstalledMangaExtension) -> String {
        let count = entry.activeSources.count
        return [count == 1 ? "1 source" : "\(count) sources",
                MangaLanguages.summary(entry.activeSources.map(\.language)),
                "v" + entry.descriptor.versionName].joined(separator: " · ")
    }

    // MARK: Available

    private func availableRow(_ entry: MangaExtensionDescriptor) -> some View {
        HStack(spacing: 10) {
            PageLink { MangaExtensionDetailView(store: store, descriptor: entry) } label: {
                HStack(spacing: 12) {
                    MangaExtensionIcon(entry: entry, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.name).font(.body.weight(.semibold)).lineLimit(1)
                            if entry.adult { pill("18+", color: .red) }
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
                Button { install(entry) } label: { Label("Install", systemImage: "plus").labelStyle(.titleAndIcon) }
                    .buttonStyle(SheetTap(.bordered)).controlSize(.small)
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

    private func sectionHeading(_ title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
        }
    }
    private func pill(_ text: String, color: Color) -> some View {
        Text(text).font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule()).foregroundStyle(color)
    }
}

/// Actions for the selected installed extensions, shown at the bottom of the
/// sources page while selecting.
struct MangaExtensionSelectionBar: View {
    @EnvironmentObject private var store: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Binding var selecting: Bool
    @Binding var selected: Set<String>
    /// The installed extensions currently listed, for Select all.
    let visible: [String]
    @State private var confirmingRemove = false
    private var entries: [InstalledMangaExtension] { store.state.installations.filter { selected.contains($0.id) } }

    var body: some View {
        let entries = self.entries
        let updates = entries.filter { store.update(for: $0) != nil }
        let anyOn = entries.contains(where: \.enabled)
        VStack(spacing: 10) {
            HStack {
                Text(selected.isEmpty ? "Select extensions" : "\(selected.count) selected").font(.subheadline.weight(.semibold))
                Spacer()
                Button(selected.count == visible.count && !visible.isEmpty ? "Select none" : "Select all") {
                    selected = selected.count == visible.count ? [] : Set(visible)
                }.font(.subheadline).accessibilityIdentifier("manga-selection-all")
                Button("Done") { selecting = false; selected = [] }.font(.subheadline.weight(.semibold))
            }
            HStack(spacing: 10) {
                if !updates.isEmpty {
                    action("Update \(updates.count)", "arrow.down.circle") {
                        let ids = Set(updates.map(\.id))
                        Task { await store.updateAll(includeAdult: contentPreferences.mangaBakaContent.allowsMatureSources, only: ids) }
                    }
                }
                action(anyOn ? "Turn off" : "Turn on", anyOn ? "pause.circle" : "play.circle") {
                    let ids = entries.map(\.id)
                    Task { await store.setEnabled(ids, !anyOn) }
                }
                action("Remove", "trash", role: .destructive) { confirmingRemove = true }
                    .accessibilityIdentifier("manga-selection-remove")
            }.disabled(selected.isEmpty || store.busy)
        }.padding(14).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(MangaStyle.accent.opacity(0.2)))
            .padding(.horizontal, 14).padding(.bottom, 8)
            .confirmationDialog(entries.count == 1 ? "Remove 1 extension?" : "Remove \(entries.count) extensions?",
                                isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button(entries.count == 1 ? "Remove extension" : "Remove \(entries.count) extensions", role: .destructive) {
                    let ids = entries.map(\.id)
                    Task { await store.remove(ids); selected = []; selecting = false }
                }
            } message: {
                let sources = entries.reduce(0) { $0 + $1.activeSources.count }
                Text("This deletes \(entries.count == 1 ? "the extension" : "these extensions") and \(sources == 1 ? "its source" : "\(sources) sources") from this device. Reading history stays.")
            }
    }
    private func action(_ title: String, _ symbol: String, role: ButtonRole? = nil, perform: @escaping () -> Void) -> some View {
        Button(role: role, action: perform) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(.bordered).tint(role == .destructive ? .red : MangaStyle.accent)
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
