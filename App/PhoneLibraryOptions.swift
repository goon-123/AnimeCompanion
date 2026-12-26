import SwiftUI
import AnimeCore

/// The iPhone's library options: how covers look, their order, the lists, and
/// everything the library leads to, as plain rows.
struct PhoneLibraryOptions: View {
    @ObservedObject var page: LibraryPageState
    let section: LibrarySection
    /// The library has an iPad's width.
    var regular = false
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @AppStorage(LibraryViewPresets.storageKey) private var presets = ""

    var body: some View {
        AppNavigationStack {
            List {
                PhoneLookOptions(collection: section.collection, page: page, regular: regular).listRowBackground(Theme.surface)
                Section("Order") { order }.listRowBackground(Theme.surface)
                if section == .saved { PhoneLocalOptions(page: page).listRowBackground(Theme.surface) }
                else { Section("Lists") { lists }.listRowBackground(Theme.surface) }
                Section { files } header: { Text("Your files and accounts") } footer: { footnote }.listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
            .accessibilityIdentifier("library-controls-page")
            .navigationTitle("Library options").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { page.controls = false }.accessibilityIdentifier("library-controls-done") }
            }
        }.presentationDragIndicator(.visible).tint(Theme.accent)
    }

    @ViewBuilder private var order: some View {
        switch section {
        case .all: PhoneReadingOrder(scope: .combined)
        case .anime: PhoneAnimeOrder()
        case .written: PhoneReadingOrder(scope: .reading)
        case .saved: PhoneSavedOrder()
        }
    }
    @ViewBuilder private var lists: some View {
        if section == .all {
            PageLink { LibrarySavedViewsPage(page: page) } label: {
                PhoneOptionLabel(title: "Saved views", value: LibraryViewPresets(saved: presets).items.count.formatted())
            }.accessibilityIdentifier("library-saved-views")
        }
        PhoneFirstShelf(scope: section == .all ? .combined : (section == .anime ? .anime : .reading))
        if section != .anime {
            PageLink { MangaBakaContentSettingsView().toolbar(.visible, for: .navigationBar) } label: {
                PhoneOptionLabel(title: "Content ratings", value: anime.mangaBakaContent.summary)
            }.accessibilityIdentifier("library-content-ratings")
        }
    }
    @ViewBuilder private var files: some View {
        PhoneOption(title: "TorBox files", page: page, request: .torBox).accessibilityIdentifier("library-torbox-files")
        PhoneOption(title: "Reading history", page: page, request: .history).accessibilityIdentifier("saved-series-history")
        PhoneOption(title: "Installed sources", value: "\(sourceCount)", page: page, request: .sources).accessibilityIdentifier("saved-series-sources")
        PhoneOption(title: "Search installed sources", page: page, request: .searchSources).accessibilityIdentifier("saved-series-search-sources")
        PhoneOption(title: "Manage sources", page: page, request: .manageSources).accessibilityIdentifier("saved-series-manage-sources")
        if let sync { PhoneOption(title: "Sync now", value: sync.value, page: page, request: .sync).accessibilityIdentifier("library-sync") }
        if section == .written && !books.connected { PhoneOption(title: "Connect MangaBaka", page: page, request: .connectReading) }
        PhoneOption(title: "Account and settings", page: page, request: .settings).accessibilityIdentifier("library-settings")
    }
    private struct Sync { let value: String? }
    /// What "Sync now" refreshes here, or nil when nothing is connected.
    private var sync: Sync? {
        switch section {
        case .all:
            guard anime.isSignedIn || books.connected else { return nil }
            return Sync(value: !books.connected ? "AniList" : anime.isSignedIn ? "Both lists" : "MangaBaka")
        case .anime: return anime.isSignedIn ? Sync(value: ago(anime.savedAt)) : nil
        case .written: return books.connected ? Sync(value: ago(books.librarySyncedAt)) : nil
        case .saved: return nil
        }
    }
    private var sourceCount: Int {
        let mature = anime.mangaBakaContent.allowsMatureSources
        return extensions.state.installations.filter { $0.enabled && (mature || !$0.descriptor.adult) }.map(\.activeSources.count).reduce(0, +)
    }
    @ViewBuilder private var footnote: some View {
        switch section {
        case .all: Text("Anime progress syncs with AniList. Reading progress syncs with MangaBaka.")
        case .anime: Text("Yellow is behind the original broadcast, green is caught up. Countdowns use the original broadcast. Dub means English audio is out.")
        case .written: Text("Reading progress syncs with MangaBaka.")
        case .saved: Text("Local holds the series saved on this device from your installed sources.")
        }
    }
    private func ago(_ date: Date?) -> String? {
        guard let date else { return nil }
        return Date().timeIntervalSince(date) < 60 ? "Just now" : date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

// MARK: Rows

private struct PhoneOptionLabel: View {
    let title: String
    var value: String? = nil
    var body: some View {
        HStack(spacing: 10) {
            Text(title).foregroundStyle(Color.primary)
            Spacer(minLength: 8)
            if let value { Text(value).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
}

/// A row that closes the options and opens what it names.
private struct PhoneOption: View {
    let title: String
    var value: String? = nil
    let page: LibraryPageState
    let request: LibraryRequest
    var body: some View {
        Button { page.ask(request) } label: {
            HStack(spacing: 10) {
                PhoneOptionLabel(title: title, value: value)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }.contentShape(Rectangle())
        }
    }
}

// MARK: Look

private struct PhoneLookOptions: View {
    private let collection: SeriesCollection
    private let page: LibraryPageState
    private var layout: SeriesLayoutChoice
    private var density: SeriesGridDensity
    private var posters = PosterPreferences(.library)
    @AppStorage private var saved: String
    @ObservedObject private var widths = SeriesGridWidths.shared
    init(collection: SeriesCollection, page: LibraryPageState, regular: Bool) {
        self.collection = collection; self.page = page
        layout = SeriesLayoutChoice(collection); density = SeriesGridDensity(collection, regular: regular)
        _saved = AppStorage(wrappedValue: "", CoverDetails.key(collection))
    }
    private var details: CoverDetails { CoverDetails(collection, saved: saved) }
    private var summary: String {
        let on = CoverDetails.offered(collection).filter(details.shows)
        return on.isEmpty ? "Nothing" : on.prefix(2).map { CoverDetails.title($0, in: collection) }.joined(separator: ", ") + (on.count > 2 ? " +\(on.count - 2)" : "")
    }
    private var prefix: String {
        switch collection { case .libraryAll: return "combined-library"; case .libraryReading: return "reading-library"; case .saved: return "saved-series"; default: return "library" }
    }
    var body: some View {
        Section {
            Picker("Layout", selection: page.shelves) {
                Text("Shelves (iPhone)").tag(true)
                Text("Wall of covers (iPad)").tag(false)
            }.accessibilityIdentifier("library-look")
            Picker("Show as", selection: layout.binding) {
                Text("Covers").tag(SeriesLayoutMode.grid)
                Text("List").tag(SeriesLayoutMode.list)
            }.accessibilityIdentifier("library-layout-switch")
            if layout.isGrid {
                Picker("Covers per row", selection: Binding(get: { density.preferred }, set: { density.set($0) })) {
                    Text("Automatic").tag(0)
                    ForEach(Array(density.choices(width: widths.widths[collection])), id: \.self) { Text("\($0)").tag($0) }
                }.accessibilityIdentifier(prefix + "-columns")
            } else {
                LabeledContent("Cover width") {
                    Slider(value: posters.$listWidth, in: 60...240, step: 4).tint(Theme.accent).frame(maxWidth: 190).accessibilityLabel("Cover width in lists")
                }
            }
            PageLink { PhoneCoverDetails(collection: collection) } label: { PhoneOptionLabel(title: "On each cover", value: summary) }
                .accessibilityIdentifier("library-cover-details")
            PhoneOption(title: "Display options", page: page, request: .displayOptions).accessibilityIdentifier("library-display-options")
        } header: { Text("Look") } footer: { Text("Covers or a list, and how many in a row, are for the pages behind See all.") }
    }
}

/// What a cover says, on a page of its own.
private struct PhoneCoverDetails: View {
    private let collection: SeriesCollection
    @AppStorage private var saved: String
    init(collection: SeriesCollection) {
        self.collection = collection
        _saved = AppStorage(wrappedValue: "", CoverDetails.key(collection))
    }
    var body: some View {
        List {
            Section {
                ForEach(CoverDetails.offered(collection)) { detail in
                    Toggle(CoverDetails.title(detail, in: collection), isOn: Binding {
                        CoverDetails(collection, saved: saved).shows(detail)
                    } set: { on in
                        var next = CoverDetails(collection, saved: saved)
                        next.set(detail, on); saved = next.saved
                    }).accessibilityIdentifier("library-cover-" + detail.rawValue)
                }
            } footer: { Text("Shelves keep to the title, what is next and the progress. The rest shows on the pages behind See all.") }
                .listRowBackground(Theme.surface)
        }.tint(Theme.accent).scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
            .navigationTitle("On each cover").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Order

private struct PhoneOrderRows: View {
    let orders: [String]
    @Binding var chosen: String
    let direction: String
    let turn: () -> Void
    var body: some View {
        Picker("Sort by", selection: $chosen) { ForEach(orders, id: \.self) { Text($0).tag($0) } }.accessibilityIdentifier("library-order")
        Button(action: turn) {
            HStack(spacing: 8) {
                Text("Direction").foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Text(direction)
                Image(systemName: "arrow.up.arrow.down").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }.foregroundStyle(.secondary).contentShape(Rectangle())
        }.accessibilityLabel("Direction").accessibilityValue(direction).accessibilityHint("Turns the order around").accessibilityIdentifier("library-order-direction")
    }
}

private struct PhoneAnimeOrder: View {
    @AppStorage(AnimeLibrarySort.storageKey) private var saved = AnimeLibrarySort.airing.rawValue
    @AppStorage(AnimeLibrarySort.reversedKey) private var reversed = false
    private var sort: AnimeLibrarySort { AnimeLibrarySort(rawValue: saved) ?? .airing }
    var body: some View {
        PhoneOrderRows(orders: AnimeLibrarySort.allCases.map(\.rawValue), chosen: Binding(get: { sort.rawValue }, set: { saved = $0; reversed = false }),
                       direction: sort.directionLabel(reversed: reversed)) { reversed.toggle() }
    }
}
private struct PhoneReadingOrder: View {
    let scope: LibraryScope
    @AppStorage private var saved: String
    @AppStorage private var ascending: Bool
    init(scope: LibraryScope) {
        self.scope = scope
        let key = scope == .combined ? "combined.library" : "mangabaka.library"
        let usual: ReadingLibrarySort = scope == .combined ? .title : .updated
        _saved = AppStorage(wrappedValue: usual.rawValue, key + ".sort")
        _ascending = AppStorage(wrappedValue: usual.defaultAscending, key + ".ascending")
    }
    private var sort: ReadingLibrarySort { ReadingLibrarySort(rawValue: saved) ?? (scope == .combined ? .title : .updated) }
    var body: some View {
        PhoneOrderRows(orders: ReadingLibrarySort.allCases.filter { scope != .combined || $0 != .volumes }.map(\.rawValue),
                       chosen: Binding(get: { sort.rawValue }, set: { saved = $0; ascending = ReadingLibrarySort(rawValue: $0)?.defaultAscending ?? false }),
                       direction: sort.directionLabel(ascending: ascending)) { ascending.toggle() }
    }
}
private struct PhoneSavedOrder: View {
    @AppStorage(SavedSeriesOrder.storageKey) private var order = SavedSeriesOrder.recent
    @AppStorage(SavedSeriesOrder.reversedKey) private var reversed = false
    var body: some View {
        PhoneOrderRows(orders: SavedSeriesOrder.allCases.map(\.rawValue),
                       chosen: Binding(get: { order.rawValue }, set: { order = SavedSeriesOrder(rawValue: $0) ?? .recent; reversed = false }),
                       direction: order.directionLabel(reversed: reversed)) { reversed.toggle() }
    }
}

// MARK: Lists

/// The shelf at the top of this part of the library. iPad opens on the same list.
private struct PhoneFirstShelf: View {
    let scope: LibraryScope
    @AppStorage private var saved: String
    init(scope: LibraryScope) {
        self.scope = scope
        _saved = AppStorage(wrappedValue: scope.initialStatus, scope.defaultStatusKey)
    }
    var body: some View {
        Picker("First shelf", selection: Binding(get: { scope.statuses.first { $0.id == saved }?.id ?? scope.initialStatus }, set: { saved = $0 })) {
            ForEach(scope.statuses) { Text($0.id == "all" ? "Usual order" : $0.label).tag($0.id) }
        }.accessibilityIdentifier("library-default-" + scope.rawValue)
    }
}

// MARK: Local

private struct PhoneLocalOptions: View {
    let page: LibraryPageState
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var categories: SavedCategoryStore
    @AppStorage(SavedSeriesFilter.storageKey) private var filter = SavedSeriesFilter.all
    var body: some View {
        let library = SavedLibrary(reading: reading, account: account, links: links, showMature: preferences.mangaBakaContent.allowsMatureSources)
        let missing = library.count(.notInList)
        Section("Local series") {
            Picker("Show", selection: $filter) {
                ForEach(SavedSeriesFilter.allCases) { value in
                    Text("\(value.rawValue) (\(value == .duplicates ? catalog.pairs(in: library.entries).count : library.count(value)))").tag(value)
                }
            }.accessibilityIdentifier("saved-filter")
            PhoneOption(title: "Select series", page: page, request: .select).disabled(library.entries.isEmpty)
            PhoneOption(title: "Edit categories", value: categories.categories.isEmpty ? nil : "\(categories.categories.count)", page: page, request: .categories)
                .accessibilityIdentifier("saved-series-edit-categories")
            PhoneOption(title: "Move to another source", page: page, request: .migrate).accessibilityIdentifier("saved-series-migrate")
            PhoneOption(title: "Import from Tachimanga", page: page, request: .importLibrary).accessibilityIdentifier("saved-series-import-tool")
            PhoneOption(title: "Check MangaBaka list", value: missing > 0 ? "\(missing) missing" : nil, page: page, request: .checkList).accessibilityIdentifier("saved-series-check-list")
        }
    }
}
