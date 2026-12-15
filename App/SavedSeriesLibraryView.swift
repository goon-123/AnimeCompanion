import SwiftUI
import AnimeCore

/// The Saved series page: Continue reading, then the saved grid with the
/// person's categories, filters, grid size and multi-select.
struct SavedSeriesLibraryView: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var categories: SavedCategoryStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let query: String
    let history: [MangaReadingRecord]

    enum Filter: String, CaseIterable {
        case all = "All series", linked = "Linked", unlinked = "Not linked", duplicates = "Possible duplicates"
        var icon: String {
            switch self {
            case .all: return "square.grid.2x2"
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
    @State private var removal: [MangaReadingRecord] = []
    @State private var editingCategories = false
    @State private var importing = false
    @State private var choosingCategories: [String]?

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

    private var saved: [MangaReadingRecord] { reading.state.records.filter { $0.saved && (showMature || !$0.title.source.adult) } }
    /// Saved series ID → its MangaBaka link for the connected account.
    private var linkByTitle: [String: MangaSourceLink] {
        guard account.connected, let id = account.profile?.id else { return [:] }
        return Dictionary(links.state.links.values.filter { $0.library.accountID == id }.map { ($0.title.id, $0) },
                          uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
    }

    var body: some View {
        let saved = saved
        let linkMap = linkByTitle
        let shown = visible(saved, links: linkMap)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if !history.isEmpty && query.isEmpty && !selecting { continueReading }
                VStack(alignment: .leading, spacing: 14) {
                    header(total: saved.count, shown: shown.count)
                    if !categories.categories.isEmpty || !saved.isEmpty { categoryStrip(saved) }
                    if filter != .all { activeFilter }
                    content(saved: saved, shown: shown, links: linkMap)
                }
                if !selecting { discoverCard }
            }
            .padding(18).padding(.bottom, selecting ? 80 : 0)
            .frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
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
            AppNavigationStack { SavedCategoryEditor(savedIDs: Set(saved.map(\.id))) }.presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(get: { choosingCategories.map(CategoryChoice.init) }, set: { choosingCategories = $0?.ids })) { choice in
            AppNavigationStack {
                SavedCategoryPicker(seriesIDs: choice.ids, title: choice.ids.count == 1 ? "Categories" : "\(choice.ids.count) series")
            }.presentationDetents([.medium, .large])
        }
        .confirmationDialog(removalTitle, isPresented: Binding(get: { !removal.isEmpty }, set: { if !$0 { removal = [] } }),
                            titleVisibility: .visible) {
            Button(removal.count == 1 ? "Remove from saved" : "Remove \(removal.count) series", role: .destructive) {
                let titles = removal.map(\.title)
                Task { for title in titles { await reading.save(title, saved: false) } }
                withAnimation { endSelection() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Reading progress is kept.") }
    }

    private struct CategoryChoice: Identifiable { let ids: [String]; var id: String { ids.joined(separator: "|") } }

    // MARK: Filtering

    private func matches(_ entry: MangaReadingRecord) -> Bool {
        if query.isEmpty || entry.title.manga.title.localizedCaseInsensitiveContains(query) { return true }
        let key = SavedIdentity.normalize(query)
        guard !key.isEmpty else { return false }
        return catalog.identities[entry.id]?.titles.contains { SavedIdentity.normalize($0).contains(key) } ?? false
    }
    private func visible(_ saved: [MangaReadingRecord], links: [String: MangaSourceLink]) -> [MangaReadingRecord] {
        let inCategory = selectedCategory.map { category in saved.filter { categories.value.contains($0.id, in: category.id) } } ?? saved
        let filtered = inCategory.filter { entry in
            guard matches(entry) else { return false }
            switch filter {
            case .all, .duplicates: return true
            case .linked: return links[entry.id] != nil
            case .unlinked: return links[entry.id] == nil
            }
        }
        return filtered.sorted { left, right in
            switch order {
            case .recent:
                if left.lastReadAt != right.lastReadAt { return (left.lastReadAt ?? .distantPast) > (right.lastReadAt ?? .distantPast) }
            case .added: break
            case .title:
                return left.title.manga.title.localizedStandardCompare(right.title.manga.title) == .orderedAscending
            case .unread:
                if left.unreadCount != right.unreadCount { return (left.unreadCount ?? -1) > (right.unreadCount ?? -1) }
            }
            return (left.savedAt ?? left.addedAt) > (right.savedAt ?? right.addedAt)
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

    private func categoryStrip(_ saved: [MangaReadingRecord]) -> some View {
        let ids = Set(saved.map(\.id))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", count: saved.count, selected: selectedCategory == nil) { categoryID = "" }
                ForEach(categories.categories) { category in
                    chip(category.name, count: categories.value.count(in: category.id, among: ids),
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
    private func content(saved: [MangaReadingRecord], shown: [MangaReadingRecord], links: [String: MangaSourceLink]) -> some View {
        if filter == .duplicates {
            comparisons(saved: saved, links: links)
        } else if shown.isEmpty {
            emptyState(saved: saved)
        } else {
            grid(shown, links: links)
        }
    }

    private func grid(_ entries: [MangaReadingRecord], links: [String: MangaSourceLink]) -> some View {
        let width = cardWidth
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SavedGridSize.spacing, alignment: .top), count: columnCount),
                         spacing: showsDetails && width >= 110 ? 18 : SavedGridSize.spacing) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                cell(entry, link: links[entry.id], width: width)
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
    private func cell(_ entry: MangaReadingRecord, link: MangaSourceLink?, width: CGFloat) -> some View {
        let card = SavedSeriesCard(record: entry, linked: link != nil, width: width, showsDetails: showsDetails,
                                   selecting: selecting, selected: selection.contains(entry.id))
        if selecting {
            Button { toggle(entry.id) } label: { card }.buttonStyle(.plain)
        } else {
            NavigationLink { destination(entry, link: link) } label: { card }
                .buttonStyle(.plain)
                .contextMenu {
                    NavigationLink(value: MangaTitleRoute(title: entry.title, resume: true)) {
                        Label("Continue reading", systemImage: "play.fill")
                    }
                    if link != nil {
                        NavigationLink(value: MangaTitleRoute(title: entry.title)) {
                            Label("Open \(entry.title.source.name) page", systemImage: "book")
                        }
                    }
                    SavedCategoryMenu(seriesID: entry.id) { choosingCategories = [entry.id] }
                    Button("Select", systemImage: "checkmark.circle") {
                        withAnimation { selecting = true; selection = [entry.id] }
                    }
                    Divider()
                    Button("Remove from saved", systemImage: "bookmark.slash", role: .destructive) { removal = [entry] }
                } preview: {
                    SavedSeriesCard(record: entry, linked: link != nil, width: 220, showsDetails: false).frame(width: 220)
                        .environment(\.keepsArtwork, true)
                }
        }
    }

    /// A linked series opens its one series page; others open their source page.
    @ViewBuilder
    private func destination(_ entry: MangaReadingRecord, link: MangaSourceLink?) -> some View {
        if let link { LinkedSavedStoryView(link: link) } else { MangaTitleDetailView(title: entry.title) }
    }

    @ViewBuilder
    private func emptyState(saved: [MangaReadingRecord]) -> some View {
        if saved.isEmpty {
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
        } else {
            ContentUnavailableView.search(text: query)
        }
    }

    private func comparisons(saved: [MangaReadingRecord], links: [String: MangaSourceLink]) -> some View {
        let records = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pairs = catalog.pairs.filter { pair in
            guard let a = records[pair.first], let b = records[pair.second] else { return false }
            return matches(a) || matches(b)
        }
        let width = min(220, SavedGridSize.cardWidth(width: gridWidth - 24, columns: 2))
        return LazyVStack(alignment: .leading, spacing: 16) {
            if pairs.isEmpty {
                ContentUnavailableView("No duplicates found", systemImage: "square.on.square",
                                       description: Text("Series saved from more than one source show up here."))
            }
            ForEach(pairs) { pair in
                VStack(alignment: .leading, spacing: 12) {
                    Label(pair.match.rawValue, systemImage: pair.match == .duplicate ? "square.on.square.fill" : "square.on.square")
                        .font(.headline)
                    HStack(alignment: .top, spacing: 12) {
                        ForEach([pair.first, pair.second], id: \.self) { id in
                            if let record = records[id] {
                                VStack(alignment: .leading, spacing: 8) {
                                    NavigationLink { destination(record, link: links[id]) } label: {
                                        SavedSeriesCard(record: record, linked: links[id] != nil, width: width)
                                    }.buttonStyle(.plain)
                                    if let url = record.lastChapterURL, let point = record.position(for: url) {
                                        Text(point.chapterName).font(.caption.bold()).lineLimit(1)
                                        Text("Page \(point.pageIndex + 1) of \(point.pageCount)").font(.caption).foregroundStyle(.secondary)
                                    } else { Text("Not started").font(.caption).foregroundStyle(.secondary) }
                                    Button("Remove", role: .destructive) { removal = [record] }
                                        .font(.subheadline).buttonStyle(.bordered).buttonBorderShape(.capsule)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    Button("Not a duplicate") { withAnimation { catalog.ignore(pair) } }
                        .font(.subheadline.weight(.medium)).buttonStyle(.bordered).buttonBorderShape(.capsule)
                }.padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .environment(\.keepsArtwork, true)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = max(1, $0) }
    }

    // MARK: Selection

    private func selectionBar(_ shown: [MangaReadingRecord]) -> some View {
        let chosen = shown.filter { selection.contains($0.id) }
        return HStack(spacing: 10) {
            Button { choosingCategories = chosen.map(\.id) } label: {
                Label("Categories", systemImage: "folder").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black)
            .accessibilityIdentifier("saved-selection-categories")
            Button(role: .destructive) { removal = chosen } label: {
                Label("Remove", systemImage: "bookmark.slash").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).accessibilityIdentifier("saved-selection-remove")
        }
        .font(.subheadline.weight(.semibold)).controlSize(.large).buttonBorderShape(.capsule)
        .disabled(chosen.isEmpty)
        .padding(10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .frame(maxWidth: 520)
        .padding(.horizontal, 18).padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }
    private func toggleSelectAll() {
        let ids = Set(visible(saved, links: linkByTitle).map(\.id))
        withAnimation(.snappy(duration: 0.2)) { selection = selection == ids ? [] : ids }
    }
    private func endSelection() { selecting = false; selection = [] }

    private var removalTitle: String {
        removal.count == 1 ? "Remove “\(removal[0].title.manga.title)” from saved?" : "Remove \(removal.count) series from saved?"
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
                    ForEach(history.prefix(8)) { recent in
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
