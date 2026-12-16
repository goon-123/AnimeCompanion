import SwiftUI
import AnimeCore

struct CombinedLibraryView: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var reading: MangaBakaStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var mangaReading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @State private var dubProgress: [Int: LibraryDubProgress] = [:]
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("mangabaka.library.layout") private var layout = "grid"
    @AppStorage("library.combined.defaultStatus") private var defaultStatus = LibraryScope.combined.initialStatus
    @State private var status = CombinedLibraryStatus(rawValue: LibraryScope.combined.openingStatus()) ?? .active
    @AppStorage("combined.library.sort") private var sortValue = ReadingLibrarySort.title.rawValue
    @AppStorage("combined.library.ascending") private var ascending = true
    @State private var search = ""
    @State private var settings = false
    @State private var availableWidth: CGFloat = 390
    @State private var display = false
    @State private var contentRatings = false
    private var posters = PosterPreferences(.library)
    private var items: [CombinedLibraryItem] {
        let values = CombinedLibraryItem.merge(anime: anime.isSignedIn ? anime.entries : [], reading: reading.connected ? reading.library : [],
            includeAdult: anime.includeAdult, query: search, status: status, contentFilter: anime.mangaBakaContent)
        return (ReadingLibrarySort(rawValue: sortValue) ?? .title).sorted(values, ascending: ascending)
    }
    var body: some View {
        let values = items
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack {
                    CompanionSectionHeading(title: "All your stories", subtitle: "\(values.count) titles loaded")
                    LibrarySavedViewsMenu(query: $search, status: $status, sort: $sortValue, ascending: $ascending, layout: $layout)
                }
                filters
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search your library", text: $search).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("combined-library-search")
                    if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear library search") }
                }.padding(13).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                LibraryGridControls(.all, identifier: "combined-library-columns", showsMenu: layout == "grid") {
                    ReadingLibrarySortControls(scope: .combined, sortValue: $sortValue, ascending: $ascending)
                } trailing: {
                    Picker("Library layout", selection: $layout) {
                        Image(systemName: "square.grid.2x2").accessibilityLabel("Poster grid").tag("grid")
                        Image(systemName: "list.bullet").accessibilityLabel("Detailed list").tag("list")
                    }.pickerStyle(.segmented).frame(width: 108).accessibilityIdentifier("reading-library-layout")
                }
                if !anime.isSignedIn || !reading.connected {
                    Button { settings = true } label: {
                        Label(!anime.isSignedIn && !reading.connected ? "Connect your libraries" : !anime.isSignedIn ? "Add your AniList library" : "Add your MangaBaka library",
                            systemImage: "person.crop.circle.badge.plus")
                    }.buttonStyle(.bordered)
                }
                if let error = anime.libraryError, anime.isSignedIn { NoticeView(message: error) { Task { await anime.reloadLibrary() } } }
                if let error = reading.libraryError, reading.connected { NoticeView(message: error) { Task { await loadReading(refresh: true) } } }
                results(values).environment(\.keepsArtwork, true)
                    .environment(\.showsListStatus, status == .all)
                if anime.loadingLibrary || reading.loadingLibrary { ProgressView("Loading your stories…").frame(maxWidth: .infinity).padding() }
                if values.isEmpty && !anime.loadingLibrary && !reading.loadingLibrary {
                    ContentUnavailableView("No matching titles", systemImage: "books.vertical",
                        description: Text("Choose another status, change your search, or add a title from Explore."))
                }
                AutomaticPageFooter(cursor: reading.library.count,
                    ready: reading.connected && reading.hasMoreLibrary && !reading.loadingLibrary && reading.libraryError == nil) {
                    await loadReading()
                }.id(reading.connectionID)
                Text("Anime progress syncs with AniList. Reading progress syncs with MangaBaka.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(20).frame(maxWidth: layout == "grid" ? 1180 : 1000).frame(maxWidth: .infinity)
        }.scrollDismissesKeyboard(.interactively).background(Theme.background).navigationTitle("My Library").navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar)
            .animeNavigation().accessibilityIdentifier("combined-library")
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Display options", systemImage: "rectangle.grid.2x2") { display = true }
                    Button("Content ratings", systemImage: "eye") { contentRatings = true }
                    Button("Account & settings", systemImage: "gearshape") { settings = true }
                } label: { Image(systemName: "ellipsis") }.accessibilityLabel("Library options")
            } }
            .appSettingsSheet(isPresented: $settings)
            .sheet(isPresented: $display) { DisplayOptionsView(scope: .library) }
            .sheet(isPresented: $contentRatings) {
                AppNavigationStack { MangaBakaContentSettingsView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { contentRatings = false } } } }
            }
            .onChange(of: defaultStatus) { _, _ in status = CombinedLibraryStatus(rawValue: LibraryScope.combined.openingStatus()) ?? .active }
            .task(id: "\(reading.connected)-\(reading.connectionID)-\(reading.revision)") { await loadReading() }
            .task(id: "\(anime.isSignedIn)-\(anime.entries.count)") { await loadDubs() }
            .task(id: dubs.revision) { applyDubs() }
            .task(id: "\(anime.isSignedIn)-\(scene)") {
                guard scene == .active else { return }
                while !Task.isCancelled {
                    await anime.refreshLibraryIfNeeded()
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
            .refreshable { await refreshLibrary() }
            .libraryRefreshStatus()
    }
    /// Pull to refresh: both lists update in place, then the shown titles'
    /// covers and the reading titles' linked sources are checked.
    private func refreshLibrary() async {
        let before = anime.entries
        async let watched: Void = anime.reloadLibrary(silent: true)
        async let books: Void = loadReading(refresh: true)
        _ = await (watched, books)
        guard !Task.isCancelled else { return }
        let shown = items
        var covers: [URL] = [], series: [MangaBakaSeries] = []
        for item in shown {
            switch item {
            case .anime(let entry): if let url = entry.media?.coverURL { covers.append(url) }
            case .reading(let entry):
                if let value = entry.series { series.append(value); if let url = value.coverURL { covers.append(url) } }
            }
        }
        LibraryRefreshCenter.shared.check(
            sources: LibraryRefreshCenter.sources(for: series, account: reading, links: links, reading: mangaReading),
            covers: covers, listSummary: LibraryRefreshCenter.newEpisodes(before: before, after: anime.entries),
            listFailed: (anime.isSignedIn && anime.libraryError != nil) || (reading.connected && reading.libraryError != nil),
            extensions: extensions, reading: mangaReading)
    }
    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CombinedLibraryStatus.allCases) { value in
                    CompanionFilterChip(title: value.label, selected: status == value, tone: TrackingStatusTone(value)) { status = value }
                        .accessibilityIdentifier("combined-library-status-" + value.rawValue)
                }
            }
        }
    }
    /// Each entry looks the way it does in its own tab: anime as in Anime,
    /// manga and novels as in Manga & Novels.
    @ViewBuilder private func results(_ values: [CombinedLibraryItem]) -> some View {
        if layout == "grid" {
            LibraryPosterGrid(values, scope: .all, identifier: "combined-library-grid") { item in
                switch item {
                case .anime(let entry):
                    if let media = entry.media {
                        LibraryAnimeTile(entry: entry, anime: media, dub: dubProgress[media.id], posterWidth: .infinity)
                    }
                case .reading(let entry):
                    if let series = entry.series {
                        readingLink(item, series: series) { MangaBakaLibraryTile(entry: entry, series: series, identifier: "combined-title-" + item.id) }
                    }
                }
            }
        } else {
            LazyVStack(spacing: 12) {
                ForEach(values) { item in
                    switch item {
                    case .anime(let entry):
                        if let media = entry.media {
                            LibraryAnimeRow(entry: entry, anime: media, dub: dubProgress[media.id], posterWidth: listPosterWidth)
                        }
                    case .reading(let entry):
                        if let series = entry.series {
                            readingLink(item, series: series) {
                                MangaBakaLibraryRow(entry: entry, series: series, posterWidth: listPosterWidth)
                                    .accessibilityIdentifier("combined-title-" + item.id)
                            }
                        }
                    }
                }
            }.accessibilityIdentifier("combined-library-list")
        }
    }
    private func readingLink<Content: View>(_ item: CombinedLibraryItem, series: MangaBakaSeries, @ViewBuilder content: () -> Content) -> some View {
        NavigationLink(value: MangaBakaSeriesRoute(series: series), label: content).buttonStyle(.plain)
            .accessibilityIdentifier("combined-entry-" + item.id)
            .contextMenu { MangaLibrarySourceMenu(series: series) }
    }
    /// Dub badges and counts, the same as the Anime tab.
    private func loadDubs(refresh: Bool = false) async {
        guard anime.isSignedIn, !anime.entries.isEmpty else { applyDubs(); return }
        await dubs.load(using: anime.dubs, refresh: refresh)
        guard !Task.isCancelled else { return }
        applyDubs()
    }
    private func applyDubs() {
        let known = Dictionary(anime.entries.compactMap { $0.media.map { ($0.id, $0) } }, uniquingKeysWith: { first, _ in first })
        dubProgress = dubs.loaded ? known.mapValues { LibraryDubProgress(anime: $0, snapshot: dubs.snapshot, index: dubs.index) } : [:]
    }
    private var listPosterWidth: CGFloat {
        CGFloat(LibraryArtworkSizing.listWidth(preferred: posters.listWidth, availableWidth: Double(max(0, min(availableWidth, 1000) - 40)), accessible: textSize.isAccessibilitySize))
    }
    private func loadReading(refresh: Bool = false) async {
        guard reading.connected else { return }
        let connection = reading.connectionID
        // Home may already own the first page. Finish that request before
        // asking the shared store to complete pagination, without duplicating it.
        if reading.loadingLibrary {
            for await loading in reading.$loadingLibrary.values {
                guard !Task.isCancelled, connection == reading.connectionID else { return }
                if !loading { break }
            }
        }
        guard !Task.isCancelled, reading.connected, connection == reading.connectionID else { return }
        await reading.loadCompleteLibrary(state: nil, refresh: refresh)
    }
}

