import SwiftUI
import AnimeCore

/// The Saved series page: Continue reading, then the saved grid with the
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

    enum Filter: String, CaseIterable {
        case all = "All series", several = "Several sources", linked = "Linked", unlinked = "Not linked", duplicates = "Possible duplicates"
        var icon: String {
            switch self {
            case .all: return "square.grid.2x2"
            case .several: return "square.stack"
            case .linked: return "link"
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
    @AppStorage("savedSeries.columns.compact") private var compactColumns = 0
    @AppStorage("savedSeries.columns.regular") private var regularColumns = 0
    @AppStorage("savedSeries.details") private var showsDetails = true
    @Namespace private var chipSelection
    @State private var gridWidth: CGFloat = 360
    @State private var pinch: CGFloat = 1
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var removal: [MangaLibraryEntry] = []
    @State private var linkingSelection: [MangaLibraryEntry] = []
    @State private var editingCategories = false
    @State private var importing = false
    @State private var choosingCategories: [String]?
    /// A series whose sources are being compared, or that's being linked with another.
    @State private var comparing: SeriesRef?
    @State private var linking: SeriesRef?
    @StateObject private var sourcesLoader = LinkedSourcesLoader()

    private struct SeriesRef: Identifiable { let id: String }

    /// Pull to refresh: the saved list is local, so only its sources are checked.
    private func refreshSources(_ shown: [MangaLibraryEntry]) async {
        LibraryRefreshCenter.shared.check(sources: shown.flatMap { $0.sources.map(\.title) }, covers: [],
                                          extensions: extensions, reading: reading)
    }

    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var regular: Bool { sizeClass == .regular }
    private var preferredColumns: Int {
        get { regular ? regularColumns : compactColumns }
    }
    private func setPreferredColumns(_ value: Int) {
        if regular { regularColumns = value } else { compactColumns = value }
    }
    private var columnCount: Int { SavedGridSize.columns(width: gridWidth, preferred: preferredColumns, regular: regular) }
    private var cardWidth: CGFloat { SavedGridSize.cardWidth(width: gridWidth, columns: columnCount) }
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

    var body: some View {
        let entries = entries
        let linkMap = linkByTitle
        let shown = visible(entries, links: linkMap)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if !history.isEmpty && query.isEmpty && !selecting { continueReading }
                VStack(alignment: .leading, spacing: 14) {
                    header(total: entries.count, shown: shown.count)
                    if !categories.categories.isEmpty || !entries.isEmpty { categoryStrip(entries) }
                    if filter != .all { activeFilter }
                    content(entries: entries, shown: shown, links: linkMap)
                }
                if !selecting { discoverCard }
            }
            .padding(18).padding(.bottom, selecting ? 80 : 0)
            .frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        // Checks the shown series' sources for new chapters; the status below follows it.
        .refreshable { await refreshSources(shown) }
        .libraryRefreshStatus()
        .accessibilityIdentifier("manga-library")
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { if selecting { selectionBar(shown) } }
        .animation(AppMotion.content(reduceMotion), value: selecting)
        .animation(AppMotion.content(reduceMotion), value: columnCount)
        .sensoryFeedback(.selection, trigger: columnCount)
        .onChange(of: categories.categories) { _, value in
            if !categoryID.isEmpty, !value.contains(where: { $0.id.uuidString == categoryID }) { categoryID = "" }
        }
        .onChange(of: filter) { _, value in if value == .duplicates { endSelection() } }
        .sheet(isPresented: $importing) { LibraryImportSheet() }
        .sheet(isPresented: $editingCategories) {
            AppNavigationStack { SavedCategoryEditor(savedIDs: Set(entries.map(\.primary.id))) }.presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(get: { choosingCategories.map(CategoryChoice.init) }, set: { choosingCategories = $0?.ids })) { choice in
            AppNavigationStack {
                SavedCategoryPicker(seriesIDs: choice.ids, title: choice.title)
            }.presentationDetents([.medium, .large])
        }
        .sheet(item: $comparing) { series in
            LinkedSourcesSheet(titleID: series.id, loader: sourcesLoader) { _ in }
        }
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
    private func visible(_ entries: [MangaLibraryEntry], links: [String: MangaSourceLink]) -> [MangaLibraryEntry] {
        let filtered = entries.filter { entry in
            if let category = selectedCategory, !inCategory(entry, category) { return false }
            guard matches(entry) else { return false }
            switch filter {
            case .all, .duplicates: return true
            case .several: return entry.hasSeveralSources
            case .linked: return link(entry, in: links) != nil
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
            if selecting {
                Text(selection.isEmpty ? "Select series" : "\(selection.count) selected")
                    .font(.title3.bold()).contentTransition(.numericText())
                Spacer(minLength: 8)
                Button(selection.count == shown && shown > 0 ? "Deselect all" : "Select all") { toggleSelectAll() }
                    .font(.subheadline.weight(.medium)).disabled(shown == 0)
                Button("Done") { withAnimation { endSelection() } }
                    .font(.subheadline.bold()).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .tint(Theme.accent).foregroundStyle(.black)
            } else {
                Text("Saved series").font(.title3.bold())
                Text("\(total)").font(.caption.weight(.semibold)).monospacedDigit()
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(.white.opacity(0.08), in: Capsule()).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if total > 0 && filter != .duplicates {
                    Button("Select") { withAnimation { selecting = true } }
                        .font(.subheadline.weight(.medium)).accessibilityIdentifier("saved-series-select")
                }
                HStack(spacing: 4) {
                    filterMenu
                    displayMenu
                }
            }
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
            Picker("Columns", selection: Binding(get: { preferredColumns }, set: { value in
                withAnimation(AppMotion.content(reduceMotion)) { setPreferredColumns(value) }
            })) {
                Text("Automatic").tag(0)
                ForEach(Array(SavedGridSize.range(regular: regular)), id: \.self) { Text("\($0) columns").tag($0) }
            }
            Toggle("Show source and unread", isOn: $showsDetails.animation(AppMotion.content(reduceMotion)))
            Divider()
            Button("Edit categories", systemImage: "folder.badge.gearshape") { editingCategories = true }
            Button("Import from Tachimanga…", systemImage: "tray.and.arrow.down") { importing = true }
        } label: {
            controlIcon("square.grid.2x2", active: preferredColumns != 0)
        }
        .accessibilityLabel("Grid size and categories").accessibilityIdentifier("saved-series-display")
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
    private func content(entries: [MangaLibraryEntry], shown: [MangaLibraryEntry], links: [String: MangaSourceLink]) -> some View {
        if filter == .duplicates {
            comparisons(entries: entries, links: links)
        } else if shown.isEmpty {
            emptyState(entries: entries)
        } else {
            grid(shown, links: links)
        }
    }

    private func grid(_ entries: [MangaLibraryEntry], links: [String: MangaSourceLink]) -> some View {
        let width = cardWidth
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SavedGridSize.spacing, alignment: .top), count: columnCount),
                         spacing: showsDetails && width >= 110 ? 18 : SavedGridSize.spacing) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                cell(entry, link: link(entry, in: links), width: width)
                    .accessibilityIdentifier("manga-saved-title-\(index)")
            }
        }
        .environment(\.keepsArtwork, true)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = max(1, $0) }
        .scaleEffect(pinch, anchor: .top)
        .simultaneousGesture(
            MagnifyGesture(minimumScaleDelta: 0.04)
                .onChanged { value in pinch = min(max(value.magnification, 0.9), 1.1) }
                .onEnded { value in
                    let current = columnCount, range = SavedGridSize.range(regular: regular)
                    let next = value.magnification > 1.15 ? current - 1 : value.magnification < 0.87 ? current + 1 : current
                    withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.3)) {
                        pinch = 1
                        if next != current, range.contains(next) { setPreferredColumns(next) }
                    }
                }
        )
    }

    @ViewBuilder
    private func cell(_ entry: MangaLibraryEntry, link: MangaSourceLink?, width: CGFloat) -> some View {
        let card = SavedSeriesCard(record: entry.primary, linked: link != nil, sources: entry.sources.count, width: width,
                                   showsDetails: showsDetails, selecting: selecting, selected: selection.contains(entry.id))
        if selecting {
            Button { toggle(entry.id) } label: { card }.buttonStyle(.plain)
        } else {
            NavigationLink { destination(entry, link: link) } label: { card }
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
                    Button("Select", systemImage: "checkmark.circle") {
                        withAnimation { selecting = true; selection = [entry.id] }
                    }
                    Divider()
                    Button("Remove from saved", systemImage: "bookmark.slash", role: .destructive) { removal = [entry] }
                } preview: {
                    SavedSeriesCard(record: entry.primary, linked: link != nil, sources: entry.sources.count, width: 220, showsDetails: false)
                        .frame(width: 220)
                        .environment(\.keepsArtwork, true)
                }
        }
    }

    /// A series linked to MangaBaka opens its one series page; others open the source they read from.
    @ViewBuilder
    private func destination(_ entry: MangaLibraryEntry, link: MangaSourceLink?) -> some View {
        if let link { LinkedSavedStoryView(link: link) } else { MangaTitleDetailView(title: entry.primary.title) }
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
        let byRecord = Dictionary(entries.flatMap { entry in entry.memberIDs.map { ($0, entry) } }, uniquingKeysWith: { first, _ in first })
        let pairs = catalog.pairs.filter { pair in
            guard let a = byRecord[pair.first], let b = byRecord[pair.second], a.id != b.id else { return false }
            return matches(a) || matches(b)
        }
        let width = min(220, SavedGridSize.cardWidth(width: gridWidth - 24, columns: 2))
        return LazyVStack(alignment: .leading, spacing: 16) {
            if pairs.isEmpty {
                ContentUnavailableView("No duplicates found", systemImage: "square.on.square",
                                       description: Text("Series saved from more than one source show up here, so you can link them as one."))
            }
            ForEach(pairs) { pair in
                if let first = byRecord[pair.first], let second = byRecord[pair.second] {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(pair.match.rawValue, systemImage: pair.match == .duplicate ? "square.on.square.fill" : "square.on.square")
                            .font(.headline)
                        HStack(alignment: .top, spacing: 12) {
                            ForEach([first, second], id: \.id) { entry in
                                VStack(alignment: .leading, spacing: 8) {
                                    NavigationLink { destination(entry, link: link(entry, in: links)) } label: {
                                        SavedSeriesCard(record: entry.primary, linked: link(entry, in: links) != nil,
                                                        sources: entry.sources.count, width: width)
                                    }.buttonStyle(.plain)
                                    Text(LinkedSourceText.summary(entry.primary)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    if let url = entry.primary.lastChapterURL, let point = entry.primary.position(for: url) {
                                        Text(point.chapterName).font(.caption.bold()).lineLimit(1)
                                        Text("Page \(point.pageIndex + 1) of \(point.pageCount)").font(.caption).foregroundStyle(.secondary)
                                    } else { Text("Not started").font(.caption).foregroundStyle(.secondary) }
                                    Button("Remove", role: .destructive) { removal = [entry] }
                                        .font(.subheadline).buttonStyle(.bordered).buttonBorderShape(.capsule)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        HStack(spacing: 10) {
                            Button {
                                Task { await link([first, second]) }
                            } label: { Label("Link as one series", systemImage: "link") }
                                .font(.subheadline.weight(.semibold)).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                                .tint(Theme.accent).foregroundStyle(.black)
                                .disabled(first.sources.count + second.sources.count > MangaSeriesGroup.maximumMembers)
                                .accessibilityIdentifier("saved-duplicate-link")
                            Button("Not a duplicate") { withAnimation { catalog.ignore(pair) } }
                                .font(.subheadline.weight(.medium)).buttonStyle(.bordered).buttonBorderShape(.capsule)
                        }
                    }.padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
                }
            }
        }
        .environment(\.keepsArtwork, true)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = max(1, $0) }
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

    private func selectionBar(_ shown: [MangaLibraryEntry]) -> some View {
        let chosen = shown.filter { selection.contains($0.id) }
        let sourceCount = chosen.reduce(0) { $0 + $1.sources.count }
        return HStack(spacing: 10) {
            Button { choosingCategories = chosen.flatMap(\.memberIDs) } label: {
                Label("Categories", systemImage: "folder").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black)
            .accessibilityIdentifier("saved-selection-categories")
            .disabled(chosen.isEmpty)
            Button { linkingSelection = chosen } label: {
                Label("Link", systemImage: "link").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(chosen.count < 2 || sourceCount > MangaSeriesGroup.maximumMembers)
            .accessibilityHint("Links the selected series as one series with several sources")
            .accessibilityIdentifier("saved-selection-link")
            Button(role: .destructive) { removal = chosen } label: {
                Label("Remove", systemImage: "bookmark.slash").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).accessibilityIdentifier("saved-selection-remove")
            .disabled(chosen.isEmpty)
        }
        .font(.subheadline.weight(.semibold)).controlSize(.large).buttonBorderShape(.capsule)
        .labelStyle(SelectionLabelStyle(compact: !regular))
        .padding(10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .frame(maxWidth: 560)
        .padding(.horizontal, 18).padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }
    private func toggleSelectAll() {
        let ids = Set(visible(entries, links: linkByTitle).map(\.id))
        withAnimation(.snappy(duration: 0.2)) { selection = selection == ids ? [] : ids }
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
                        NavigationLink { MangaTitleDetailView(title: recent.title, resumeOnOpen: true) } label: {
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
