import SwiftUI
import AnimeCore

@MainActor
final class UnifiedReadingCatalog: ObservableObject {
    enum Shelf: String, CaseIterable {
        case trending, novels, gems
        var query: MangaBakaQuery {
            switch self {
            case .trending: return .init(shelf: .trending)
            case .novels: return .init(shelf: .trending, format: .novel)
            case .gems: return .init(shelf: .hiddenGems)
            }
        }
    }
    @Published var items: [Shelf: [MangaBakaSeries]] = [:]
    @Published var errors: [Shelf: String] = [:]
    @Published var loading = Set<Shelf>()
    private var contentFilter: MangaBakaContentFilter?
    private var generation = UUID()
    func load(api: MangaBakaClient, contentFilter: MangaBakaContentFilter, refresh: Bool = false) async {
        guard !Task.isCancelled else { return }
        if self.contentFilter != contentFilter { items = [:]; errors = [:] }
        self.contentFilter = contentFilter
        let attempt = UUID(); generation = attempt; loading = Set(Shelf.allCases)
        defer { if generation == attempt { loading = [] } }
        await withTaskGroup(of: (Shelf, [MangaBakaSeries]?, String?).self) { group in
            for shelf in Shelf.allCases {
                group.addTask {
                    do {
                        let page = try await api.browse(shelf.query, limit: 16, contentFilter: contentFilter, refresh: refresh)
                        return (shelf, page.items.filter { $0.isVisible(contentFilter: contentFilter) }, nil)
                    } catch { return (shelf, nil, error is CancellationError ? nil : error.localizedDescription) }
                }
            }
            for await (shelf, values, error) in group {
                guard generation == attempt, !Task.isCancelled else { continue }
                if let values { items[shelf] = values }
                errors[shelf] = error; loading.remove(shelf)
            }
        }
    }
}

struct UnifiedExploreView: View {
    let design: ExploreDesign
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var reading: MangaBakaStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var filters: DiscoveryFilterStore
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var textSize
    @StateObject private var catalog = ExploreCatalogModel()
    @StateObject private var books = UnifiedReadingCatalog()
    @State private var selection = SeasonSelection.current()
    @Binding var designs: Bool
    @State private var customizing = false
    @State private var accounts = false
    @State private var settings = false
    @State private var widgetRefreshID = 0
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    private var surface: ExploreSurface { design == .posterGrid ? .grid : .discovery }
    /// Feeds pinned to this layout, for pull to refresh.
    private var pinnedFeeds: [DiscoveryFeed] {
        let feeds = DiscoveryFeeds(saved: savedFeeds)
        return ExplorePreferences(surface: surface, saved: UserDefaults.standard.string(forKey: surface.storageKey) ?? "").feeds.compactMap { feeds[$0] }
    }
    @State private var seasons = false
    @State private var dubFilters = false
    private var response: ExploreResponse? {
        catalog.state.response ?? anime.exploreCache.remembered(selection, includeAdult: anime.includeAdult)?.response
    }
    private func visible(_ values: [Anime]) -> [Anime] {
        values.filter { anime.isVisible($0) && filters.includes($0, dubs: dubs, library: anime) }
    }
    private var trending: [ExploreStory] {
        ExploreStory.mix(anime: visible(response?.trending.media ?? []), reading: books.items[.trending] ?? [],
                         novels: books.items[.novels] ?? [], includeAdult: anime.includeAdult, contentFilter: anime.mangaBakaContent)
    }
    private var wall: [ExploreStory] {
        let categories: [DiscoveryCategory] = [.trending, .seasonal, .upcoming, .previousSeason, .topRated]
        let shows: [Anime] = categories.flatMap { response?.media(for: $0) ?? [] }
        let manga: [MangaBakaSeries] = books.items[.trending] ?? []
        let gems: [MangaBakaSeries] = books.items[.gems] ?? []
        let novels: [MangaBakaSeries] = books.items[.novels] ?? []
        return ExploreStory.mix(anime: visible(shows), reading: manga + gems, novels: novels,
            includeAdult: anime.includeAdult, contentFilter: anime.mangaBakaContent)
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                header
                notices
                ExploreRows(surface: surface, refreshID: widgetRefreshID, unavailable: reading.connected ? [] : [.personal], controls: { EmptyView() }) { rows in ForEach(rows, id: \.self) { catalogRow($0) } }
                if wall.isEmpty && !isLoading {
                    ContentUnavailableView("No discoveries to show", systemImage: "sparkles",
                        description: Text("Adjust your content or dub filters, or retry a catalog above."))
                }
                if let saved = catalog.state.savedAt {
                    Text("Anime catalog updated \(saved.formatted(.relative(presentation: .named)))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                DisclosureGroup("About these catalogs") {
                    DiscoveryDataNote()
                    MangaBakaAttribution()
                }.font(.caption).foregroundStyle(.secondary)
            }.environment(\.homeShelfInset, Spotlight.margin).padding(Spotlight.margin).padding(.bottom, 20).frame(maxWidth: 1180).frame(maxWidth: .infinity)
        }.background(Theme.background).navigationTitle("Explore").navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .accessibilityIdentifier("unified-explore-" + design.rawValue)
            .modifier(ExploreWidgetSupport(surface: surface, refreshID: widgetRefreshID))
            .appAccountSwitcherSheet(isPresented: $accounts)
            .appSettingsSheet(isPresented: $settings)
            .sheet(isPresented: $customizing) {
                AppNavigationStack {
                    ExploreCustomizationView(surface: surface).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customizing = false } } }
                }
            }
            .sheet(isPresented: $seasons) { seasonPicker }
            .sheet(isPresented: $dubFilters) { DubFiltersView() }
            .task(id: "\(selection.label)-\(anime.includeAdult)") { await loadAnime() }
            .task(id: anime.mangaBakaContent) { await books.load(api: reading.api, contentFilter: anime.mangaBakaContent) }
            .task { await dubs.load(using: anime.dubs) }
            .task(id: "\(reading.connected)-\(reading.connectionID)-\(anime.mangaBakaContent)-\(scene)") {
                if scene == .active { await reading.loadRecommendations(contentFilter: anime.mangaBakaContent) }
            }
            .refreshable {
                widgetRefreshID += 1
                async let shows: Void = loadAnime(refresh: true)
                async let written: Void = books.load(api: reading.api, contentFilter: anime.mangaBakaContent, refresh: true)
                async let personal: Void = reading.loadRecommendations(contentFilter: anime.mangaBakaContent, refresh: true)
                async let dub: Void = dubs.load(using: anime.dubs, refresh: true)
                async let feeds: Void = DiscoveryFeedLoader.shared.refresh(pinnedFeeds, api: reading.api, contentFilter: anime.mangaBakaContent)
                _ = await (shows, written, personal, dub, feeds)
            }
    }
    @ViewBuilder private func catalogRow(_ row: ExploreCatalogRow) -> some View {
        switch row {
        case .yourReading: MangaReadingTiles()
        case .directory: catalogDirectory
        case .spotlight:
            if !trending.isEmpty { spotlight } else if isLoading { loadingPosters }
        case .trending:
            animeShelf(.trending, title: "Trending anime", subtitle: "Popular right now", values: response?.trending.media ?? [])
        case .topTen:
            TopTrendingAnimeWidget(anime: visible(response?.trending.media ?? []), selection: selection)
        case .studios: AnimeStudioCollectionsWidget(refreshID: widgetRefreshID)
        case .animeGenres:
            AnimeGenreWords()
        case .seasonal:
            animeShelf(.seasonal, title: selection == .current() ? "This season" : "Season picks", subtitle: selection.label, values: response?.seasonal.media ?? [])
        case .previousSeason:
            animeShelf(.previousSeason, title: "Previous season", subtitle: selection.advanced(by: -1).label, values: response?.previousSeason?.media ?? [])
        case .topAnime:
            animeShelf(.topRated, title: "Top anime of all time", subtitle: "Highest rated on AniList", values: response?.topRated?.media ?? [])
        case .upcoming:
            animeShelf(.upcoming, title: "Coming soon", subtitle: selection.advanced(by: 1).label, values: response?.upcoming.media ?? [])
        case .novels: readingShelf(.novels, title: "Novels", subtitle: "Light novels & web novels")
        case .manga: readingShelf(.trending, title: "Manga & manhwa", subtitle: "Trending manga, manhwa & more")
        case .personal: MangaBakaPersonalShelf()
        case .gems: readingShelf(.gems, title: "Hidden gems", subtitle: "MangaBaka's hidden gems")
        case .posterWall:
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("A world of stories").font(.title2.bold())
                    Spacer()
                    Text("\(wall.count) discoveries").font(.caption).foregroundStyle(.secondary)
                }
                if wall.isEmpty && isLoading { loadingPosters }
                ExploreStoryGrid(items: wall, allowsList: false)
                Text("A discovery selection from both catalogs. Browse a format above for its full catalog and filters.").font(.caption).foregroundStyle(.secondary)
            }
        default: EmptyView()
        }
    }
    private var isLoading: Bool { catalog.state.loading || !books.loading.isEmpty }
    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Explore").font(.largeTitle.weight(.bold)).tracking(-0.7)
                    Text("Find your next favorite.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                DubFilterHeaderButton(glass: false) { dubFilters = true }
                Menu {
                    NavigationLink(value: MangaReadingDestination.sources) { Label("Installed sources", systemImage: "square.stack.3d.up") }
                    NavigationLink(value: MangaSearchRoute(titles: [])) { Label("Search all sources", systemImage: "sparkle.magnifyingglass") }
                    NavigationLink(value: DiscoveryFeedManagerRoute()) { Label("Discovery feeds", systemImage: "rectangle.stack") }
                    NavigationLink(value: MangaBakaStacksRoute()) { Label("MangaBaka Stacks", systemImage: "square.stack.3d.up") }
                    Button("Customize Explore", systemImage: "slider.horizontal.3") { customizing = true }
                    Button("Explore design", systemImage: "rectangle.3.group") { designs = true }.accessibilityIdentifier("explore-designs")
                    Button("Settings", systemImage: "gearshape") { settings = true }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                    .accessibilityLabel("Explore options").accessibilityIdentifier("explore-customize")
            }.buttonStyle(.plain)
        }
    }
    private var notices: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = catalog.state.error { NoticeView(message: "Anime: " + error) { Task { await loadAnime(refresh: true) } } }
            ForEach(UnifiedReadingCatalog.Shelf.allCases, id: \.self) { shelf in
                if let error = books.errors[shelf] {
                    NoticeView(message: (shelf == .novels ? "Novels: " : "Manga: ") + error) {
                        Task { await books.load(api: reading.api, contentFilter: anime.mangaBakaContent, refresh: true) }
                    }
                }
            }
            if filters.selection.isActive {
                ActiveDubFiltersBar { dubFilters = true }
                if dubs.loading { ProgressView("Checking English dubs…") }
                if dubs.unavailable { Text("Dub information is incomplete. Manga and novels remain available.").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
    private var spotlight: some View {
        TabView {
            ForEach(Array(trending.prefix(4))) { item in
                ExploreStoryLink(item: item) {
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("SPOTLIGHT").font(.caption2.bold()).tracking(1.5).foregroundStyle(Theme.accent)
                            Text(item.title).font(.title2.bold()).lineLimit(3)
                            Text(item.format).font(.subheadline).foregroundStyle(.secondary)
                            Label("Explore story", systemImage: "arrow.up.right").font(.subheadline.bold())
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if !textSize.isAccessibilitySize {
                            ExploreStoryCover(item: item, width: 92)
                        }
                    }.padding(18).padding(.bottom, 20).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(LinearGradient(colors: [.teal.opacity(0.2), Theme.surface, .indigo.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius: 26)).contentShape(RoundedRectangle(cornerRadius: 26))
                }
            }
        }.tabViewStyle(.page(indexDisplayMode: .automatic)).frame(height: textSize.isAccessibilitySize ? 370 : 225).accessibilityIdentifier("unified-spotlight")
    }
    private var catalogDirectory: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Browse by format").font(.headline)
                Spacer()
                Menu {
                    Button("Home", systemImage: "house") { navigation.open(.home) }
                    Button("Release calendar", systemImage: "calendar") { navigation.open(.schedule) }
                    NavigationLink(value: MangaReadingDestination.sources) { Label("Reading sources", systemImage: "book") }
                    Button("News", systemImage: "newspaper") { navigation.open(.news) }
                    Divider()
                    PageLink("Content preferences") { MangaBakaContentSettingsView().toolbar(.visible, for: .navigationBar) }
                    Button("Browse anime seasons", systemImage: "calendar") { seasons = true }
                    Button("Anime dub filters", systemImage: "waveform") { dubFilters = true }
                    PageLink("Manga genres & tags") { MangaBakaTaxonomyView().toolbar(.visible, for: .navigationBar) }
                    PageLink("All manga discovery shelves") { MangaBakaExplorePage().navigationTitle("Manga & novels").navigationBarTitleDisplayMode(.inline) }
                } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }
                    .accessibilityLabel("Discovery tools").accessibilityIdentifier("unified-discovery-tools")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    NavigationLink(value: DiscoveryRoute(category: .trending, selection: selection)) { directoryTile("Anime", detail: "Find something to watch", symbol: "play.rectangle.fill", color: .indigo) }
                        .accessibilityIdentifier("unified-browse-anime")
                    ForEach(MangaBakaFormat.allCases, id: \.self) { format in
                        NavigationLink(value: MangaBakaBrowseRoute(query: .init(shelf: .trending, format: format))) {
                            directoryTile(format.label, detail: format.detail, symbol: format == .novel ? "text.book.closed.fill" : "book.closed.fill", color: format == .novel ? .purple : .teal)
                        }.accessibilityIdentifier("unified-browse-" + format.rawValue)
                    }
                }.padding(.vertical, 2)
            }.buttonStyle(.plain)
        }
    }
    private func directoryTile(_ title: String, detail: String, symbol: String, color: Color) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.accent).padding(.horizontal, 16).frame(minHeight: 48)
            .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(Theme.accent.opacity(0.14)) }
            .contentShape(Rectangle()).accessibilityHint(detail)
    }
    private func shelfHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.bold())
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }.foregroundStyle(.primary)
    }
    private func storyShelf(_ title: String, subtitle: String, items: [ExploreStory], showHeading: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if showHeading { shelfHeading(title, subtitle: subtitle) }
            if !items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(items) { item in ExploreStoryLink(item: item) { ExploreStoryCard(item: item, badgeStyle: .compact).frame(width: 150) } }
                            .environment(\.libraryCardWidth, 150)
                    }
                }
            } else if !isLoading { Text("No titles match your current settings.").font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func animeShelf(_ category: DiscoveryCategory, title: String, subtitle: String, values: [Anime]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: DiscoveryRoute(category: category, selection: selection)) {
                HStack {
                    shelfHeading(title, subtitle: subtitle)
                    Spacer()
                    Label("See all", systemImage: "chevron.right").font(.caption).foregroundStyle(Theme.accent)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
            storyShelf(title, subtitle: subtitle, items: visible(values).map(ExploreStory.anime), showHeading: false)
        }
    }
    private func readingShelf(_ shelf: UnifiedReadingCatalog.Shelf, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: MangaBakaBrowseRoute(query: shelf.query)) {
                HStack {
                    shelfHeading(title, subtitle: subtitle)
                    Spacer()
                    Label("See all", systemImage: "chevron.right").font(.caption).foregroundStyle(Theme.accent)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
            storyShelf(title, subtitle: subtitle, items: (books.items[shelf] ?? []).filter { $0.isVisible(contentFilter: anime.mangaBakaContent) }.map(ExploreStory.reading), showHeading: false)
        }
    }
    private var loadingPosters: some View {
        HStack(spacing: 14) {
            ForEach(0..<2) { _ in RoundedRectangle(cornerRadius: 16).fill(Theme.surface).frame(maxWidth: .infinity).frame(height: 210) }
        }.overlay { ProgressView("Loading discoveries…") }.accessibilityIdentifier("unified-explore-loading")
    }
    private var seasonPicker: some View {
        AppNavigationStack {
            Form {
                Picker("Season", selection: $selection.season) { ForEach(AnimeSeason.allCases, id: \.self) { Text($0.label).tag($0) } }
                Picker("Year", selection: $selection.year) { ForEach(Array((1970...SeasonSelection.current().year + 2).reversed()), id: \.self) { Text(String($0)).tag($0) } }
                Button("Current season") { selection = .current(); seasons = false }
            }.navigationTitle("Browse seasons").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { seasons = false } } }
        }.presentationDetents([.medium])
    }
    private func loadAnime(refresh: Bool = false) async {
        await catalog.load(selection: selection, includeAdult: anime.includeAdult, api: anime.aniList, cache: anime.exploreCache, refresh: refresh)
    }
}

struct ExploreStoryLink<Content: View>: View {
    let item: ExploreStory
    @ViewBuilder let content: () -> Content
    var body: some View {
        Group {
            switch item {
            case .anime(let value): AnimeLink(id: value.id, preview: value, label: content)
            case .reading(let value): NavigationLink(value: MangaBakaSeriesRoute(series: value), label: content)
            }
        }.buttonStyle(.plain).accessibilityIdentifier("explore-story-" + item.id)
    }
}

struct ExploreStoryCover: View {
    let item: ExploreStory
    let width: CGFloat
    var badgeStyle: AnimePosterBadgeStyle = .compact
    var body: some View {
        Group {
            switch item {
            case .anime(let value): AnimeCover(anime: value, width: width, badgeStyle: badgeStyle)
            case .reading(let value): MangaBakaCover(series: value, width: width)
            }
        }.frame(width: width, height: width * 1.45).clipped().contentShape(Rectangle())
    }
}

/// A story in Explore or search, anime or reading: the shared card. It sits
/// inside a link, so its tags are labels rather than buttons.
struct ExploreStoryCard: View {
    let item: ExploreStory
    /// Grids size badges like My Library's grid; shelves pass .compact.
    var badgeStyle: AnimePosterBadgeStyle = .tile
    var body: some View {
        switch item {
        case .anime(let value): AnimeGridCard(anime: value, badgeStyle: badgeStyle)
        case .reading(let value): MangaBakaGridCard(series: value)
        }
    }
}

/// A story in a search or Explore list.
struct ExploreStoryRow: View {
    let item: ExploreStory
    let posterWidth: CGFloat
    var body: some View {
        switch item {
        case .anime(let value): AnimeListRowContent(anime: value, posterWidth: posterWidth)
        case .reading(let value): MangaBakaListRow(series: value, posterWidth: posterWidth)
        }
    }
}

/// Mixed anime and reading results: the collection's grid or list.
struct ExploreStoryGrid: View {
    let items: [ExploreStory]
    var collection: SeriesCollection = .search
    /// Explore's poster wall is always a grid.
    var allowsList = true
    private var posters = PosterPreferences(.library)
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var width: CGFloat = 390
    private var layout: SeriesLayoutChoice
    init(items: [ExploreStory], collection: SeriesCollection = .search, allowsList: Bool = true) {
        self.items = items
        self.collection = collection
        self.allowsList = allowsList
        layout = SeriesLayoutChoice(collection)
    }
    var body: some View {
        Group {
            if layout.isGrid || !allowsList {
                SeriesGrid(items, collection: collection, identifier: "explore-story-grid") { item in
                    ExploreStoryLink(item: item) { ExploreStoryCard(item: item) }
                }
            } else {
                SeriesList(items: items, identifier: "explore-story-list") { item in
                    ExploreStoryLink(item: item) {
                        ExploreStoryRow(item: item, posterWidth: posters.seriesRowWidth(in: width, accessible: textSize.isAccessibilitySize))
                    }
                }
            }
        }.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
