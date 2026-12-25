import SwiftUI
import AnimeCore

// Sources on iPhone: the list to pick from, a page to manage them and a page
// to add more. iPad keeps the page with everything on it.

/// How the iPhone lists its sources. Shares its key with iPad's groups.
private enum PhoneSourceOrder: String, CaseIterable {
    case alphabetical, recent, language, extensionPackage
    static let storageKey = "manga.sources.grouping"
    var label: String {
        switch self {
        case .alphabetical: return "By name"
        case .recent: return "Recently used"
        case .language: return "By language"
        case .extensionPackage: return "By extension"
        }
    }
}

struct PhoneSourcesView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("manga.sources.language") private var language = ""
    @AppStorage(PhoneSourceOrder.storageKey) private var order = PhoneSourceOrder.alphabetical.rawValue
    @State private var query = ""

    private var mature: Bool { preferences.mangaBakaContent.allowsMatureSources }
    private var allSources: [MangaSourceReference] { extensions.listedSources(mature: mature) }
    private var updateCount: Int { extensions.updates.filter { mature || !$0.adult }.count }

    var body: some View {
        let all = allSources, sources = shown(all), pinned = sources.filter { reading.state.pinnedSources.contains($0.id) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if !query.isEmpty { searchEverywhere }
                if updateCount > 0 && query.isEmpty { updates }
                if extensions.loading && all.isEmpty { ProgressView("Loading sources…").frame(maxWidth: .infinity).padding(.top, 30) }
                else if extensions.state.installations.isEmpty { none }
                else {
                    if !pinned.isEmpty && query.isEmpty { pins(pinned) }
                    list(sources, languages: MangaLanguages.options(all.map(\.language)))
                }
            }.padding(.horizontal, Spotlight.margin).padding(.top, 8).padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively).background(Theme.background.ignoresSafeArea())
        .accessibilityIdentifier("manga-sources")
        .navigationTitle("Sources").navigationBarTitleDisplayMode(.large).toolbar(.visible, for: .navigationBar).tint(Theme.accent)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search every source")
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .onSubmit(of: .search) { if !words.isEmpty { navigator?.open(MangaSearchRoute(titles: [words])) } }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                PageLink { PhoneAddSources() } label: { Label("Add sources", systemImage: "plus") }.accessibilityIdentifier("manga-sources-add")
                PageLink { PhoneManageSources() } label: { Label("Manage sources", systemImage: "ellipsis") }.accessibilityIdentifier("manga-sources-manage")
            }
        }
        .task {
            async let saved: Void = reading.load()
            async let packages: Void = extensions.load()
            async let linked: Void = links.load()
            _ = await (saved, packages, linked)
        }
        .refreshable { if extensions.state.repositoryAdded { await extensions.refresh() } }
        .alert("Manga", isPresented: Binding(get: { reading.error != nil }, set: { if !$0 { reading.error = nil } })) {
            Button("OK") { reading.error = nil }
        } message: { Text(reading.error ?? "") }
        .onChange(of: MangaLanguages.options(all.map(\.language))) { _, options in
            if !language.isEmpty && !options.isEmpty && !options.contains(MangaLanguages.base(language)) { language = "" }
        }
    }
    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func shown(_ all: [MangaSourceReference]) -> [MangaSourceReference] {
        all.filter { MangaLanguages.matches($0.language, filter: language) && (words.isEmpty || $0.name.localizedCaseInsensitiveContains(words)) }
    }

    // MARK: Above the list

    /// The field finds a source by name as it is typed in; this looks for the
    /// title in all of them.
    private var searchEverywhere: some View {
        NavigationLink(value: MangaSearchRoute(titles: [words])) {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").font(.title3).frame(width: 44).accessibilityHidden(true)
                Text("Search every source for “\(words)”").multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }.foregroundStyle(Theme.accent).padding(.horizontal, 12).frame(minHeight: 56).background(Theme.surface, in: card).contentShape(card)
        }.buttonStyle(.plain).accessibilityIdentifier("manga-discover-stories")
    }
    private var updates: some View {
        PageLink { PhoneManageSources() } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text(updateCount == 1 ? "1 update" : "\(updateCount) updates").frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }.padding(.horizontal, 16).frame(minHeight: 52).background(Theme.surface, in: card).contentShape(card)
        }.buttonStyle(.plain).accessibilityIdentifier("manga-sources-updates")
    }
    private var none: some View {
        ContentUnavailableView {
            Label("Add your first source", systemImage: "puzzlepiece.extension")
        } description: { Text("Install a manga or manhwa extension from Keiyoushi.") } actions: {
            PageLink { PhoneAddSources() } label: { Text("Add sources") }.buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
        }
    }
    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    // MARK: Pinned

    private func pins(_ sources: [MangaSourceReference]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pinned").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: textSize.isAccessibilitySize ? 2 : 4), spacing: 18) {
                ForEach(sources) { source in
                    NavigationLink(value: MangaSourceBrowseRoute(source: source)) {
                        VStack(spacing: 8) {
                            PhoneSourceIcon(source: source, size: 66)
                            Text(source.name).font(.footnote.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).contextMenu { PhoneSourceMenu(source: source, navigator: navigator) }
                        .accessibilityIdentifier("manga-pinned-\(source.sourceID)")
                }
            }
        }
    }

    // MARK: Every source

    private struct SourceGroup: Identifiable { let title: String; let items: [MangaSourceReference]; var id: String { title } }
    private func groups(_ sources: [MangaSourceReference]) -> [SourceGroup] {
        func grouped(_ key: (MangaSourceReference) -> String) -> [SourceGroup] {
            Dictionary(grouping: sources, by: key).map { SourceGroup(title: $0.key, items: $0.value) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        switch PhoneSourceOrder(rawValue: order) ?? .alphabetical {
        case .alphabetical: return [SourceGroup(title: "", items: sources)]
        case .recent:
            let places = Dictionary(reading.state.recentSources.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
            let used = sources.filter { places[$0.id] != nil }.sorted { (places[$0.id] ?? 0) < (places[$1.id] ?? 0) }
            return [SourceGroup(title: "", items: used + sources.filter { places[$0.id] == nil })]
        case .language: return grouped { MangaLanguages.name($0.language) }
        case .extensionPackage:
            let names = Dictionary(extensions.state.installations.map { ($0.id, $0.descriptor.name) }, uniquingKeysWith: { first, _ in first })
            return grouped { names[$0.extensionID] ?? $0.name }
        }
    }
    @ViewBuilder private func list(_ sources: [MangaSourceReference], languages: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("All sources").font(.title2.weight(.bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if languages.count > 1 {
                    Menu {
                        Picker("Language", selection: $language) {
                            Text("All languages").tag("")
                            ForEach(languages, id: \.self) { Text(MangaLanguages.name($0)).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(language.isEmpty ? "All languages" : MangaLanguages.name(language)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        }.foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Language").accessibilityValue(language.isEmpty ? "All languages" : MangaLanguages.name(language))
                        .accessibilityIdentifier("manga-source-language")
                }
            }
            if sources.isEmpty {
                ContentUnavailableView("No matching sources", systemImage: "magnifyingglass",
                    description: Text(words.isEmpty ? "Try another language, or turn a source on in Manage." : "No installed source is named “\(words)”."))
                if !language.isEmpty { Button("Show all languages") { language = "" }.frame(maxWidth: .infinity) }
            } else {
                ForEach(groups(sources)) { group in
                    if !group.title.isEmpty { Text(group.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 6) }
                    LazyVStack(spacing: 0) {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, source in
                            row(source).overlay(alignment: .bottom) { if index < group.items.count - 1 { Divider().padding(.leading, 74) } }
                        }
                    }.background(Theme.surface, in: card)
                }
                Text("Hold a source for pinning, settings and more.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
        }
    }
    private func row(_ source: MangaSourceReference) -> some View {
        NavigationLink(value: MangaSourceBrowseRoute(source: source)) {
            HStack(spacing: 14) {
                PhoneSourceIcon(source: source, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name).font(.body).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(MangaInstalledSourcesView.languageLabel(source.language)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        if source.adult { Text("18+").font(.caption.weight(.semibold)).foregroundStyle(.red) }
                        // Only what needs a word of warning.
                        if MangaCompatibilityData.status(source, extensions: extensions) == .knownIssue {
                            Label("Known issue", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).lineLimit(1)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if reading.state.pinnedSources.contains(source.id) { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Pinned") }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }.padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 62).contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { PhoneSourceMenu(source: source, navigator: navigator) }.accessibilityIdentifier("manga-source-\(source.sourceID)")
    }
}

extension MangaExtensionStore {
    /// Every source that is on, by name.
    func listedSources(mature: Bool) -> [MangaSourceReference] {
        state.installations.filter { $0.enabled && (mature || !$0.descriptor.adult) }
            .flatMap { entry in entry.activeSources.map { MangaSourceReference(installation: entry, source: $0) } }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.language < $1.language : order == .orderedAscending
            }
    }
}

struct PhoneSourceIcon: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    let source: MangaSourceReference
    let size: CGFloat
    var cornerRadius: CGFloat = 10
    var body: some View {
        if let entry = extensions.installed(source.extensionID)?.descriptor { MangaExtensionIcon(entry: entry, size: size, cornerRadius: cornerRadius) }
        else { Image(systemName: "book.closed").frame(width: size, height: size) }
    }
}

/// What holding a source offers.
struct PhoneSourceMenu: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    let source: MangaSourceReference
    /// Menus don't get the page's own environment.
    let navigator: StackNavigator?
    var body: some View {
        let pinned = reading.state.pinnedSources.contains(source.id)
        Button(pinned ? "Unpin" : "Pin to top", systemImage: pinned ? "pin.slash" : "pin") { Task { await reading.pin(source) } }
        if let entry = extensions.installed(source.extensionID) {
            Button("Settings and languages", systemImage: "gearshape") { navigator?.open { MangaExtensionDetailView(store: extensions, descriptor: entry.descriptor) } }
            Button("Check that it works", systemImage: "stethoscope") { navigator?.open { MangaSourceBatchCheckView(sources: [source]) } }
            Button("Turn off \(entry.descriptor.name)", systemImage: "pause.circle") { Task { await extensions.setEnabled(entry.id, false) } }.disabled(extensions.busy)
        }
        if let url = URL(string: source.homeURL), url.scheme == "https" { Link(destination: url) { Label("Open website", systemImage: "safari") } }
        Divider()
        Button("Manage sources", systemImage: "puzzlepiece.extension") { navigator?.open { PhoneManageSources() } }
    }
}

// MARK: Manage

/// Updates, what is installed and the tools, as plain rows.
struct PhoneManageSources: View {
    @EnvironmentObject private var store: MangaExtensionStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    @AppStorage(PhoneSourceOrder.storageKey) private var order = PhoneSourceOrder.alphabetical.rawValue
    @State private var query = ""
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var removing: InstalledMangaExtension?
    @State private var editingLanguages: InstalledMangaExtension?
    @State private var removingRepository = false
    @State private var updateTask: Task<Void, Never>?
    private var mature: Bool { preferences.mangaBakaContent.allowsMatureSources }

    var body: some View {
        let installed = MangaExtensionsPanel.installed(store, query: query, language: "", includeAdult: mature)
        let updates = installed.filter { store.update(for: $0) != nil }
        List {
            status
            if !updates.isEmpty && !selecting { updateSection(updates) }
            installedSection(installed)
            if !selecting && query.isEmpty { tools; repository }
        }
        .scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
        .accessibilityIdentifier("manga-manage")
        .navigationTitle("Manage sources").navigationBarTitleDisplayMode(.inline).tint(Theme.accent)
        .searchable(text: $query, prompt: "Find an installed source")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { PageLink { PhoneAddSources() } label: { Label("Add sources", systemImage: "plus") } } }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                MangaExtensionSelectionBar(selecting: $selecting, selected: $selected, visible: installed.map(\.id)).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selecting)
        .onChange(of: store.state.installations.map(\.id)) { _, ids in selected.formIntersection(ids) }
        .task { await store.load() }
        .refreshable { if store.state.repositoryAdded { await store.refresh() } }
        .onDisappear { updateTask?.cancel() }
        .sheet(item: $editingLanguages) { entry in
            AppNavigationStack {
                MangaLanguageSelectionView(name: entry.descriptor.name, languages: entry.availableLanguages, initial: entry.languages, confirmTitle: "Save") { languages in
                    Task { await store.setLanguages(entry.id, languages) }
                }
            }
        }
        .confirmationDialog("Remove \(removing?.descriptor.name ?? "extension")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { entry in
            Button("Remove", role: .destructive) { Task { await store.remove(entry.id) } }
        } message: { entry in
            Text(entry.activeSources.count == 1 ? "This deletes the extension and its source from this device. Reading history stays."
                 : "This deletes the extension and its \(entry.activeSources.count) sources from this device. Reading history stays.")
        }
    }

    // MARK: Updates

    @ViewBuilder private var status: some View {
        if store.updatingAll {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(store.updateProgress).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Stop") { updateTask?.cancel() }.buttonStyle(.borderless)
                }.accessibilityElement(children: .contain).accessibilityIdentifier("manga-update-progress")
            }.listRowBackground(Theme.surface)
        } else if let progress = store.bulkProgress {
            Section { HStack(spacing: 12) { ProgressView(); Text(progress).font(.subheadline) } }.listRowBackground(Theme.surface)
        }
        if store.notice != nil || store.error != nil { Section { MangaExtensionStatus().buttonStyle(.borderless) }.listRowBackground(Theme.surface) }
        if store.loading { Section { HStack(spacing: 12) { ProgressView(); Text("Loading extensions…") } }.listRowBackground(Theme.surface) }
    }
    private func updateSection(_ updates: [InstalledMangaExtension]) -> some View {
        Section {
            ForEach(updates) { entry in
                HStack(spacing: 12) {
                    MangaExtensionIcon(entry: entry.descriptor, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.descriptor.name).lineLimit(1)
                        if let update = store.update(for: entry) { Text("\(entry.descriptor.versionName) to \(update.versionName)").font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if store.installing == entry.id { ProgressView() }
                    else if let update = store.update(for: entry) {
                        Button("Update") { Task { await store.install(update) } }.buttonStyle(.borderless).foregroundStyle(Theme.accent)
                            .disabled(store.busy || !update.supportsRuntime).accessibilityIdentifier("manga-update-" + entry.id)
                    }
                }.accessibilityElement(children: .contain)
            }
        } header: {
            header("Updates") {
                Button("Update all") { updateTask = Task { await store.updateAll(includeAdult: mature) } }.disabled(store.busy).accessibilityIdentifier("manga-update-all")
            }
        }.listRowBackground(Theme.surface)
    }
    private func header<Action: View>(_ title: String, @ViewBuilder action: () -> Action) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            action().font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
        }.textCase(nil)
    }

    // MARK: Installed

    private func installedSection(_ installed: [InstalledMangaExtension]) -> some View {
        Section {
            ForEach(installed) { row($0) }
            if installed.isEmpty { Text(store.state.installations.isEmpty ? "Nothing is installed yet. Add a source to start reading." : "No installed source matches.").foregroundStyle(.secondary) }
        } header: {
            header("Installed") {
                if !installed.isEmpty {
                    Button(selecting ? "Done" : "Select") { selecting.toggle(); if !selecting { selected = [] } }.accessibilityIdentifier("manga-extensions-select")
                }
            }
        } footer: {
            if !selecting { Text("The three dots turn a source off, choose its languages, open its settings or website, or remove it.") }
        }.listRowBackground(Theme.surface)
    }
    private func row(_ entry: InstalledMangaExtension) -> some View {
        let isSelected = selected.contains(entry.id)
        return HStack(spacing: 8) {
            Button {
                if !selecting { settings(entry) } else if isSelected { selected.remove(entry.id) } else { selected.insert(entry.id) }
            } label: {
                HStack(spacing: 12) {
                    if selecting {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isSelected ? Theme.accent : Color.secondary)
                    }
                    MangaExtensionIcon(entry: entry.descriptor, size: 36).opacity(entry.enabled ? 1 : 0.4)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.descriptor.name).foregroundStyle(Color.primary).lineLimit(1)
                        Text(summary(entry)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(isSelected ? .isSelected : []).accessibilityIdentifier("manga-installed-" + entry.id)
            if !selecting {
                Menu { menu(entry) } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(width: 44, height: 40).contentShape(Rectangle())
                }.buttonStyle(.borderless).accessibilityLabel("Options for \(entry.descriptor.name)")
            }
        }
    }
    private func summary(_ entry: InstalledMangaExtension) -> String {
        [entry.enabled ? nil : "Off", MangaLanguages.summary(entry.activeSources.map(\.language)), entry.activeSources.count > 1 ? "\(entry.activeSources.count) sources" : nil,
         entry.descriptor.adult ? "18+" : nil].compactMap { $0 }.joined(separator: " · ")
    }
    private func settings(_ entry: InstalledMangaExtension) { navigator?.open { MangaExtensionDetailView(store: store, descriptor: entry.descriptor) } }
    @ViewBuilder private func menu(_ entry: InstalledMangaExtension) -> some View {
        if let update = store.update(for: entry) {
            Button("Update to \(update.versionName)", systemImage: "arrow.down.circle") { Task { await store.install(update) } }.disabled(store.busy || !update.supportsRuntime)
        }
        Button(entry.enabled ? "Turn off" : "Turn on", systemImage: entry.enabled ? "pause.circle" : "play.circle") {
            Task { await store.setEnabled(entry.id, !entry.enabled) }
        }.disabled(store.busy)
        if entry.availableLanguages.count > 1 { Button("Choose languages…", systemImage: "globe") { editingLanguages = entry }.disabled(store.busy) }
        Button("Settings", systemImage: "gearshape") { settings(entry) }
        if let url = entry.sources.lazy.compactMap({ URL(string: $0.homeURL) }).first(where: { $0.scheme == "https" }) {
            Link(destination: url) { Label("Open website", systemImage: "safari") }
        }
        Button("Select", systemImage: "checkmark.circle") { selecting = true; selected = [entry.id] }
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive) { removing = entry }.disabled(store.busy)
    }

    // MARK: Tools

    private var tools: some View {
        Section("Tools") {
            PageLink { MangaSourceBatchCheckView(sources: store.listedSources(mature: mature)) } label: { Text("Check that sources work") }
                .disabled(store.state.installations.isEmpty).accessibilityIdentifier("manga-check-sources")
            Picker("Order", selection: $order) { ForEach(PhoneSourceOrder.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) } }.accessibilityIdentifier("manga-source-grouping")
            PageLink { MangaBakaContentSettingsView().toolbar(.visible, for: .navigationBar) } label: { LabeledContent("Content ratings", value: preferences.mangaBakaContent.summary) }
            NavigationLink("Reading history", value: MangaReadingDestination.history)
            PageLink { MangaCatalogCheckView() } label: { Text("Check the whole catalog") }.disabled(store.catalog == nil).accessibilityIdentifier("manga-check-catalog")
        }.listRowBackground(Theme.surface)
    }
    private var repository: some View {
        Section { MangaRepositoryCard(removing: $removingRepository).buttonStyle(.borderless) }
            .listRowInsets(EdgeInsets()).listRowBackground(Theme.surface)
            .confirmationDialog("Remove Keiyoushi repository?", isPresented: $removingRepository, titleVisibility: .visible) {
                Button("Remove repository", role: .destructive) { Task { await store.removeRepository() } }
            } message: { Text("Installed extensions stay on this device. Add the repository again to install more or get updates.") }
    }
}

// MARK: Add

/// Everything the repository offers, one tap to add.
struct PhoneAddSources: View {
    @EnvironmentObject private var store: MangaExtensionStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    @AppStorage("manga.extensions.hideKnownIssues") private var hideKnownIssues = false
    @AppStorage("manga.extensions.testedOnly") private var testedOnly = false
    @State private var language = MangaLanguages.base(Locale.preferredLanguages.first ?? "en")
    @State private var query = ""
    @State private var choosingLanguages: MangaExtensionDescriptor?
    @State private var removingRepository = false
    /// Added while this page is open. They stay in place with a check mark.
    @State private var added: Set<String> = []
    private var mature: Bool { preferences.mangaBakaContent.allowsMatureSources }
    private enum Filter: String { case any, tested, noIssues }
    private var filter: Binding<Filter> {
        Binding(get: { testedOnly ? .tested : hideKnownIssues ? .noIssues : .any }, set: { testedOnly = $0 == .tested; hideKnownIssues = $0 == .noIssues })
    }
    private func available(_ language: String) -> [MangaExtensionDescriptor] {
        (store.catalog?.extensions ?? []).filter { entry in
            guard store.installed(entry.id) == nil || added.contains(entry.id), entry.matches(query: query, language: language, includeAdult: mature) else { return false }
            guard testedOnly || hideKnownIssues else { return true }
            let status = MangaCompatibilityData.status(entry)
            return testedOnly ? status == .tested || status == .testedEarlier : status != .knownIssue
        }
    }

    var body: some View {
        let languages = MangaLanguages.options((store.catalog?.extensions ?? []).flatMap(\.languages))
        // The phone's own language to begin with, where the repository has it.
        let chosen = languages.contains(language) ? language : ""
        let entries = available(chosen)
        List {
            if store.notice != nil || store.error != nil { Section { MangaExtensionStatus().buttonStyle(.borderless) }.listRowBackground(Theme.surface) }
            if !store.state.repositoryAdded {
                Section { MangaRepositoryCard(removing: $removingRepository).buttonStyle(.borderless) }.listRowInsets(EdgeInsets()).listRowBackground(Theme.surface)
            }
            if store.catalog != nil {
                Section { ForEach(entries) { row($0) } } header: {
                    HStack(spacing: 10) {
                        Menu {
                            Picker("Language", selection: $language) {
                                Text("All languages").tag("")
                                ForEach(languages, id: \.self) { Text(MangaLanguages.name($0)).tag($0) }
                            }
                        } label: { capsule(chosen.isEmpty ? "All languages" : MangaLanguages.name(chosen)) }.accessibilityIdentifier("manga-add-language")
                        Menu {
                            Picker("Sources", selection: filter) {
                                Text("Any source").tag(Filter.any)
                                Text("Tested only").tag(Filter.tested)
                                Text("Hide known issues").tag(Filter.noIssues)
                            }
                            Divider()
                            Button("Content preferences", systemImage: "eye") { navigator?.open { MangaBakaContentSettingsView().toolbar(.visible, for: .navigationBar) } }
                        } label: { capsule(filter.wrappedValue == .tested ? "Tested" : filter.wrappedValue == .noIssues ? "No known issues" : "Any source") }
                            .accessibilityIdentifier("manga-add-filters")
                        Spacer(minLength: 0)
                    }.textCase(nil).listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 12, trailing: 0))
                } footer: {
                    if !entries.isEmpty { Text("Tested means AniNext read a chapter with that version. Websites can still change.") }
                }.listRowBackground(Theme.surface)
                if entries.isEmpty {
                    Section {
                        ContentUnavailableView("No sources match", systemImage: "magnifyingglass", description: Text("Try another name or language, or check the filters."))
                    }.listRowBackground(Color.clear)
                }
            } else if store.loading || store.refreshing {
                Section { ProgressView("Loading extensions…").frame(maxWidth: .infinity) }.listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
        .accessibilityIdentifier("manga-add")
        .navigationTitle("Add sources").navigationBarTitleDisplayMode(.inline).tint(Theme.accent)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a source by name")
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .task { await store.load() }
        .refreshable { if store.state.repositoryAdded { await store.refresh() } }
        .sheet(item: $choosingLanguages) { entry in
            AppNavigationStack {
                MangaLanguageSelectionView(name: entry.name, languages: entry.selectableLanguages, initial: MangaLanguageSelectionView.suggested(for: entry.selectableLanguages),
                                           confirmTitle: "Install") { languages in
                    added.insert(entry.id)
                    Task { await store.install(entry, languages: languages) }
                }
            }
        }
    }
    private func capsule(_ title: String) -> some View {
        HStack(spacing: 6) { Text(title).lineLimit(1); Image(systemName: "chevron.down").font(.caption.weight(.semibold)) }
            .font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).padding(.horizontal, 14).frame(minHeight: 40).background(Theme.surface, in: Capsule()).contentShape(Capsule())
    }
    private func row(_ entry: MangaExtensionDescriptor) -> some View {
        HStack(spacing: 8) {
            Button { navigator?.open { MangaExtensionDetailView(store: store, descriptor: entry) } } label: {
                HStack(spacing: 12) {
                    MangaExtensionIcon(entry: entry, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.name).foregroundStyle(Color.primary).lineLimit(1)
                        Text(detail(entry)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Shows its sources")
            if store.installing == entry.id { ProgressView().frame(minWidth: 44) }
            else if store.installed(entry.id) != nil { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).frame(minWidth: 44).accessibilityLabel("Added") }
            else {
                Button("Add") { add(entry) }.buttonStyle(.borderless).foregroundStyle(Theme.accent).fontWeight(.medium).frame(minWidth: 44, minHeight: 40)
                    .disabled(store.busy || !entry.supportsRuntime).accessibilityLabel("Add \(entry.name)").accessibilityIdentifier("manga-install-" + entry.id)
            }
        }
    }
    private func detail(_ entry: MangaExtensionDescriptor) -> String {
        [MangaLanguages.summary(entry.languages), entry.supportsRuntime ? MangaCompatibilityData.status(entry)?.label.lowercased() : "needs a newer AniNext", entry.adult ? "18+" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }
    /// A source with several languages asks which to keep first.
    private func add(_ entry: MangaExtensionDescriptor) {
        if entry.selectableLanguages.count > 1 { choosingLanguages = entry }
        else { added.insert(entry.id); Task { await store.install(entry) } }
    }
}
