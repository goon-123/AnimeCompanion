import SwiftUI
import AnimeCore

/// Explore's anime page: the most talked about show fills the top, then the
/// season, what is coming, and every way into the catalog.
struct ExploreView: View {
    let viewport: SpotlightViewport
    @Binding var page: ExplorePageState
    @Binding var showSeasons: Bool
    @Binding var showDisplay: Bool
    @Binding var showDubFilters: Bool
    let customize: () -> Void
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @EnvironmentObject private var dubFilters: DiscoveryFilterStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stackNavigator) private var navigator
    @AppStorage private var savedLayout: String
    @AppStorage(ExplorePageColor.anime) private var remembered = ""
    @AppStorage(HomePageColor.storageKey) private var takesColor = true
    @StateObject private var catalog = ExploreCatalogModel()
    @State private var season = SeasonSelection.current()
    @State private var selection: String?
    @State private var widgetRefreshID = 0
    @StateObject private var covers = PhoneKindCovers()
    @StateObject private var seasonCovers = PhoneKindCovers()
    @AppStorage(SeasonTilesLook.storageKey) private var savedSeasonLook = ""
    @AppStorage(SeasonTilesLook.shownKey) private var showsSeasonTiles = false
    private var posters = PosterPreferences(.explore)
    /// The iPhone's page has the kinds of shows under its picture, instead of chips.
    private var phone: Bool { PhoneDesign.isOn }

    init(viewport: SpotlightViewport, page: Binding<ExplorePageState>, showSeasons: Binding<Bool>, showDisplay: Binding<Bool>,
         showDubFilters: Binding<Bool>, customize: @escaping () -> Void) {
        self.viewport = viewport; self.customize = customize
        _page = page; _showSeasons = showSeasons; _showDisplay = showDisplay; _showDubFilters = showDubFilters
        _savedLayout = AppStorage(wrappedValue: "", ExploreSurface.animePage.storageKey)
    }

    /// The catalog to draw: the loaded one, else the one this session already
    /// read from disk (the launch screen reads it), so the first frame has covers.
    private var shown: ExploreResponse? {
        catalog.state.response ?? store.exploreCache.remembered(season, includeAdult: store.includeAdult)?.response
    }
    private var loading: Bool { catalog.state.loading }
    private var error: String? { catalog.state.error }
    private var waitsForDubs: Bool { dubFilters.selection.dub != .all && !dubs.loaded }
    private func visible(_ values: [Anime]) -> [Anime] {
        values.filter { store.isVisible($0) && dubFilters.includes($0, dubs: dubs, library: store) }
    }
    private func values(_ category: DiscoveryCategory) -> [Anime] { visible(shown?.media(for: category) ?? []) }
    private var featured: [Anime] {
        var seen = Set<Int>()
        return Array((values(.trending) + values(.seasonal) + values(.upcoming)).filter { seen.insert($0.id).inserted }.prefix(5))
    }

    var body: some View {
        let layout = ExplorePreferences(surface: .animePage, saved: savedLayout)
        let featured = layout.showsPicture ? self.featured : []
        let waits = layout.showsPicture && loading && shown == nil
        // Without a picture the iPhone's page has no color to take.
        let fill = phone && featured.isEmpty && !waits ? Theme.background
            : ExplorePageColor.fill(page.accent, remembered: remembered, takesColor: takesColor, dark: scheme == .dark)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if phone {
                    PhoneAnimePicture(shows: featured, waits: waits, viewport: viewport, fill: fill, page: $page, remembered: $remembered)
                    phoneTop
                } else { top(featured, waits: waits, fill: fill) }
                ExploreRows(surface: .animePage, refreshID: widgetRefreshID, widgetInset: Spotlight.margin, controls: { controls }) { rows in
                    ForEach(rows, id: \.self) { row($0) }
                }.padding(.top, phone ? 22 : 26).frame(maxWidth: HomeView.maximumWidth).frame(maxWidth: .infinity)
                foot.padding(.horizontal, Spotlight.margin).padding(.top, Spotlight.gap).padding(.bottom, 32)
                    .frame(maxWidth: HomeView.maximumWidth).frame(maxWidth: .infinity)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { fill.ignoresSafeArea() }
        .accessibilityIdentifier("explore-scroll")
        .environment(\.panelFill, Spotlight.panel).environment(\.homeShelfInset, Spotlight.margin)
        .showActionSheets()
        .modifier(ExploreWidgetSupport(surface: .animePage, refreshID: widgetRefreshID))
        .navigationTitle("Explore").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showDisplay) { DisplayOptionsView(scope: .explore) }
        .sheet(isPresented: $showDubFilters) { DubFiltersView() }
        .sheet(isPresented: $showSeasons) { seasonPicker }
        .task(id: "\(season.label)-\(store.includeAdult)") { await load() }
        .task { await dubs.load(using: store.dubs) }
        .task(id: "\(shown == nil && error == nil)-\(store.includeAdult)") { if phone { await fillCovers() } }
        .task(id: "\(shown == nil && error == nil)-\(store.includeAdult)-\(showsSeasonTiles)-\(savedSeasonLook)") { await fillSeasonCovers() }
        .refreshable {
            widgetRefreshID += 1
            async let metadata: Void = load(refresh: true)
            async let dubInfo: Void = dubs.load(using: store.dubs, refresh: true)
            _ = await (metadata, dubInfo)
        }
    }

    // MARK: The picture

    @ViewBuilder private func top(_ featured: [Anime], waits: Bool, fill: Color) -> some View {
        let height = PosterLayout.spotlightHeight(viewport, posters), known = Dictionary(featured.map { ("\($0.id)", $0) }, uniquingKeysWith: { first, _ in first })
        let current = selection.flatMap { known[$0] } ?? featured.first
        Group {
            if !featured.isEmpty {
                SpotlightHero(titles: featured.map { SpotlightTitle(id: "\($0.id)", artwork: .anime($0), title: $0.displayTitle) }, viewport: viewport, height: height,
                              fill: fill, identifier: "explore-picture", selection: $selection, passed: $page.passed) { title in
                    if let show = known[title.id] {
                        AnimeLink(id: show.id, preview: show) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
                    }
                } info: { title in
                    if let show = known[title.id] { info(show, near: isNear(show.id, in: featured)) }
                }
            } else {
                if waits { SpotlightPlaceholder(viewport: viewport, height: height) } else { Color.clear.frame(height: Spotlight.header) }
                SpotlightTopMarker(top: viewport.top, passed: $page.passed)
            }
        }
        .animation(AppMotion.content(reduceMotion), value: featured.isEmpty)
        .onChange(of: !featured.isEmpty || waits, initial: true) { _, value in page.hasPicture = value }
        .task(id: current?.id) {
            guard let current, let found = await SpotlightColor.find(.anime(current), extensions: extensions), !Task.isCancelled else { return }
            if page.accent != found { withAnimation(Spotlight.change(reduceMotion)) { page.accent = found } }
            if current.id == featured.first?.id, remembered != found.hex { remembered = found.hex }
        }
    }
    private func kicker(_ show: Anime) -> String {
        if let rank = (shown?.trending.media ?? []).firstIndex(where: { $0.id == show.id }) { return "Number \(rank + 1) in Trending" }
        return (shown?.seasonal.media ?? []).contains { $0.id == show.id } ? "Popular in \(season.label)" : "Coming in \(season.advanced(by: 1).label)"
    }
    private func facts(_ show: Anime) -> Text {
        var parts = [show.genres?.prefix(2).joined(separator: ", ")].compactMap { $0 }.filter { !$0.isEmpty }
        if show.format == "MOVIE" { parts.append("Film") } else if let count = show.episodes { parts.append(count == 1 ? "1 episode" : "\(count) episodes") }
        if dubs.progress(for: show)?.hasAvailableDub == true { parts.append("Dub") }
        let rest = Text(parts.joined(separator: " · "))
        guard let score = show.averageScore else { return rest }
        return Text(Image(systemName: "star.fill")).font(.footnote).foregroundStyle(Spotlight.star)
            + Text(" \((Double(score) / 10).formatted(.number.precision(.fractionLength(1))))" + (parts.isEmpty ? "" : " · ")) + rest
    }
    /// The show on the picture and the ones a swipe away, whose logos are read first.
    private func isNear(_ id: Int, in featured: [Anime]) -> Bool {
        guard let index = featured.firstIndex(where: { $0.id == id }) else { return false }
        return abs(index - (featured.firstIndex { "\($0.id)" == selection } ?? 0)) <= 1
    }
    private func info(_ show: Anime, near: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AnimeLink(id: show.id, preview: show) {
                VStack(alignment: .leading, spacing: 8) {
                    SpotlightShowText(kicker: kicker(show), show: show, width: max(1, min(viewport.width - 2 * viewport.inset, 520)), near: near)
                    facts(show).font(.subheadline.monospacedDigit()).foregroundStyle(.primary.opacity(0.88)).lineLimit(2)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Opens the series").accessibilityIdentifier("featured-title-\(show.id)")
            HStack(spacing: 10) {
                AnimeLink(id: show.id, preview: show) { SpotlightPill(title: "Open") }.buttonStyle(.plain)
                    .accessibilityLabel("Open \(show.displayTitle)").accessibilityIdentifier("featured-details-\(show.id)")
                if !AnimePremiere.defersEpisodes(for: show) { ExploreWatchButton(anime: show) }
                ShowLibraryButton(anime: show, size: 50, identifier: "featured-add-library-\(show.id)")
            }.padding(.top, 18)
        }.multilineTextAlignment(.leading)
    }

    // MARK: Under the picture on iPhone

    private static let kinds: [(kind: PhoneKind, formats: [String])] = [
        (PhoneKind(id: "tv", title: "TV shows", detail: "Full seasons", tint: PhoneKind.tints[1]), ["TV"]),
        (PhoneKind(id: "movie", title: "Movies", detail: "One evening", tint: PhoneKind.tints[2]), ["MOVIE"]),
        (PhoneKind(id: "online", title: "Online", detail: "Made for streaming", tint: PhoneKind.tints[0]), ["ONA"]),
        (PhoneKind(id: "special", title: "Specials", detail: "OVAs and extras", tint: PhoneKind.tints[5]), ["OVA", "SPECIAL"])]
    /// What is chosen in the "…" menu shows above the page while it is on.
    @ViewBuilder private var phoneTop: some View {
        let season = self.season == .current() ? nil : self.season, dub = dubFilters.selection.isActive
        VStack(alignment: .leading, spacing: 14) {
            if season != nil || dub || error != nil { Color.clear.frame(height: 4) }
            if season != nil || dub {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let season {
                            Button { showSeasons = true } label: { SpotlightChip(title: season.label, selected: true, opensMenu: true) }
                                .accessibilityLabel("Season").accessibilityValue(season.label).accessibilityIdentifier("explore-season")
                            Button { self.season = .current() } label: { SpotlightChip(title: "This season", symbol: "xmark") }
                                .accessibilityLabel("Back to this season").accessibilityIdentifier("explore-current-season")
                        }
                        if dub { dubChips }
                    }.buttonStyle(.plain)
                }.contentMargins(.horizontal, Spotlight.margin, for: .scrollContent)
            }
            notices
        }
    }
    @ViewBuilder private var dubChips: some View {
        Button { showDubFilters = true } label: { SpotlightChip(title: dubFilters.selection.summary, symbol: "mic.fill", selected: true) }
            .accessibilityLabel("Dub filters: \(dubFilters.selection.summary)").accessibilityHint("Adjust dub filters")
            .accessibilityIdentifier("explore-active-dub-filters")
        Button { dubFilters.selection = DiscoveryPreferences() } label: { SpotlightChip(title: "Clear", symbol: "xmark") }
            .accessibilityLabel("Clear dub filters").accessibilityIdentifier("explore-clear-dub-filters")
    }
    private var seasonLook: SeasonTilesLook { SeasonTilesLook(saved: savedSeasonLook) }
    /// Kinds of shows, and the four seasons a tap away unless they are switched off.
    @ViewBuilder private var greeting: some View {
        if seasonLook == .hidden { kindTiles } else {
            VStack(spacing: 16) {
                PhoneQuestion(text: "What will you watch?")
                Picker("Tiles", selection: $showsSeasonTiles) { Text("Kinds").tag(false); Text("Seasons").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260).accessibilityIdentifier("explore-tiles-switch")
                if showsSeasonTiles {
                    PhoneSeasonTiles(look: seasonLook, tiles: SeasonTile.around(.current()), covers: seasonCovers.covers, current: currentShows)
                } else {
                    PhoneKindGrid(kinds: Self.kinds.map(\.kind), covers: covers.covers, identifier: "explore-kind-", route: { kindRoute($0) })
                        .accessibilityElement(children: .contain).accessibilityIdentifier("explore-kinds")
                }
            }.padding(.horizontal, Spotlight.margin)
        }
    }
    private func kindRoute(_ kind: PhoneKind) -> DiscoveryRoute {
        DiscoveryRoute(category: .trending, titleOverride: kind.title, formats: Self.kinds.first { $0.kind.id == kind.id }?.formats ?? [])
    }
    /// The season that is on, whichever one the page is showing.
    private var currentShows: [HomeArtwork] {
        let current = SeasonSelection.current()
        let response = season == current ? shown : store.exploreCache.remembered(current, includeAdult: store.includeAdult)?.response
        return Array((response?.media(for: .seasonal) ?? []).filter { store.isVisible($0) }.prefix(3).map(HomeArtwork.anime))
    }
    /// A cover for each season tile that shows one: this page has three of the
    /// seasons already, the one before them is looked up.
    private func fillSeasonCovers() async {
        guard phone, showsSeasonTiles, seasonLook == .covers || seasonLook == .currentFirst, shown != nil || error != nil else { return }
        let store = self.store, tiles = SeasonTile.around(.current())
        var known: [String: HomeArtwork] = [:]
        if season == .current() {
            for (place, category) in [(SeasonTile.Place.now, DiscoveryCategory.seasonal), (.next, .upcoming)] {
                if let tile = tiles.first(where: { $0.place == place }) { known[tile.id] = shown?.media(for: category).first { store.isVisible($0) }.map(HomeArtwork.anime) }
            }
        }
        await seasonCovers.fill(tiles.map(\.id), key: "\(store.includeAdult)-\(SeasonSelection.current().label)", known: known) { id in
            guard let tile = tiles.first(where: { $0.id == id }),
                  let page = try? await store.aniList.browse(DiscoveryFilters(category: .seasonal, selection: tile.selection)) else { return nil }
            return (page.media ?? []).first { store.isVisible($0) }.map(HomeArtwork.anime)
        }
    }
    private var kindTiles: some View {
        PhoneGreeting(question: "What will you watch?", kinds: Self.kinds.map(\.kind), covers: covers.covers, identifier: "explore-kind-", route: { kindRoute($0) })
            .accessibilityElement(children: .contain).accessibilityIdentifier("explore-kinds")
    }
    /// The tiles show titles this page already has. Only a kind it has none of is looked up.
    private func fillCovers() async {
        guard shown != nil || error != nil else { return }
        let store = self.store
        let listed = [DiscoveryCategory.trending, .topRated, .seasonal, .upcoming, .previousSeason].flatMap { shown?.media(for: $0) ?? [] }.filter { store.isVisible($0) }
        var known: [String: HomeArtwork] = [:]
        for value in Self.kinds { known[value.kind.id] = listed.first { $0.format.map(value.formats.contains) == true }.map(HomeArtwork.anime) }
        await covers.fill(Self.kinds.map(\.kind.id), key: "\(store.includeAdult)", known: known) { id in
            guard let formats = Self.kinds.first(where: { $0.kind.id == id })?.formats,
                  let page = try? await store.aniList.browse(DiscoveryFilters(formats: formats)) else { return nil }
            return (page.media ?? []).first { store.isVisible($0) }.map(HomeArtwork.anime)
        }
    }

    // MARK: Under the picture

    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { showSeasons = true } label: { SpotlightChip(title: season.label, selected: season != .current(), opensMenu: true) }
                        .accessibilityLabel("Season").accessibilityValue(season.label).accessibilityIdentifier("explore-season")
                    if dubFilters.selection.isActive { dubChips } else {
                        Button { showDubFilters = true } label: { SpotlightChip(title: "Dubs", symbol: "mic") }
                            .accessibilityLabel("Dub filters").accessibilityValue(dubFilters.selection.summary).accessibilityIdentifier("explore-dub-filter-toolbar")
                    }
                    Menu {
                        ForEach(DiscoveryGenres.all, id: \.self) { genre in Button(genre) { navigator?.openGenre(genre) } }
                    } label: { SpotlightChip(title: "Genres", opensMenu: true) }.accessibilityIdentifier("explore-genre-menu")
                    PageLink { StudioDirectoryView() } label: { SpotlightChip(title: "Studios") }.accessibilityIdentifier("explore-studio-directory")
                }.buttonStyle(.plain)
            }.contentMargins(.horizontal, Spotlight.margin, for: .scrollContent)
            notices
        }
    }
    @ViewBuilder private var notices: some View {
        if dubFilters.selection.isActive && !dubs.loaded { ProgressView("Checking English dubs…").frame(maxWidth: .infinity) }
        if let error { NoticeView(message: error) { Task { await load(refresh: true) } }.padding(.horizontal, Spotlight.margin) }
        if dubFilters.selection.dub != .all && dubs.loaded && dubs.unavailable {
            NoticeView(message: "Dub information is temporarily incomplete. Existing matches are shown; adjust your dub filters to browse all anime.") {
                Task { await dubs.load(using: store.dubs, refresh: true) }
            }.padding(.horizontal, Spotlight.margin)
        }
    }

    // MARK: Rows

    private var coverWidth: CGFloat { min(CGFloat(min(360, max(100, posters.shelfWidth))), viewport.width * 0.8) }
    private var waits: Bool { error == nil && (loading || catalog.state.loadedKey == nil || waitsForDubs) }
    private var nothing: String {
        dubFilters.selection.isActive ? "No matches in this preview. Open See all to browse more titles or adjust your dub filters." : "No titles listed yet."
    }
    @ViewBuilder private func row(_ row: ExploreCatalogRow) -> some View {
        switch row {
        case .animeFormats: greeting
        case .topTen:
            section("Top 10 this week", link: .trending, identifier: "explore-category-topTen", values: values(.trending)) { TopTenShelf(anime: $0) }
                .accessibilityElement(children: .contain).accessibilityIdentifier("explore-top-ten-widget")
        case .seasonal:
            let current = season == .current()
            section(current ? "This season" : season.label, detail: current ? season.label + ", in the order they air" : "Its most popular titles", link: .seasonal, values: values(.seasonal)) {
                SeasonShelf(anime: $0, wide: viewport.isWide)
            }
        case .upcoming:
            section("Coming soon", detail: season == .current() ? nil : season.advanced(by: 1).label, link: .upcoming, values: values(.upcoming)) { ComingSoonRows(anime: $0, columns: viewport.isWide && !textSize.isAccessibilitySize ? 2 : 1) }
        case .previousSeason:
            section(season == .current() ? "Last season" : "The season before", detail: season.advanced(by: -1).label, link: .previousSeason, values: values(.previousSeason)) { shelf($0) }
        case .topAnime: section("Top anime of all time", link: .topRated, values: values(.topRated)) { shelf($0) }
        case .trending: section(phone ? "Trending this week" : "Trending", detail: phone ? nil : "Popular right now", link: .trending, values: values(.trending)) { shelf($0) }
        case .studios: AnimeStudioCollectionsWidget(refreshID: widgetRefreshID).padding(.horizontal, Spotlight.margin)
        case .animeGenres where phone:
            PhoneGenres(detail: "Every anime genre", genres: DiscoveryGenres.all.map { PhoneGenre(id: $0, title: $0) }, identifier: "explore-genre-") { PhoneAnimeGenresPage() } route: { genre in
                DiscoveryRoute(category: .trending, titleOverride: genre, genre: genre)
            }
        case .animeGenres: AnimeGenreWords().padding(.horizontal, Spotlight.margin)
        default: EmptyView()
        }
    }
    private func shelf(_ values: [Anime]) -> some View {
        HomeShelf { ForEach(values.prefix(16)) { ShowTile(anime: $0, width: coverWidth) } }
    }
    private func section<Content: View>(_ title: String, detail: String? = nil, link: DiscoveryCategory, identifier: String? = nil, values: [Anime],
                                        @ViewBuilder content: ([Anime]) -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: title, detail: detail) {
                NavigationLink(value: DiscoveryRoute(category: link, selection: season)) { SpotlightLink(title: "See all") }.buttonStyle(.plain)
                    .accessibilityLabel("See all, \(title)").accessibilityIdentifier(identifier ?? "explore-category-\(link.rawValue)")
            }
            if !values.isEmpty { content(values) }
            else if waits { SpotlightShelfPlaceholder(width: coverWidth).accessibilityIdentifier("explore-shelf-loading-\(link.rawValue)") }
            else if error == nil { Text(nothing).font(.subheadline).foregroundStyle(.secondary) }
        }.padding(.horizontal, Spotlight.margin).accessibilityElement(children: .contain).accessibilityIdentifier("explore-shelf-\(link.rawValue)")
    }

    // MARK: The end of the page

    private var foot: some View {
        VStack(spacing: 18) {
            if phone {
                Button(action: customize) { PhoneFootRow(title: "Customize this page") }.buttonStyle(.plain)
                    .background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Customize Explore").accessibilityIdentifier("explore-customize-page")
            } else { SpotlightFootButton(title: "Customize Explore", symbol: "pencil", action: customize).accessibilityIdentifier("explore-customize-page") }
            VStack(spacing: 4) {
                if let saved = catalog.state.savedAt {
                    HStack(spacing: 6) {
                        if loading { ProgressView().controlSize(.mini) }
                        Text("Catalog saved \(saved.formatted(.relative(presentation: .named))).")
                    }
                }
                DiscoveryDataNote()
            }.font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
    private var seasonPicker: some View {
        AppNavigationStack {
            Form {
                Picker("Season", selection: $season.season) { ForEach(AnimeSeason.allCases, id: \.self) { Text($0.label).tag($0) } }
                Picker("Year", selection: $season.year) { ForEach(Array((1970...SeasonSelection.current().year + 2).reversed()), id: \.self) { Text(String($0)).tag($0) } }
                Button("Current season") { season = .current(); showSeasons = false }
            }.navigationTitle("Browse seasons").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSeasons = false } } }
        }.presentationDetents([.medium])
    }
    private func load(refresh: Bool = false) async {
        await catalog.load(selection: season, includeAdult: store.includeAdult, api: store.aniList, cache: store.exploreCache, refresh: refresh)
    }
}

extension PosterLayout {
    /// The picture on top of Explore, by the "Featured poster" display options.
    @MainActor static func spotlightHeight(_ viewport: SpotlightViewport, _ posters: PosterPreferences) -> CGFloat {
        guard posters.fillFeaturedScreen else { return min(max(400, viewport.height - 160), CGFloat(min(950, max(400, posters.featuredHeight)))) }
        return viewport.picture(posters.balancedFeatured ? 0.58 : 0.74)
    }
}

/// Plays a show right from the picture, without opening its page.
private struct ExploreWatchButton: View {
    let anime: Anime
    @Environment(\.showActions) private var actions
    var body: some View {
        Button { actions?.watch(anime) } label: { SpotlightRound(symbol: "play.fill") }.buttonStyle(.plain)
            .accessibilityLabel("Watch \(anime.displayTitle)").accessibilityHint("Choose a stream and open it in your video player")
            .accessibilityIdentifier("featured-watch-\(anime.id)")
    }
}
