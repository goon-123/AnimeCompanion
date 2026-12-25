import SwiftUI
import AnimeCore

/// What Local holds, and where each series stands with MangaBaka. The page and
/// its controls count by the same rules.
@MainActor struct SavedLibrary {
    /// A series saved from several linked sources is one entry.
    let entries: [MangaLibraryEntry]
    /// Saved source ID → its MangaBaka link for the connected account.
    private let links: [String: MangaSourceLink]
    private let standing: [String: SeriesTracking]
    init(reading: MangaReadingStore, account: MangaBakaStore, links store: MangaSourceLinkStore, showMature: Bool) {
        let entries = reading.libraryEntries(showMature: showMature), byTitle = store.linksByTitle
        self.entries = entries
        if account.connected, let id = account.profile?.id {
            links = Dictionary(store.state.links.values.filter { $0.library.accountID == id }.map { ($0.title.id, $0) },
                               uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
        } else { links = [:] }
        standing = byTitle.isEmpty ? [:] : Dictionary(entries.map { ($0.id, account.tracking(memberIDs: $0.memberIDs, byTitle: byTitle)) },
                                                      uniquingKeysWith: { first, _ in first })
    }
    /// The MangaBaka link of any of the series' sources, the open source's first.
    func link(_ entry: MangaLibraryEntry) -> MangaSourceLink? { entry.memberIDs.lazy.compactMap { links[$0] }.first }
    func tracking(_ entry: MangaLibraryEntry) -> SeriesTracking { standing[entry.id] ?? .local }
    func includes(_ entry: MangaLibraryEntry, _ filter: SavedSeriesFilter) -> Bool {
        switch filter {
        case .all, .duplicates: return true
        case .several: return entry.hasSeveralSources
        case .linked: return link(entry) != nil
        case .tracked: return tracking(entry).state.isTracked
        case .notInList: return tracking(entry).state == .notInList
        case .unlinked: return link(entry) == nil
        }
    }
    func count(_ filter: SavedSeriesFilter) -> Int { filter == .all ? entries.count : entries.filter { includes($0, filter) }.count }
}

extension SavedSeriesFilter {
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .several: return "square.stack"
        case .linked: return "link"
        case .tracked: return "checklist"
        case .notInList: return "link.circle"
        case .unlinked: return "link.badge.plus"
        case .duplicates: return "square.on.square"
        }
    }
}

/// My Library's Local part: the last chapters read on top, then what is saved
/// on this device, in the person's own categories.
struct SavedSeriesLibraryView: View {
    @ObservedObject var page: LibraryPageState
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var categories: SavedCategoryStore
    @EnvironmentObject private var contentPreferences: AppStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.stackNavigator) private var navigator

    @AppStorage(SavedSeriesFilter.storageKey) private var filter = SavedSeriesFilter.all
    @AppStorage(SavedSeriesOrder.storageKey) private var order = SavedSeriesOrder.recent
    @AppStorage(SavedSeriesOrder.reversedKey) private var reversed = false
    @AppStorage("savedSeries.category") private var storedCategory = ""
    @Environment(\.libraryStyle) private var style
    /// On iPhone each list has a page of its own, and the first page holds them all.
    private var categoryID: String {
        get { switch style { case .wall: return storedCategory; case .shelves: return ""; case .list: return page.saved } }
        nonmutating set { if style == .wall { storedCategory = newValue } else { page.saved = newValue } }
    }
    private var showsShelves: Bool { style == .shelves && query.isEmpty && filter == .all && !selecting }
    @AppStorage(CoverDetails.key(.saved)) private var savedDetails = ""
    private var layout = SeriesLayoutChoice(.saved)
    private var posters = PosterPreferences(.library)
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var removal: [MangaLibraryEntry] = []
    @State private var linkingSelection: [MangaLibraryEntry] = []
    @State private var sheet: Sheet?
    /// What the sources sheet asked for, and for which series, once it closed.
    @State private var sourceAction: (String, SourceSheetAction)?
    @State private var web: SeriesWebPage?
    /// The "not in your list" count the person dismissed; the notice returns when it changes.
    @AppStorage("savedSeries.trackingNotice.dismissed") private var dismissedMissing = -1
    @StateObject private var sourcesLoader = LinkedSourcesLoader()
    init(page: LibraryPageState) { self.page = page }

    private enum Sheet: Identifiable {
        case importing, checkingList, editingCategories
        case choosingCategories([String])
        /// A series' sources side by side, by its open source.
        case comparing(String)
        case linking(String)
        /// With series picked already and, from a series' menu, searching.
        case migrating([String], searching: Bool)
        var id: String {
            switch self {
            case .importing: return "import"
            case .checkingList: return "list"
            case .editingCategories: return "categories"
            case .choosingCategories(let ids): return "choose-" + ids.joined(separator: "|")
            case .comparing(let id): return "compare-" + id
            case .linking(let id): return "link-" + id
            case .migrating(let ids, _): return "migrate-" + ids.joined(separator: "|")
            }
        }
    }
    private struct IndexedEntry: Identifiable {
        let index: Int
        let entry: MangaLibraryEntry
        var id: String { entry.id }
    }

    private var query: String { page.query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var library: SavedLibrary { SavedLibrary(reading: reading, account: account, links: links, showMature: showMature) }
    private var progressList: PhoneLocalList? { style == .list ? PhoneLocalList(rawValue: categoryID) : nil }
    private var selectedCategory: SavedCategory? { categories.categories.first { $0.id.uuidString == categoryID } }
    /// The last chapter read of each series, newest first.
    private var recent: [MangaReadingRecord] {
        guard query.isEmpty, filter != .duplicates else { return [] }
        let read = reading.state.records.filter { $0.lastReadAt != nil && (showMature || !$0.title.source.adult) }
        return Array(reading.onePerSeries(read.sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }).prefix(8))
    }

    var body: some View {
        let library = library, shown = visible(library), recent = recent
        let covers = layout.isGrid && filter != .duplicates && (reading.loading || !recent.isEmpty || !shown.isEmpty)
        let lists = LibraryLists(choices: choices(library), chosen: selectedCategory == nil && progressList == nil ? "" : categoryID, choose: { categoryID = $0 }, action: editCategories,
                                 searchIdentifier: "saved-series-search", searchPrompt: "Find a saved series")
        LibraryPage(page: page, startsWithCovers: covers, identifier: "manga-library", list: categoryID + filter.rawValue, lists: lists, selecting: selectButton(library),
                    refresh: { refreshSources(shown) }) { viewport in
            content(library, lists: lists, shown: shown, recent: recent, viewport: viewport)
        } bar: {
            if selecting { selectionBar(shown).transition(.opacity) }
            else {
                LibraryBar(page: page, lists: lists) { if style == .wall { activeFilter } }.transition(.opacity)
            }
        }
        .tint(Theme.accent)
        .animation(AppMotion.content(reduceMotion), value: selecting)
        .sensoryFeedback(.selection, trigger: selection)
        .onChange(of: categories.categories) { _, value in
            if !categoryID.isEmpty, progressList == nil, !value.contains(where: { $0.id.uuidString == categoryID }) { categoryID = "" }
        }
        .onChange(of: filter) { _, value in if value == .duplicates { endSelection() } }
        .onChange(of: page.request, initial: true) { _, request in if let request { answer(request) } }
        .task {
            async let saved: Void = reading.load()
            async let sources: Void = extensions.load(refreshCatalog: false)
            async let linked: Void = links.load()
            _ = await (saved, sources, linked)
        }
        // Keeps "in your list" current without a request on every visit.
        .task(id: account.connectionID) { await account.checkReadingListIfStale() }
        .sheet(item: $sheet, onDismiss: performSourceAction) { sheetPage($0, library: library) }
        .seriesWebBrowser($web)
        .confirmationDialog(removalTitle, isPresented: Binding(get: { !removal.isEmpty }, set: { if !$0 { removal = [] } }),
                            titleVisibility: .visible) {
            Button(removal.count == 1 ? "Remove from saved" : "Remove \(removal.count) series", role: .destructive) {
                let ids = removal.map(\.primary.id)
                Task { for id in ids { await reading.unsaveSeries(id) } }
                withAnimation { endSelection() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Reading progress is kept.") }
        .confirmationDialog("Link \(linkingSelection.count) series as one?",
                            isPresented: Binding(get: { !linkingSelection.isEmpty }, set: { if !$0 { linkingSelection = [] } }),
                            titleVisibility: .visible) {
            Button("Link as one series") {
                let chosen = linkingSelection
                Task { await link(chosen) }
                withAnimation { endSelection() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They show as one series with every source. Reading progress, bookmarks and categories are kept, and you can unlink a source at any time.")
        }
        .alert("Manga", isPresented: Binding(get: { reading.error != nil }, set: { if !$0 { reading.error = nil } })) {
            Button("OK") { reading.error = nil }
        } message: { Text(reading.error ?? "") }
    }

    // MARK: What it opens

    @ViewBuilder private func sheetPage(_ sheet: Sheet, library: SavedLibrary) -> some View {
        switch sheet {
        case .importing: LibraryImportSheet()
        case .checkingList: MangaBakaTrackingCheckView()
        case .editingCategories:
            AppNavigationStack { SavedCategoryEditor(savedIDs: Set(library.entries.map(\.primary.id))) }.presentationDetents([.medium, .large])
        case .choosingCategories(let ids):
            AppNavigationStack { SavedCategoryPicker(seriesIDs: ids, title: "Categories") }.presentationDetents([.medium, .large])
        case .comparing(let id): LinkedSourcesSheet(titleID: id, loader: sourcesLoader) { sourceAction = (id, $0) }
        case .linking(let id): LinkSeriesPicker(titleID: id)
        case .migrating(let ids, let searching): SeriesMigrationView(preselected: ids, startsSearching: searching)
        }
    }
    private func performSourceAction() {
        guard let (id, action) = sourceAction else { return }
        sourceAction = nil
        switch action {
        // Here the choice is which source the series opens with.
        case .read(let next): Task { await reading.setPreferred(next.id) }
        case .search: if let title = reading.record(id)?.title { navigator?.open(MangaSearchRoute(options: reading.titleOptions(for: title), origin: title)) }
        case .migrate: sheet = .migrating([id], searching: true)
        case .web(let page): web = page
        // Offered only on a MangaBaka page.
        case .page, .removeLink: break
        }
    }
    /// What the library controls ask of Local.
    private func answer(_ request: LibraryRequest) {
        switch request {
        case .select: if filter == .duplicates { filter = .all }; withAnimation(AppMotion.content(reduceMotion)) { selecting = true }
        case .categories: sheet = .editingCategories
        case .checkList: sheet = .checkingList
        case .migrate: sheet = .migrating([], searching: false)
        case .importLibrary: sheet = .importing
        default: return
        }
        page.request = nil
    }

    // MARK: Which series

    private func matches(_ entry: MangaLibraryEntry) -> Bool {
        if query.isEmpty { return true }
        if entry.sources.contains(where: { $0.title.manga.title.localizedCaseInsensitiveContains(query) }) { return true }
        let key = SavedIdentity.normalize(query)
        guard !key.isEmpty else { return false }
        return entry.memberIDs.contains { id in
            catalog.identities[id]?.titles.contains { SavedIdentity.normalize($0).contains(key) } ?? false
        }
    }
    private func inCategory(_ entry: MangaLibraryEntry, _ category: SavedCategory) -> Bool {
        entry.memberIDs.contains { categories.value.contains($0, in: category.id) }
    }
    private func visible(_ library: SavedLibrary) -> [MangaLibraryEntry] {
        let category = selectedCategory, progress = progressList
        return order.sorted(library.entries.filter { entry in
            if let category, !inCategory(entry, category) { return false }
            if let progress, PhoneLocalList.of(entry) != progress { return false }
            return matches(entry) && library.includes(entry, filter)
        }, reversed: reversed)
    }

    // MARK: Bar

    private func choices(_ library: SavedLibrary) -> [LibraryBarChoice] {
        [LibraryBarChoice(id: "", title: style == .wall ? "All" : "All series", count: library.entries.count, identifier: "saved-category-all")] + progressChoices(library) + categories.categories.map { category in
            LibraryBarChoice(id: category.id.uuidString, title: category.name, count: library.entries.filter { inCategory($0, category) }.count,
                             identifier: "saved-category-" + category.id.uuidString)
        }
    }
    /// The iPhone also sorts what is saved by how far it was read.
    private func progressChoices(_ library: SavedLibrary) -> [LibraryBarChoice] {
        guard style != .wall else { return [] }
        let counts = Dictionary(grouping: library.entries, by: PhoneLocalList.of).mapValues(\.count)
        return PhoneLocalList.allCases.map { LibraryBarChoice(id: $0.rawValue, title: $0.title, count: counts[$0] ?? 0, identifier: "saved-progress-" + $0.rawValue) }
    }
    private var editCategories: LibraryBarAction {
        let none = categories.categories.isEmpty
        return LibraryBarAction(title: none ? "New category" : "Edit", symbol: none ? "plus" : "slider.horizontal.3", identifier: "saved-category-edit") { sheet = .editingCategories }
    }
    /// Says why some series are missing, and shows them all again.
    @ViewBuilder private var activeFilter: some View {
        if filter != .all {
            Button { withAnimation(AppMotion.content(reduceMotion)) { filter = .all } } label: {
                HStack(spacing: 7) {
                    Image(systemName: filter.symbol).font(.caption.weight(.bold))
                    Text(filter.rawValue)
                    Image(systemName: "xmark").font(.caption2.weight(.bold)).opacity(0.7)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent).padding(.horizontal, 13).frame(minHeight: 34)
                .background(Theme.accent.opacity(0.14), in: Capsule()).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, -5).accessibilityLabel("Showing \(filter.rawValue). Show all series")
            .accessibilityIdentifier("saved-filter-clear").transition(.opacity)
        }
    }
    private func selectButton(_ library: SavedLibrary) -> LibrarySelecting? {
        guard !library.entries.isEmpty, filter != .duplicates else { return nil }
        return LibrarySelecting(title: selecting ? "Done" : "Select") {
            withAnimation(AppMotion.content(reduceMotion)) { if selecting { endSelection() } else { selecting = true } }
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ library: SavedLibrary, lists: LibraryLists, shown: [MangaLibraryEntry], recent: [MangaReadingRecord], viewport: SpotlightViewport) -> some View {
        if reading.loading {
            if layout.isGrid { CoverWallPlaceholder(collection: .saved, viewport: viewport, leads: false) }
            else { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 60) }
        } else {
            if style != .wall { activeFilter.padding(.top, 14) }
            if style == .shelves {
                if let last = recent.first, !selecting { PhoneContinueReading(record: last) }
            } else if style == .wall, !recent.isEmpty {
                // Dimmed, not removed, while selecting: nothing below it moves.
                SavedContinueRow(records: recent, viewport: viewport, underHeader: layout.isGrid, showsSource: CoverDetails(.saved, saved: savedDetails).shows(.source))
                    .disabled(selecting).opacity(selecting ? 0.4 : 1).padding(.bottom, CGFloat(CoverWallLayout.gap))
            }
            if filter == .duplicates { LibraryColumn { comparisons(library) }.padding(.top, 14) }
            else if shown.isEmpty { emptyState(library) }
            else if showsShelves { shelves(shown, library: library, lists: lists) }
            else if layout.isGrid { wall(shown, library: library, width: viewport.width, underHeader: recent.isEmpty) }
            else { rows(shown, library: library, width: min(viewport.width, 1040) - Spotlight.margin * 2) }
        }
    }
    /// Reading now, the person's own categories, then what is new or finished.
    private func shelves(_ shown: [MangaLibraryEntry], library: SavedLibrary, lists: LibraryLists) -> some View {
        let items = shown.enumerated().map { IndexedEntry(index: $0.offset, entry: $0.element) }, details = CoverDetails(.saved, saved: savedDetails)
        let groups = Dictionary(grouping: items) { PhoneLocalList.of($0.entry) }, own = categories.categories
        func shelf(_ id: String, _ values: [IndexedEntry]) -> LibraryShelf<IndexedEntry>? {
            guard !values.isEmpty, let choice = lists.choices.first(where: { $0.id == id }) else { return nil }
            return LibraryShelf(id: id, title: choice.title, items: values, identifier: choice.identifier)
        }
        var all: [LibraryShelf<IndexedEntry>?] = [shelf("reading", groups[.reading] ?? [])]
        for category in own { all.append(shelf(category.id.uuidString, items.filter { inCategory($0.entry, category) })) }
        all.append(shelf("unread", groups[.unread] ?? []))
        all.append(shelf("finished", groups[.finished] ?? []))
        let shelves = all.compactMap { $0 }
        return VStack(alignment: .leading, spacing: 0) {
            if let missing = missing(library) { notice(missing).padding(.horizontal, Spotlight.margin).padding(.top, 18) }
            LibraryShelves(shelves: shelves, section: .saved, everything: lists.choices.first) { item, place in
                cell(item.entry, library: library) {
                    SavedSeriesTile(record: item.entry.primary, tracking: library.tracking(item.entry), sources: item.entry.sources.count, place: place, details: details,
                                    selecting: false, selected: false)
                }.accessibilityIdentifier("manga-saved-title-\(item.index)")
            }
        }
    }
    /// Linked series that aren't in the MangaBaka list, once the list was checked.
    private func missing(_ library: SavedLibrary) -> Int? {
        let count = library.count(.notInList)
        return count > 0 && count != dismissedMissing && !selecting && query.isEmpty ? count : nil
    }
    private func missingText(_ count: Int) -> String {
        count == 1 ? "1 linked series isn’t in your MangaBaka list" : "\(count) linked series aren’t in your MangaBaka list"
    }
    private func wall(_ shown: [MangaLibraryEntry], library: SavedLibrary, width: CGFloat, underHeader: Bool) -> some View {
        let missing = missing(library), details = CoverDetails(.saved, saved: savedDetails)
        return CoverWall(shown.enumerated().map { IndexedEntry(index: $0.offset, entry: $0.element) }, collection: .saved, width: width, leads: false,
                         underHeader: underHeader, identifier: "saved-series-grid", extraIndex: missing == nil ? nil : 5) { item, place in
            cell(item.entry, library: library) {
                SavedSeriesTile(record: item.entry.primary, tracking: library.tracking(item.entry), sources: item.entry.sources.count, place: place, details: details,
                                selecting: selecting, selected: selection.contains(item.entry.id))
            }.accessibilityIdentifier("manga-saved-title-\(item.index)")
        } extra: { place in
            if let missing {
                Button { sheet = .checkingList } label: {
                    CoverWallNotice(title: missingText(missing), action: "Review", symbol: "link", tint: Color(red: 0.50, green: 0.91, blue: 0.78), place: place)
                }.buttonStyle(.plain).accessibilityIdentifier("saved-series-tracking-notice")
                    .overlay(alignment: .topTrailing) {
                        Button { withAnimation(AppMotion.content(reduceMotion)) { dismissedMissing = missing } } label: {
                            Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.black.opacity(0.6)).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Hide this notice").padding(.top, place.isTop ? 96 : 0)
                    }
            }
        }
    }
    private func rows(_ shown: [MangaLibraryEntry], library: SavedLibrary, width: CGFloat) -> some View {
        LibraryColumn {
            if let missing = missing(library) { notice(missing) }
            SeriesList(items: shown.enumerated().map { IndexedEntry(index: $0.offset, entry: $0.element) }, identifier: "saved-series-list") { item in
                cell(item.entry, library: library) {
                    SavedSeriesRow(record: item.entry.primary, tracking: library.tracking(item.entry), sources: item.entry.sources.count,
                                   posterWidth: posters.seriesRowWidth(in: width, accessible: textSize.isAccessibilitySize),
                                   selecting: selecting, selected: selection.contains(item.entry.id))
                }.accessibilityIdentifier("manga-saved-title-\(item.index)")
            }
        }.padding(.top, 14)
    }
    private func notice(_ missing: Int) -> some View {
        HStack(spacing: 12) {
            Button { sheet = .checkingList } label: {
                HStack(spacing: 12) {
                    Image(systemName: "link").font(.subheadline.weight(.bold)).foregroundStyle(LinkStyle.tint)
                        .frame(width: 32, height: 32).background(LinkStyle.tint.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(missingText(missing)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        Text("Review and choose which to add").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("saved-series-tracking-notice")
            Button { withAnimation(AppMotion.content(reduceMotion)) { dismissedMissing = missing } } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary).frame(width: 36, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Hide this notice")
        }
        .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16)).transition(.opacity)
    }

    /// A series with its touch-and-hold actions, or something to tick while selecting.
    @ViewBuilder
    private func cell<Card: View>(_ entry: MangaLibraryEntry, library: SavedLibrary, @ViewBuilder card: () -> Card) -> some View {
        let card = card()
        if selecting {
            Button { toggle(entry.id) } label: { card }.buttonStyle(.plain)
        } else {
            SavedSeriesLink(title: entry.primary.title, link: library.link(entry)) { card }
                .buttonStyle(.plain)
                .contextMenu { actions(entry, linked: library.link(entry) != nil) } preview: {
                    // The system hosts the preview away from this screen: give it what it reads.
                    SavedSeriesPreview(entry: entry, tracking: library.tracking(entry))
                        .environmentObject(extensions)
                        .environment(\.keepsArtwork, true)
                }
        }
    }
    @ViewBuilder private func actions(_ entry: MangaLibraryEntry, linked: Bool) -> some View {
        NavigationLink(value: MangaTitleRoute(title: entry.primary.title, resume: true)) { Label("Continue reading", systemImage: "play.fill") }
        if linked {
            NavigationLink(value: MangaTitleRoute(title: entry.primary.title)) { Label("Open \(entry.primary.title.source.name) page", systemImage: "book") }
        }
        if entry.hasSeveralSources {
            Button("Compare \(entry.sources.count) sources", systemImage: "square.stack") { sheet = .comparing(entry.primary.id) }
        }
        Button(entry.hasSeveralSources ? "Link another source…" : "Link with another series…", systemImage: "link.badge.plus") { sheet = .linking(entry.primary.id) }
            .disabled(entry.sources.count >= MangaSeriesGroup.maximumMembers)
        SavedCategoryMenu(seriesIDs: entry.memberIDs) { sheet = .choosingCategories(entry.memberIDs) }
        Button("Migrate to another source…", systemImage: "arrow.triangle.swap") { sheet = .migrating([entry.id], searching: true) }
        Button("Select series", systemImage: "checkmark.circle") { withAnimation { selecting = true; selection = [entry.id] } }
        Divider()
        Button("Remove from saved", systemImage: "bookmark.slash", role: .destructive) { removal = [entry] }
    }

    @ViewBuilder private func emptyState(_ library: SavedLibrary) -> some View {
        if library.entries.isEmpty {
            LibraryEmpty(title: "Your next story belongs here", symbol: "books.vertical",
                         detail: "Save series from a source to keep their covers and reading progress together, or bring your library over from Tachimanga.") {
                NavigationLink("Browse sources", value: MangaReadingDestination.sources).buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
                Button("Import from Tachimanga", systemImage: "tray.and.arrow.down") { sheet = .importing }.buttonStyle(.bordered)
                    .accessibilityIdentifier("saved-series-import")
            }
        } else if !query.isEmpty {
            LibraryEmpty(title: "No results for “\(query)”", symbol: "magnifyingglass", detail: "Check the spelling or try another title.") {
                if selectedCategory != nil || filter != .all { LibraryLookWider(title: "Look in all series") { categoryID = ""; filter = .all } }
            }
        } else if let category = selectedCategory, filter == .all {
            LibraryEmpty(title: "Nothing in \(category.name) yet", symbol: "folder", detail: "Touch and hold a series, or tap Select, to add series to this category.") {
                Button("Show all series") { categoryID = "" }.buttonStyle(.bordered)
            }
        } else if filter == .several {
            LibraryEmpty(title: "No series with several sources", symbol: "square.stack",
                         detail: "When you save a series you already have from another source, choose Link to read both from one entry. You can also select series here and tap Link.") {
                Button("Show all series") { filter = .all; categoryID = "" }.buttonStyle(.bordered)
            }
        } else {
            LibraryEmpty(title: "No series here", symbol: filter.symbol, detail: "No saved series match “\(filter.rawValue)”.") {
                Button("Show all series") { filter = .all; categoryID = "" }.buttonStyle(.bordered)
            }
        }
    }

    // MARK: Refreshing and linking

    /// Pull to refresh: the saved list is local, so only its sources are checked.
    private func refreshSources(_ shown: [MangaLibraryEntry]) {
        LibraryRefreshCenter.shared.check(sources: shown.flatMap { $0.sources.map(\.title) }, covers: [], extensions: extensions, reading: reading)
    }
    private func comparisons(_ library: SavedLibrary) -> some View {
        DuplicateReviewList(
            pairs: catalog.pairs(in: library.entries).filter { matches($0.first) || matches($0.second) },
            link: { library.link($0) },
            linkPair: { chosen in Task { await link(chosen) } },
            linkAll: { chosen in Task { await linkAll(chosen) } },
            ignore: { pair in withAnimation(AppMotion.content(reduceMotion)) { catalog.ignore(pair) } },
            remove: { removal = [$0] })
    }

    /// Links every confirmed pair; pairs that share a series become one series.
    private func linkAll(_ pairs: [SeriesMatchPair]) async {
        var parent: [String: String] = [:]
        func root(_ id: String) -> String {
            var id = id
            while let next = parent[id], next != id { id = next }
            return id
        }
        var entries: [String: MangaLibraryEntry] = [:]
        for pair in pairs {
            entries[pair.first.id] = pair.first; entries[pair.second.id] = pair.second
            let a = root(pair.first.id), b = root(pair.second.id)
            if a != b { parent[b] = a }
        }
        let groups = Dictionary(grouping: entries.values, by: { root($0.id) }).values
        for group in groups {
            // The series read most recently keeps its source as the one that opens.
            let ordered = group.sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }
            guard ordered.reduce(0, { $0 + $1.sources.count }) <= MangaSeriesGroup.maximumMembers else { continue }
            await link(ordered)
        }
    }

    /// Links whole series as one, keeping the first one's preferred source and every category.
    private func link(_ chosen: [MangaLibraryEntry]) async {
        let ids = chosen.flatMap(\.memberIDs)
        guard ids.count > 1, ids.count <= MangaSeriesGroup.maximumMembers else { return }
        let preferred = chosen.first?.primary.id
        if await reading.link(ids, preferred: preferred) {
            withAnimation(AppMotion.content(reduceMotion)) { categories.merge(ids) }
        }
    }

    // MARK: Selection

    /// Takes the bar's place while selecting: how many, and what can be done with them.
    private func selectionBar(_ shown: [MangaLibraryEntry]) -> some View {
        let chosen = shown.filter { selection.contains($0.id) }
        let sourceCount = chosen.reduce(0) { $0 + $1.sources.count }, tooMany = sourceCount > MangaSeriesGroup.maximumMembers
        let hint = chosen.isEmpty ? "Tap series to select them" : chosen.count == 1 ? "Select another to link them as one"
            : tooMany ? "One series can link up to \(MangaSeriesGroup.maximumMembers) sources" : "Link as one series with \(sourceCount) sources"
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button { withAnimation(AppMotion.content(reduceMotion)) { endSelection() } } label: { SpotlightRound(symbol: "xmark", size: 44) }
                    .buttonStyle(.plain).accessibilityLabel("Done selecting").accessibilityIdentifier("saved-selection-done")
                VStack(alignment: .leading, spacing: 1) {
                    Text(chosen.isEmpty ? "Select series" : "\(chosen.count) selected").narrowText(21, relativeTo: .headline).monospacedDigit().contentTransition(.numericText())
                    Text(hint).font(.caption).foregroundStyle(tooMany ? StatusPalette.orange : .secondary).lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                Button(!shown.isEmpty && chosen.count == shown.count ? "Deselect all" : "Select all") { toggleAll(shown) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44).disabled(shown.isEmpty).accessibilityIdentifier("saved-selection-all")
            }
            HStack(spacing: 6) {
                SelectionAction(title: "Link", symbol: "link", prominent: chosen.count >= 2 && !tooMany) { linkingSelection = chosen }
                    .disabled(chosen.count < 2 || tooMany).accessibilityHint("Links the selected series as one series with several sources")
                    .accessibilityIdentifier("saved-selection-link")
                Group {
                    SelectionAction(title: "Categories", symbol: "folder") { sheet = .choosingCategories(chosen.flatMap(\.memberIDs)) }
                        .accessibilityIdentifier("saved-selection-categories")
                    SelectionAction(title: "Migrate", symbol: "arrow.left.arrow.right") {
                        withAnimation(AppMotion.content(reduceMotion)) { endSelection() }
                        sheet = .migrating(chosen.map(\.id), searching: true)
                    }.accessibilityHint("Moves the selected series to another source").accessibilityIdentifier("saved-selection-migrate")
                    SelectionAction(title: "Update", symbol: "arrow.clockwise") {
                        refreshSources(chosen)
                        withAnimation(AppMotion.content(reduceMotion)) { endSelection() }
                    }.accessibilityHint("Checks the selected series for new chapters").accessibilityIdentifier("saved-selection-update")
                    SelectionAction(title: "Remove", symbol: "bookmark.slash", destructive: true) { removal = chosen }
                        .accessibilityIdentifier("saved-selection-remove")
                }.disabled(chosen.isEmpty)
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10).frame(maxWidth: 640).frame(maxWidth: .infinity)
        .background { LibraryBarGround() }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(.snappy(duration: reduceMotion ? 0.12 : 0.25), value: chosen.count)
        .accessibilityElement(children: .contain).accessibilityIdentifier("saved-selection-bar")
    }
    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }
    private func toggleAll(_ shown: [MangaLibraryEntry]) {
        let ids = Set(shown.map(\.id))
        if !ids.isEmpty && ids.isSubset(of: selection) { selection.subtract(ids) } else { selection.formUnion(ids) }
    }
    private func endSelection() { selecting = false; selection = [] }
    private var removalTitle: String {
        removal.count == 1 ? "Remove “\(removal[0].primary.title.manga.title)” from saved?" : "Remove \(removal.count) series from saved?"
    }
}

/// One of the things to do with the selected series.
private struct SelectionAction: View {
    let title: String
    let symbol: String
    /// The main action, once it can run.
    var prominent = false
    var destructive = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(prominent ? Theme.onAccent : destructive ? Color.red : Color.primary)
            .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 56)
            .background(prominent ? Theme.accent : Color.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(enabled ? 1 : 0.4).contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(.plain).accessibilityLabel(title)
    }
}

// MARK: Continue reading

/// The last chapters read, wide, at the top of Local. The history ends the row.
private struct SavedContinueRow: View {
    let records: [MangaReadingRecord]
    let viewport: SpotlightViewport
    let underHeader: Bool
    let showsSource: Bool
    var body: some View {
        let gap = CGFloat(CoverWallLayout.gap), width = viewport.isWide ? min(480, viewport.width * 0.46) : (viewport.width * 0.802).rounded()
        // Below a header there is no status bar to stand under.
        let height: CGFloat = underHeader ? (viewport.isWide ? 330 : max(236, (viewport.width * 0.628).rounded())) : 200
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: gap) {
                ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                    NavigationLink(value: MangaTitleRoute(title: record.title, resume: true)) {
                        SavedContinueCard(record: record, showsSource: showsSource, width: width, height: height)
                    }.buttonStyle(.plain).accessibilityIdentifier("saved-continue-\(index)")
                }
                NavigationLink(value: MangaReadingDestination.history) {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 24, weight: .medium))
                        Text("Reading history").font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                    }.foregroundStyle(Theme.accent).padding(.horizontal, 10).padding(.top, underHeader ? viewport.top : 0)
                        .frame(width: max(116, viewport.width - width * CGFloat(records.count) - gap * CGFloat(records.count)), height: height)
                        .background(Color.primary.opacity(0.07)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("saved-continue-history")
            }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned).frame(height: height)
        .visualEffect { [underHeader] content, proxy in
            content.scaleEffect(underHeader ? 1 + max(0, proxy.frame(in: .global).minY) / max(1, proxy.size.height) : 1, anchor: .bottom)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Continue reading").accessibilityIdentifier("saved-continue")
    }
}

private struct SavedContinueCard: View {
    let record: MangaReadingRecord
    let showsSource: Bool
    let width: CGFloat
    let height: CGFloat
    private var position: MangaReadingPosition? { record.lastChapterURL.flatMap { record.position(for: $0) } }
    var body: some View {
        let position = position
        ZStack(alignment: .bottomLeading) {
            MangaCover(title: record.title, width: width).frame(width: width, height: height).clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: .black.opacity(0.55), location: 0.65), .init(color: .black.opacity(0.88), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title.manga.title).narrowText(31, relativeTo: .title).lineLimit(2).minimumScaleFactor(0.72).multilineTextAlignment(.leading)
                    if let position { Text(CoverCaption.place(position)).font(.subheadline).foregroundStyle(.white.opacity(0.88)).lineLimit(1).minimumScaleFactor(0.8) }
                    if showsSource { Text(record.title.source.name).font(.footnote).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.onAccent).offset(x: 1.5)
                    .frame(width: 50, height: 50).background(Theme.accent, in: Circle()).accessibilityHidden(true)
            }
            .foregroundStyle(.white).padding(.horizontal, 16).padding(.bottom, 20)
            if let position, position.pageCount > 0 {
                let done = position.completed ? 1 : min(1, CGFloat(position.pageIndex + 1) / CGFloat(position.pageCount))
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.5))
                    Rectangle().fill(.white.opacity(0.24))
                    Rectangle().fill(Theme.accent).frame(width: width * done)
                }.frame(height: 4).accessibilityHidden(true)
            }
        }
        .frame(width: width, height: height).clipped().contentShape(Rectangle())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1).environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine).accessibilityHint("Continues reading")
    }
}
