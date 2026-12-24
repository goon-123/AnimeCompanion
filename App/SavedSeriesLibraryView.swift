import SwiftUI
import AnimeCore

/// My Library's Local page: Continue reading, then the saved grid with the
/// person's categories, filters, grid size and multi-select. A series saved
/// from several linked sources is one entry here.
struct SavedSeriesLibraryView: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var categories: SavedCategoryStore
    @EnvironmentObject private var contentPreferences: AppStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let query: String
    let history: [MangaReadingRecord]
    init(query: String, history: [MangaReadingRecord]) { self.query = query; self.history = history }

    enum Filter: String, CaseIterable {
        case all = "All series", several = "Several sources", linked = "Linked"
        case tracked = "In MangaBaka list", notInList = "Linked, not in list"
        case unlinked = "Not linked", duplicates = "Possible duplicates"
        var icon: String {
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
    enum Order: String, CaseIterable {
        case recent = "Last read", added = "Date added", title = "Title", unread = "Unread"
    }

    @AppStorage("savedSeries.filter") private var filter = Filter.all
    @AppStorage("savedSeries.order") private var order = Order.recent
    @AppStorage("savedSeries.category") private var categoryID = ""
    private var layout = SeriesLayoutChoice(.saved)
    private var posters = PosterPreferences(.library)
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("savedSeries.details") private var showsDetails = true
    @Namespace private var chipSelection
    @State private var gridWidth: CGFloat = 360
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var removal: [MangaLibraryEntry] = []
    @State private var linkingSelection: [MangaLibraryEntry] = []
    @State private var editingCategories = false
    @State private var importing = false
    @State private var choosingCategories: [String]?
    /// A series whose sources are being compared, or that's being linked with another.
    @Environment(\.stackNavigator) private var navigator
    @State private var comparing: SeriesRef?
    /// What the sources sheet asked for, and for which series.
    @State private var sourceAction: (String, SourceSheetAction)?
    @State private var web: SeriesWebPage?
    @State private var linking: SeriesRef?
    @State private var checkingList = false
    @State private var migrating: MigrationRequest?
    /// The "not in your list" count the person dismissed; the notice returns when it changes.
    @AppStorage("savedSeries.trackingNotice.dismissed") private var dismissedMissing = -1
    @StateObject private var sourcesLoader = LinkedSourcesLoader()

    private struct SeriesRef: Identifiable { let id: String }
    /// Opens the migration page, with series picked already and, from a series' menu, searching.
    private struct MigrationRequest: Identifiable {
        let id = UUID()
        let ids: [String]
        var searching = false
    }

    /// Pull to refresh: the saved list is local, so only its sources are checked.
    private func refreshSources(_ shown: [MangaLibraryEntry]) async {
        LibraryRefreshCenter.shared.check(sources: shown.flatMap { $0.sources.map(\.title) }, covers: [],
                                          extensions: extensions, reading: reading)
    }

    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var regular: Bool { sizeClass == .regular }
    private var selectedCategory: SavedCategory? { categories.categories.first { $0.id.uuidString == categoryID } }

    private var entries: [MangaLibraryEntry] { reading.libraryEntries(showMature: showMature) }
    /// Saved source ID → its MangaBaka link for the connected account.
    private var linkByTitle: [String: MangaSourceLink] {
        guard account.connected, let id = account.profile?.id else { return [:] }
        return Dictionary(links.state.links.values.filter { $0.library.accountID == id }.map { ($0.title.id, $0) },
                          uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
    }
    /// The MangaBaka link of any of the series' sources, the open source's first.
    private func link(_ entry: MangaLibraryEntry, in links: [String: MangaSourceLink]) -> MangaSourceLink? {
        entry.memberIDs.lazy.compactMap { links[$0] }.first
    }

    /// Where each saved series stands with MangaBaka, by entry id.
    private func trackingMap(_ entries: [MangaLibraryEntry]) -> [String: SeriesTracking] {
        let byTitle = links.linksByTitle
        guard !byTitle.isEmpty else { return [:] }
        return Dictionary(entries.map { ($0.id, account.tracking(memberIDs: $0.memberIDs, byTitle: byTitle)) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let entries = entries
        let linkMap = linkByTitle
        let tracking = trackingMap(entries)
        let shown = visible(entries, links: linkMap, tracking: tracking)
        let missing = tracking.values.filter { $0.state == .notInList }.count
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                // Kept (dimmed) while selecting, so nothing above the grid moves and the scroll position holds.
                if !history.isEmpty && query.isEmpty {
                    continueReading.disabled(selecting).opacity(selecting ? 0.35 : 1)
                }
                VStack(alignment: .leading, spacing: 14) {
                    header(total: entries.count, shown: shown.count)
                    if missing > 0, missing != dismissedMissing, filter != .duplicates, !selecting { trackingNotice(missing) }
                    if !categories.categories.isEmpty || !entries.isEmpty { categoryStrip(entries) }
                    if filter != .all { activeFilter }
                    if filter != .duplicates && !shown.isEmpty { layoutRow }
                    content(entries: entries, shown: shown, links: linkMap, tracking: tracking)
                }
                discoverCard.disabled(selecting).opacity(selecting ? 0.35 : 1)
            }
            .padding(18)
            .frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        // Checks the shown series' sources for new chapters; the status below follows it.
        .refreshable { await refreshSources(shown) }
        .libraryRefreshStatus()
        .accessibilityIdentifier("manga-library")
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { if selecting { selectionBar(shown) } }
        .toolbar {
            // Select from anywhere in the list, not only from the header.
            if !entries.isEmpty && filter != .duplicates {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "Done" : "Select") {
                        withAnimation(AppMotion.content(reduceMotion)) { if selecting { endSelection() } else { selecting = true } }
                    }
                    .fontWeight(selecting ? .semibold : .regular)
                    .accessibilityIdentifier("saved-series-select")
                }
            }
        }
        .animation(AppMotion.content(reduceMotion), value: selecting)
        .sensoryFeedback(.selection, trigger: selection)
        .animation(AppMotion.content(reduceMotion), value: layout.mode)
        .onChange(of: categories.categories) { _, value in
            if !categoryID.isEmpty, !value.contains(where: { $0.id.uuidString == categoryID }) { categoryID = "" }
        }
        .onChange(of: filter) { _, value in if value == .duplicates { endSelection() } }
        // Keeps "in your list" current without a request on every visit.
        .task(id: account.connectionID) { await account.checkReadingListIfStale() }
        .sheet(isPresented: $importing) { LibraryImportSheet() }
        .sheet(isPresented: $checkingList) { MangaBakaTrackingCheckView() }
        .sheet(item: $migrating) { request in
            SeriesMigrationView(preselected: request.ids, startsSearching: request.searching)
        }
        .sheet(isPresented: $editingCategories) {
            AppNavigationStack { SavedCategoryEditor(savedIDs: Set(entries.map(\.primary.id))) }.presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(get: { choosingCategories.map(CategoryChoice.init) }, set: { choosingCategories = $0?.ids })) { choice in
            AppNavigationStack {
                SavedCategoryPicker(seriesIDs: choice.ids, title: choice.title)
            }.presentationDetents([.medium, .large])
        }
        .sheet(item: $comparing, onDismiss: {
            guard let (id, action) = sourceAction else { return }
            sourceAction = nil
            switch action {
            // Here the choice is which source the series opens with.
            case .read(let next): Task { await reading.setPreferred(next.id) }
            case .search: if let title = reading.record(id)?.title { navigator?.open(MangaSearchRoute(options: reading.titleOptions(for: title), origin: title)) }
            case .migrate: migrating = MigrationRequest(ids: [id], searching: true)
            case .web(let page): web = page
            // Offered only on a MangaBaka page.
            case .page, .removeLink: break
            }
        }) { series in
            LinkedSourcesSheet(titleID: series.id, loader: sourcesLoader) { sourceAction = (series.id, $0) }
        }
        .seriesWebBrowser($web)
        .sheet(item: $linking) { series in LinkSeriesPicker(titleID: series.id) }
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
    }

    private struct CategoryChoice: Identifiable {
        let ids: [String]
        var id: String { ids.joined(separator: "|") }
        var title: String { "Categories" }
    }

    // MARK: Filtering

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
    private func visible(_ entries: [MangaLibraryEntry], links: [String: MangaSourceLink],
                         tracking: [String: SeriesTracking]) -> [MangaLibraryEntry] {
        let filtered = entries.filter { entry in
            if let category = selectedCategory, !inCategory(entry, category) { return false }
            guard matches(entry) else { return false }
            switch filter {
            case .all, .duplicates: return true
            case .several: return entry.hasSeveralSources
            case .linked: return link(entry, in: links) != nil
            case .tracked: return tracking[entry.id]?.state.isTracked == true
            case .notInList: return tracking[entry.id]?.state == .notInList
            case .unlinked: return link(entry, in: links) == nil
            }
        }
        return filtered.sorted { left, right in
            switch order {
            case .recent:
                if left.lastReadAt != right.lastReadAt { return (left.lastReadAt ?? .distantPast) > (right.lastReadAt ?? .distantPast) }
            case .added: break
            case .title:
                return left.primary.title.manga.title.localizedStandardCompare(right.primary.title.manga.title) == .orderedAscending
            case .unread:
                if left.primary.unreadCount != right.primary.unreadCount { return (left.primary.unreadCount ?? -1) > (right.primary.unreadCount ?? -1) }
            }
            return left.savedAt > right.savedAt
        }
    }

    // MARK: Header and controls

    private func header(total: Int, shown: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("Local series").font(.title3.bold())
            Text("\(total)").font(.caption.weight(.semibold)).monospacedDigit()
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(.white.opacity(0.08), in: Capsule()).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                filterMenu
                displayMenu
            }
        }
    }

    /// Grid or list and titles per row, as on every other page.
    private var layoutRow: some View {
        SeriesControlsRow(.saved, identifier: "saved-series-layout", columnsIdentifier: "saved-series-columns") {
            Picker("Sort by", selection: $order) {
                ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.menu).fixedSize().accessibilityIdentifier("saved-series-sort")
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
            }
            if filter != .duplicates {
                Picker("Sort by", selection: $order) {
                    ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
        } label: {
            controlIcon(filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill", active: filter != .all)
        }
        .accessibilityLabel("Filter and sort").accessibilityIdentifier("saved-series-filter")
    }

    private var displayMenu: some View {
        Menu {
            Toggle("Show source and unread", isOn: $showsDetails.animation(AppMotion.content(reduceMotion)))
            Divider()
            Button("Edit categories", systemImage: "folder.badge.gearshape") { editingCategories = true }
            Button("Check MangaBaka list…", systemImage: "checklist") { checkingList = true }
                .accessibilityIdentifier("saved-series-check-list")
            Button("Migrate series…", systemImage: "arrow.triangle.swap") { migrating = MigrationRequest(ids: []) }
                .accessibilityIdentifier("saved-series-migrate")
            Button("Import from Tachimanga…", systemImage: "tray.and.arrow.down") { importing = true }
        } label: {
            controlIcon("ellipsis", active: false)
        }
        .accessibilityLabel("Local series options").accessibilityIdentifier("saved-series-display")
    }

    private func controlIcon(_ name: String, active: Bool) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold))
            .foregroundStyle(active ? Theme.accent : .primary)
            .frame(width: 36, height: 36)
            .background(active ? Theme.accent.opacity(0.14) : Theme.surface, in: Circle())
            .contentShape(Circle())
    }

    private func categoryStrip(_ entries: [MangaLibraryEntry]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", count: entries.count, selected: selectedCategory == nil) { categoryID = "" }
                ForEach(categories.categories) { category in
                    chip(category.name, count: entries.filter { inCategory($0, category) }.count,
                         selected: selectedCategory?.id == category.id) { categoryID = category.id.uuidString }
                        .contextMenu {
                            Button("Edit categories", systemImage: "folder.badge.gearshape") { editingCategories = true }
                        }
                }
                Button { editingCategories = true } label: {
                    Label(categories.categories.isEmpty ? "New category" : "Edit", systemImage: categories.categories.isEmpty ? "plus" : "slider.horizontal.3")
                        .font(.subheadline.weight(.medium)).padding(.horizontal, 13).frame(height: 36)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: categories.categories.isEmpty ? [4, 3] : [])))
                        .foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityIdentifier("saved-category-edit")
            }.padding(.vertical, 1)
        }
        .scrollClipDisabled()
    }

    private func chip(_ title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.28)) { action() }
        } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1)
                Text("\(count)").monospacedDigit().opacity(0.6)
            }
            .font(.subheadline.weight(selected ? .semibold : .medium))
            .padding(.horizontal, 14).frame(height: 36)
            .foregroundStyle(selected ? Theme.background : Color.primary)
            .background {
                if selected { Capsule().fill(Color.primary).matchedGeometryEffect(id: "category", in: chipSelection) }
                else { Capsule().fill(Theme.surface) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Linked series that aren't in the MangaBaka list, once the list was checked.
    private func trackingNotice(_ missing: Int) -> some View {
        HStack(spacing: 12) {
            Button { checkingList = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "link").font(.subheadline.weight(.bold)).foregroundStyle(LinkStyle.tint)
                        .frame(width: 32, height: 32).background(LinkStyle.tint.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(missing == 1 ? "1 linked series isn't in your MangaBaka list" : "\(missing) linked series aren't in your MangaBaka list")
                            .font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        Text("Review and choose which to add").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("saved-series-tracking-notice")
            Button { withAnimation(AppMotion.content(reduceMotion)) { dismissedMissing = missing } } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Hide this notice")
        }
        .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .transition(.opacity)
    }

    private var activeFilter: some View {
        Button { withAnimation(AppMotion.content(reduceMotion)) { filter = .all } } label: {
            HStack(spacing: 6) {
                Image(systemName: filter.icon).font(.caption.weight(.bold))
                Text(filter.rawValue)
                Image(systemName: "xmark").font(.caption2.weight(.bold)).opacity(0.7)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(Theme.accent.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain).accessibilityLabel("Showing \(filter.rawValue). Show all series")
        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
    }

    // MARK: Content

    @ViewBuilder
    private func content(entries: [MangaLibraryEntry], shown: [MangaLibraryEntry], links: [String: MangaSourceLink],
                         tracking: [String: SeriesTracking]) -> some View {
        if filter == .duplicates {
            comparisons(entries: entries, links: links)
        } else if shown.isEmpty {
            emptyState(entries: entries)
        } else {
            grid(shown, links: links, tracking: tracking)
        }
    }

    private struct IndexedEntry: Identifiable {
        let index: Int
        let entry: MangaLibraryEntry
        var id: String { entry.id }
    }

    @ViewBuilder
    private func grid(_ entries: [MangaLibraryEntry], links: [String: MangaSourceLink], tracking: [String: SeriesTracking]) -> some View {
        let items = entries.enumerated().map { IndexedEntry(index: $0.offset, entry: $0.element) }
        Group {
            if layout.isGrid {
                SeriesGrid(items, collection: .saved, identifier: "saved-series-grid") { item in
                    cell(item.entry, link: link(item.entry, in: links), tracking: tracking[item.entry.id] ?? .local, asRow: false)
                        .accessibilityIdentifier("manga-saved-title-\(item.index)")
                }
            } else {
                SeriesList(items: items, identifier: "saved-series-list") { item in
                    cell(item.entry, link: link(item.entry, in: links), tracking: tracking[item.entry.id] ?? .local, asRow: true)
                        .accessibilityIdentifier("manga-saved-title-\(item.index)")
                }
            }
        }
        .environment(\.keepsArtwork, true)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = max(1, $0) }
    }

    @ViewBuilder
    private func cell(_ entry: MangaLibraryEntry, link: MangaSourceLink?, tracking: SeriesTracking, asRow: Bool) -> some View {
        let card = Group {
            if asRow {
                SavedSeriesRow(record: entry.primary, tracking: tracking, sources: entry.sources.count,
                               posterWidth: posters.seriesRowWidth(in: gridWidth, accessible: textSize.isAccessibilitySize),
                               selecting: selecting, selected: selection.contains(entry.id))
            } else {
                SavedSeriesCard(record: entry.primary, tracking: tracking, sources: entry.sources.count,
                                showsDetails: showsDetails, selecting: selecting, selected: selection.contains(entry.id))
            }
        }
        if selecting {
            Button { toggle(entry.id) } label: { card }.buttonStyle(.plain)
        } else {
            SavedSeriesLink(title: entry.primary.title, link: link) { card }
                .buttonStyle(.plain)
                .contextMenu {
                    NavigationLink(value: MangaTitleRoute(title: entry.primary.title, resume: true)) {
                        Label("Continue reading", systemImage: "play.fill")
                    }
                    if link != nil {
                        NavigationLink(value: MangaTitleRoute(title: entry.primary.title)) {
                            Label("Open \(entry.primary.title.source.name) page", systemImage: "book")
                        }
                    }
                    if entry.hasSeveralSources {
                        Button("Compare \(entry.sources.count) sources", systemImage: "square.stack") { comparing = SeriesRef(id: entry.primary.id) }
                    }
                    Button(entry.hasSeveralSources ? "Link another source…" : "Link with another series…", systemImage: "link.badge.plus") {
                        linking = SeriesRef(id: entry.primary.id)
                    }.disabled(entry.sources.count >= MangaSeriesGroup.maximumMembers)
                    SavedCategoryMenu(seriesIDs: entry.memberIDs) { choosingCategories = entry.memberIDs }
                    Button("Migrate to another source…", systemImage: "arrow.triangle.swap") {
                        migrating = MigrationRequest(ids: [entry.id], searching: true)
                    }
                    Button("Select series", systemImage: "checkmark.circle") {
                        withAnimation { selecting = true; selection = [entry.id] }
                    }
                    Divider()
                    Button("Remove from saved", systemImage: "bookmark.slash", role: .destructive) { removal = [entry] }
                } preview: {
                    // The system hosts the preview away from this screen: give it what it reads.
                    SavedSeriesPreview(entry: entry, tracking: tracking)
                        .environmentObject(extensions)
                        .environment(\.keepsArtwork, true)
                }
        }
    }

    @ViewBuilder
    private func emptyState(entries: [MangaLibraryEntry]) -> some View {
        if entries.isEmpty {
            ContentUnavailableView {
                Label("Your next story belongs here", systemImage: "books.vertical")
            } description: { Text("Save series from a source to keep their covers and reading progress together, or bring your library over from Tachimanga.") }
            actions: {
                NavigationLink("Browse sources", value: MangaReadingDestination.sources).buttonStyle(.borderedProminent)
                Button("Import from Tachimanga", systemImage: "tray.and.arrow.down") { importing = true }.buttonStyle(.bordered)
                    .accessibilityIdentifier("saved-series-import")
            }
        } else if let category = selectedCategory, query.isEmpty, filter == .all {
            ContentUnavailableView {
                Label("Nothing in \(category.name) yet", systemImage: "folder")
            } description: { Text("Touch and hold a series, or tap Select, to add series to this category.") }
            actions: { Button("Show all series") { withAnimation { categoryID = "" } }.buttonStyle(.bordered) }
        } else if filter == .several, query.isEmpty {
            ContentUnavailableView {
                Label("No series with several sources", systemImage: "square.stack")
            } description: {
                Text("When you save a series you already have from another source, choose Link to read both from one entry. You can also select series here and tap Link.")
            }
        } else {
            ContentUnavailableView.search(text: query)
        }
    }

    private func comparisons(entries: [MangaLibraryEntry], links: [String: MangaSourceLink]) -> some View {
        let pairs = catalog.pairs(in: entries).filter { matches($0.first) || matches($0.second) }
        return DuplicateReviewList(
            pairs: pairs,
            link: { link($0, in: links) },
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

    /// Floats over the list while selecting: the count, a hint, and what can be done with the selection.
    private func selectionBar(_ shown: [MangaLibraryEntry]) -> some View {
        let chosen = shown.filter { selection.contains($0.id) }
        let sourceCount = chosen.reduce(0) { $0 + $1.sources.count }
        let canLink = chosen.count >= 2 && sourceCount <= MangaSeriesGroup.maximumMembers
        let allShown = !shown.isEmpty && shown.allSatisfy { selection.contains($0.id) }
        let hint: String = {
            switch chosen.count {
            case 0: return "Tap series to select them"
            case 1: return "Select another to link them as one"
            default:
                return sourceCount > MangaSeriesGroup.maximumMembers
                    ? "One series can link up to \(MangaSeriesGroup.maximumMembers) sources"
                    : "Link as one series with \(sourceCount) sources"
            }
        }()
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button { withAnimation(AppMotion.content(reduceMotion)) { endSelection() } } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.bold))
                        .frame(width: 34, height: 34).background(Color.white.opacity(0.1), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Done selecting").accessibilityIdentifier("saved-selection-done")
                VStack(alignment: .leading, spacing: 1) {
                    Text(chosen.isEmpty ? "Select series" : "\(chosen.count) selected")
                        .font(.headline).monospacedDigit().contentTransition(.numericText())
                    Text(hint).font(.caption).foregroundStyle(sourceCount > MangaSeriesGroup.maximumMembers ? Color.orange : .secondary)
                        .lineLimit(1).contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button(allShown ? "Deselect all" : "Select all") { toggleSelectAll() }
                    .font(.subheadline.weight(.semibold)).disabled(shown.isEmpty)
                    .accessibilityIdentifier("saved-selection-all")
            }
            HStack(spacing: 8) {
                Button { linkingSelection = chosen } label: {
                    Label("Link", systemImage: "link").frame(maxWidth: .infinity)
                }
                .buttonStyle(SelectionActionStyle(prominent: canLink))
                .disabled(!canLink)
                .accessibilityHint("Links the selected series as one series with several sources")
                .accessibilityIdentifier("saved-selection-link")
                Button { choosingCategories = chosen.flatMap(\.memberIDs) } label: {
                    Label("Categories", systemImage: "folder").frame(maxWidth: .infinity)
                }
                .buttonStyle(SelectionActionStyle(prominent: false))
                .disabled(chosen.isEmpty)
                .accessibilityIdentifier("saved-selection-categories")
                Button(role: .destructive) { removal = chosen } label: {
                    Label("Remove", systemImage: "bookmark.slash").frame(maxWidth: .infinity)
                }
                .buttonStyle(SelectionActionStyle(prominent: false, destructive: true))
                .disabled(chosen.isEmpty)
                .accessibilityIdentifier("saved-selection-remove")
                Menu {
                    Button("Migrate to another source…", systemImage: "arrow.triangle.swap") {
                        let ids = chosen.map(\.id)
                        withAnimation(AppMotion.content(reduceMotion)) { endSelection() }
                        migrating = MigrationRequest(ids: ids, searching: true)
                    }
                    .accessibilityIdentifier("saved-selection-migrate")
                } label: {
                    Image(systemName: "ellipsis").font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                        .frame(width: 44, height: 44).background(Color.white.opacity(0.1), in: Circle())
                        .contentShape(Circle())
                }
                .disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.4 : 1)
                .accessibilityLabel("More actions").accessibilityIdentifier("saved-selection-more")
            }
            .labelStyle(SelectionLabelStyle(compact: !regular))
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
        .frame(maxWidth: 560)
        .padding(.horizontal, 14).padding(.bottom, 6)
        .animation(.snappy(duration: reduceMotion ? 0.12 : 0.25), value: chosen.count)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }
    private func toggleSelectAll() {
        let entries = entries
        let ids = Set(visible(entries, links: linkByTitle, tracking: trackingMap(entries)).map(\.id))
        withAnimation(.snappy(duration: 0.2)) {
            if !ids.isEmpty && ids.isSubset(of: selection) { selection.subtract(ids) } else { selection.formUnion(ids) }
        }
    }
    private func endSelection() { selecting = false; selection = [] }

    private var removalTitle: String {
        removal.count == 1 ? "Remove “\(removal[0].primary.title.manga.title)” from saved?" : "Remove \(removal.count) series from saved?"
    }

    // MARK: Continue reading and discover

    private var continueReading: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Continue reading").font(.headline)
                Spacer()
                NavigationLink(value: MangaReadingDestination.history) {
                    Text("History").font(.subheadline.weight(.medium))
                }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(reading.onePerSeries(history).prefix(8)) { recent in
                        NavigationLink(value: MangaTitleRoute(title: recent.title, resume: true)) {
                            continueCard(recent).frame(width: regular ? 340 : 300)
                        }.buttonStyle(.plain)
                    }
                }.scrollTargetLayout()
            }
            .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).scrollClipDisabled()
            .environment(\.keepsArtwork, true)
        }
        .transition(.opacity)
    }

    private func continueCard(_ record: MangaReadingRecord) -> some View {
        HStack(spacing: 14) {
            MangaCover(title: record.title, width: 72).frame(width: 72, height: 108).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 6) {
                Text(record.title.manga.title).font(.headline).lineLimit(2)
                Text(record.title.source.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                if let url = record.lastChapterURL, let point = record.position(for: url) {
                    Text(point.chapterName).font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(1)
                    ProgressView(value: point.completed ? 1 : Double(point.pageIndex + 1) / Double(max(point.pageCount, 1)))
                        .tint(Theme.accent).accessibilityLabel("Chapter progress")
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent).accessibilityHidden(true)
        }
        .padding(12).frame(height: 132)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine).accessibilityHint("Continues reading")
    }

    private var discoverCard: some View {
        NavigationLink(value: MangaSearchRoute(titles: [])) {
            HStack(spacing: 14) {
                Image(systemName: "sparkle.magnifyingglass").font(.title2)
                    .frame(width: 48, height: 48).background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Find your next story").font(.headline)
                    Text("Search across your installed sources").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.subheadline.bold())
            }.foregroundStyle(Theme.accent).padding(16)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.accent.opacity(0.18)))
        }.buttonStyle(.plain).accessibilityIdentifier("manga-discover-stories")
    }
}

/// The selection bar's buttons: the main action filled with the accent once it can run.
private struct SelectionActionStyle: ButtonStyle {
    let prominent: Bool
    var destructive = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(prominent ? Color.black : destructive ? Color.red : Color.primary)
            .frame(minHeight: 44)
            .padding(.horizontal, 10)
            .background(prominent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.1)), in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: prominent)
    }
}

/// Icons and titles on wide screens; titles alone on a phone, so three actions fit.
private struct SelectionLabelStyle: LabelStyle {
    let compact: Bool
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if compact {
            configuration.title
        } else {
            HStack(spacing: 6) { configuration.icon; configuration.title }
        }
    }
}
