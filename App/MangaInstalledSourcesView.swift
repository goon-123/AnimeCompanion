import SwiftUI
import AnimeCore

/// One page for sources. Sources: pinned favourites, recent sources, then
/// every source A–Z or grouped. Extensions: one list of updates, installed
/// extensions (select several to update, turn off or remove) and everything
/// the repository offers.
struct MangaInstalledSourcesView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var contentPreferences: AppStore
    let query: String
    @AppStorage("manga.sources.language") private var language = ""
    @AppStorage("manga.sources.tab") private var tab = Tab.read.rawValue

    enum Tab: String, CaseIterable { case read, extensions }
    /// Older builds stored "manage" or "add", both now the Extensions tab.
    private var selectedTab: Tab { tab == "manage" || tab == "add" ? .extensions : Tab(rawValue: tab) ?? .read }
    @State private var selecting = false
    @State private var selectedExtensions: Set<String> = []
    @AppStorage("manga.sources.grouping") private var grouping = Grouping.alphabetical.rawValue

    enum Grouping: String, CaseIterable {
        case alphabetical, language, extensionPackage
        var label: String {
            switch self { case .alphabetical: return "A–Z"; case .language: return "Language"; case .extensionPackage: return "Extension" }
        }
    }

    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var enabled: [InstalledMangaExtension] {
        extensions.state.installations.filter { $0.enabled && (showMature || !$0.descriptor.adult) }
    }
    private var allSources: [MangaSourceReference] {
        enabled.flatMap { entry in entry.activeSources.map { MangaSourceReference(installation: entry, source: $0) } }
    }
    private var languages: [String] { MangaLanguages.options(allSources.map(\.language)) }
    /// Languages offered by the chips on the current tab.
    private var tabLanguages: [String] {
        switch selectedTab {
        case .read: return allSources.map(\.language)
        case .extensions:
            return extensions.state.installations.flatMap { $0.activeSources.map(\.language) }
                + (extensions.catalog?.extensions ?? []).flatMap { $0.sources.map(\.language) }
        }
    }
    private var updateCount: Int { extensions.updates.filter { showMature || !$0.adult }.count }
    private var sources: [MangaSourceReference] {
        allSources.filter { MangaLanguages.matches($0.language, filter: language) &&
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.language < $1.language : order == .orderedAscending
            }
    }
    /// Names shared by several kept languages show a language badge to tell them apart.
    private var repeatedNames: Set<String> {
        var counts: [String: Int] = [:]
        for source in allSources { counts[source.name.lowercased(), default: 0] += 1 }
        return Set(counts.filter { $0.value > 1 }.keys)
    }
    private var pinned: [MangaSourceReference] { sources.filter { reading.state.pinnedSources.contains($0.id) } }
    private var recent: [MangaSourceReference] {
        Array(reading.state.recentSources.compactMap { id in
            sources.first { $0.id == id && !reading.state.pinnedSources.contains(id) }
        }.prefix(8))
    }
    private var remaining: [MangaSourceReference] { sources.filter { !reading.state.pinnedSources.contains($0.id) } }
    private var selectedGrouping: Grouping { Grouping(rawValue: grouping) ?? .alphabetical }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22, pinnedViews: []) {
                hero
                tabPicker
                MangaLanguageChips(selection: $language, codes: tabLanguages)
                switch selectedTab {
                case .read: readContent
                case .extensions:
                    MangaExtensionsPanel(query: query, language: language, selecting: $selecting, selected: $selectedExtensions)
                }
            }.padding(18).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            if selecting && selectedTab == .extensions {
                MangaExtensionSelectionBar(selecting: $selecting, selected: $selectedExtensions,
                    visible: MangaExtensionsPanel.installed(extensions, query: query, language: language, includeAdult: showMature).map(\.id))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selecting)
        .onChange(of: tab) { _, _ in selecting = false; selectedExtensions = [] }
        .onChange(of: extensions.state.installations.map(\.id)) { _, ids in selectedExtensions.formIntersection(ids) }
        .accessibilityIdentifier("manga-sources")
        .task { await extensions.load() }
        .onChange(of: MangaLanguages.options(tabLanguages)) { _, options in
            if !language.isEmpty && !options.isEmpty && !options.contains(MangaLanguages.base(language)) { language = "" }
        }
    }

    @ViewBuilder private var readContent: some View {
                searchCard
                if extensions.loading { ProgressView("Loading sources…").frame(maxWidth: .infinity).padding(.top, 30) }
                else if extensions.state.installations.isEmpty {
                    ContentUnavailableView {
                        Label("Add your first source", systemImage: "puzzlepiece.extension")
                    } description: { Text("Install a manga or manhwa extension from Keiyoushi.") }
                    actions: { Button("Add sources") { tab = Tab.extensions.rawValue }.buttonStyle(.borderedProminent) }
                } else {
                    if sources.isEmpty {
                        ContentUnavailableView("No matching sources", systemImage: "magnifyingglass",
                            description: Text(query.isEmpty ? "Try another language, or turn an extension on in Extensions." : "No source is named “\(query)”."))
                        if !language.isEmpty { Button("Show all languages") { language = "" }.frame(maxWidth: .infinity) }
                    } else {
                        checkCard
                        if !pinned.isEmpty { pinnedSection }
                        if !recent.isEmpty && query.isEmpty { recentSection }
                        allSection
                    }
                }
    }
    private var tabPicker: some View {
        Picker("Sources", selection: Binding(get: { selectedTab.rawValue }, set: { tab = $0 })) {
            Text("Sources").tag(Tab.read.rawValue)
            Text(updateCount > 0 ? "Extensions (\(updateCount))" : "Extensions").tag(Tab.extensions.rawValue)
        }.pickerStyle(.segmented).accessibilityIdentifier("manga-sources-tab")
    }

    // MARK: Header

    /// One line of totals, with a shortcut to updates when there are any.
    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(allSources.count) \(allSources.count == 1 ? "source" : "sources")").font(.title2.bold()).monospacedDigit()
                Text(heroDetail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if updateCount > 0 && selectedTab == .read {
                Button { tab = Tab.extensions.rawValue } label: {
                    Label(updateCount == 1 ? "1 update" : "\(updateCount) updates", systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(MangaStyle.accent.opacity(0.16), in: Capsule()).foregroundStyle(MangaStyle.accent)
                }.buttonStyle(.plain).accessibilityIdentifier("manga-sources-updates")
            }
        }
    }
    private var heroDetail: String {
        let languageCount = languages.count + (allSources.contains { $0.language == "all" } ? 1 : 0)
        return [enabled.count == 1 ? "1 extension" : "\(enabled.count) extensions",
                languageCount == 1 ? "1 language" : "\(languageCount) languages"].joined(separator: " · ")
    }
    private var searchCard: some View {
        NavigationLink(value: MangaSearchRoute(titles: [])) {
            HStack(spacing: 12) {
                Image(systemName: "sparkle.magnifyingglass").font(.title3)
                    .frame(width: 42, height: 42).background(MangaStyle.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Search every source").font(.headline)
                    Text("Find a title across \(allSources.count) sources at once").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.subheadline.bold())
            }.foregroundStyle(MangaStyle.accent).padding(14)
                .background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(MangaStyle.accent.opacity(0.18)))
        }.buttonStyle(.plain).accessibilityIdentifier("manga-discover-stories")
    }
    /// Checks the sources listed below (after language and search), one at a time.
    private var checkCard: some View {
        NavigationLink { MangaSourceBatchCheckView(sources: sources) } label: {
            HStack(spacing: 12) {
                Image(systemName: "stethoscope").font(.headline).foregroundStyle(MangaStyle.accent)
                    .frame(width: 32, height: 32).background(MangaStyle.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Check sources").font(.subheadline.weight(.semibold))
                    Text(sources.count == 1 ? "See whether this source reads" : "See which of these \(sources.count) sources read")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }.padding(12).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("manga-check-sources")
    }
    // MARK: Sections

    private var pinnedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Pinned", count: pinned.count)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 150), spacing: 10)], spacing: 10) {
                ForEach(pinned) { source in
                    NavigationLink { MangaSourceBrowseView(source: source) } label: {
                        VStack(spacing: 8) {
                            icon(source, size: 54)
                            Text(source.name).font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                            Text(Self.languageLabel(source.language)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth: .infinity).padding(.vertical, 14).padding(.horizontal, 6)
                            .background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(MangaStyle.accent.opacity(0.25)))
                    }.buttonStyle(.plain).contextMenu { menu(source) }
                        .accessibilityIdentifier("manga-source-\(source.sourceID)")
                }
            }
        }
    }
    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Jump back in", count: recent.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(recent) { source in
                        NavigationLink { MangaSourceBrowseView(source: source) } label: {
                            HStack(spacing: 10) {
                                icon(source, size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(source.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(Self.languageLabel(source.language)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 10).padding(.leading, 10).padding(.trailing, 16)
                                .background(MangaStyle.surface, in: Capsule())
                        }.buttonStyle(.plain).contextMenu { menu(source) }
                    }
                }.padding(.horizontal, 1)
            }
        }
    }
    @ViewBuilder private var allSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(pinned.isEmpty ? "All sources" : "More sources").font(.headline)
                Text("\(remaining.count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Picker("Group by", selection: $grouping) {
                        ForEach(Grouping.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                } label: {
                    Label(selectedGrouping.label, systemImage: "line.3.horizontal.decrease").font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6).background(MangaStyle.surface, in: Capsule())
                }.accessibilityLabel("Group sources").accessibilityIdentifier("manga-source-grouping")
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    if !group.title.isEmpty {
                        Text(group.title).font(.caption.weight(.bold)).foregroundStyle(.secondary).textCase(.uppercase).padding(.top, 6)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, source in
                            row(source)
                            if index < group.items.count - 1 { Divider().padding(.leading, 66) }
                        }
                    }.background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 18))
                }
            }
        }
    }
    private struct SourceGroup: Identifiable { let title: String; let items: [MangaSourceReference]; var id: String { title } }
    private var groups: [SourceGroup] {
        switch selectedGrouping {
        case .alphabetical:
            let grouped = Dictionary(grouping: remaining) { source -> String in
                guard let first = source.name.first else { return "#" }
                return first.isLetter ? String(first).uppercased() : "#"
            }
            if remaining.count < 12 { return [SourceGroup(title: "", items: remaining)] }
            return grouped.keys.sorted { $0 == "#" ? false : $1 == "#" ? true : $0 < $1 }.map { SourceGroup(title: $0, items: grouped[$0] ?? []) }
        case .language:
            let grouped = Dictionary(grouping: remaining) { MangaLanguages.name($0.language) }
            return grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { SourceGroup(title: $0, items: grouped[$0] ?? []) }
        case .extensionPackage:
            let names = Dictionary(uniqueKeysWithValues: enabled.map { ($0.id, $0.descriptor.name) })
            let grouped = Dictionary(grouping: remaining) { names[$0.extensionID] ?? $0.name }
            return grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { SourceGroup(title: $0, items: grouped[$0] ?? []) }
        }
    }
    private func row(_ source: MangaSourceReference) -> some View {
        let isPinned = reading.state.pinnedSources.contains(source.id)
        return HStack(spacing: 12) {
            NavigationLink { MangaSourceBrowseView(source: source) } label: {
                HStack(spacing: 12) {
                    icon(source, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(source.name).font(.body.weight(.semibold)).lineLimit(1)
                            if repeatedNames.contains(source.name.lowercased()) && source.language != "all" {
                                Text(source.language.uppercased()).font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(MangaStyle.accent.opacity(0.16), in: Capsule()).foregroundStyle(MangaStyle.accent)
                            }
                            if source.adult {
                                Text("18+").font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.red.opacity(0.18), in: Capsule()).foregroundStyle(.red)
                            }
                        }
                        HStack(spacing: 6) {
                            if let compatibility = MangaCompatibilityData.status(source, extensions: extensions) {
                                MangaCompatibilityBadge(status: compatibility, compact: true)
                            }
                            Text(subtitle(source)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("manga-source-\(source.sourceID)")
            Button { Task { await reading.pin(source) } } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin").font(.subheadline)
                    .foregroundStyle(isPinned ? MangaStyle.accent : .secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(isPinned ? "Unpin source" : "Pin source")
        }.padding(.leading, 14).padding(.trailing, 4)
            .contextMenu { menu(source) }
    }
    private func subtitle(_ source: MangaSourceReference) -> String {
        var parts = [Self.languageLabel(source.language)]
        if let host = homeHost(source) { parts.append(host) }
        return parts.joined(separator: " · ")
    }
    private func homeHost(_ source: MangaSourceReference) -> String? {
        URL(string: source.homeURL)?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }
    @ViewBuilder private func menu(_ source: MangaSourceReference) -> some View {
        let isPinned = reading.state.pinnedSources.contains(source.id)
        Button { Task { await reading.pin(source) } } label: {
            Label(isPinned ? "Unpin" : "Pin to top", systemImage: isPinned ? "pin.slash" : "pin")
        }
        if let url = URL(string: source.homeURL), url.scheme == "https" {
            Link(destination: url) { Label("Open website", systemImage: "safari") }
        }
        Button { tab = Tab.extensions.rawValue } label: { Label("Manage extensions", systemImage: "puzzlepiece.extension") }
    }
    private func heading(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(.headline)
            Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
        }
    }
    private func icon(_ source: MangaSourceReference, size: CGFloat) -> some View {
        Group {
            if let entry = extensions.installed(source.extensionID)?.descriptor { MangaExtensionIcon(entry: entry, size: size) }
            else { Image(systemName: "book.closed").frame(width: size, height: size) }
        }
    }

    static func languageName(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code.replacingOccurrences(of: "-", with: "_"))
            ?? Locale.current.localizedString(forLanguageCode: code) ?? code.uppercased()
    }
    static func languageLabel(_ code: String) -> String { code == "all" ? "Multilingual" : languageName(code) }
}
