import SwiftUI
import AnimeCore

// Explore's manga and novels page.

/// What everyone is reading fills the top, then picks for you, your sources,
/// MangaBaka's lists, reading lists by others, and every format and genre.
struct MangaBakaExploreView: View {
    let viewport: SpotlightViewport
    @Binding var page: ExplorePageState
    /// Manga or Novels on iPhone. Nil on iPad.
    var tab: PhoneExploreTab? = nil
    let customize: () -> Void
    @EnvironmentObject private var preferences: AppStore
    var body: some View {
        // The session owns the catalog snapshot; coming back to the page reuses it.
        MangaBakaExploreContent(viewport: viewport, page: $page, tab: tab, customize: customize, model: preferences.readingExplore)
    }
}

/// The same page opened from another Explore design, under a navigation bar.
struct MangaBakaExplorePage: View {
    @State private var page = ExplorePageState()
    @State private var customizing = false
    var body: some View {
        GeometryReader { geometry in
            MangaBakaExploreView(viewport: SpotlightViewport(geometry), page: $page) { customizing = true }
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(page.hasPicture && !page.passed ? .hidden : .automatic, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Customize", systemImage: "slider.horizontal.3") { customizing = true } } }
        .sheet(isPresented: $customizing) {
            AppNavigationStack {
                ExploreCustomizationView(surface: .reading).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customizing = false } } }
            }
        }
    }
}

private struct MangaBakaExploreContent: View {
    let viewport: SpotlightViewport
    @Binding var page: ExplorePageState
    let tab: PhoneExploreTab?
    let customize: () -> Void
    @StateObject private var novels = PhoneNovelsModel()
    @ObservedObject var model: MangaBakaHomeModel
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @AppStorage(ExploreSurface.reading.storageKey) private var savedLayout = ""
    @AppStorage(ExplorePageColor.reading) private var remembered = ""
    @AppStorage(HomePageColor.storageKey) private var takesColor = true
    @State private var selection: String?
    @State private var widgetRefreshID = 0
    private var posters = PosterPreferences(.explore)

    init(viewport: SpotlightViewport, page: Binding<ExplorePageState>, tab: PhoneExploreTab?, customize: @escaping () -> Void, model: MangaBakaHomeModel) {
        self.viewport = viewport; self.customize = customize; self.model = model; self.tab = tab; _page = page
    }
    /// Feeds pinned to this page, for pull to refresh.
    private var pinnedFeeds: [DiscoveryFeed] {
        let feeds = DiscoveryFeeds(saved: savedFeeds)
        return ExplorePreferences(surface: .reading, saved: savedLayout).feeds.compactMap { feeds[$0] }
    }
    private func values(_ shelf: MangaBakaShelf) -> [MangaBakaSeries] {
        ((tab == .novels ? novels.items : model.items)[shelf] ?? []).filter { $0.isVisible(contentFilter: preferences.mangaBakaContent) }
    }

    /// Every series this page has, for the covers on the genres.
    private var loaded: [MangaBakaSeries] {
        [MangaBakaShelf.trending, .rising, .popular, .topRated].flatMap(values).map(details.complete)
    }

    var body: some View {
        let layout = ExplorePreferences(surface: .reading, saved: savedLayout)
        let featured = layout.showsPicture ? values(.trending).prefix(5).map(details.complete) : []
        let fill = ExplorePageColor.fill(page.accent, remembered: remembered, takesColor: takesColor, dark: scheme == .dark)
        ScrollView {
            // A bounded set of sections: they stay laid out while scrolling, and
            // the rows inside them load their covers as they come in.
            VStack(alignment: .leading, spacing: 0) {
                if tab == nil { top(Array(featured), waits: layout.showsPicture && !model.loading.isEmpty && model.items[.trending] == nil, fill: fill) }
                else {
                    PhoneExplorePicture(titles: featured.map(HomeArtwork.series), waits: layout.showsPicture && waitsForPicture, viewport: viewport, fill: fill,
                                        identifier: "reading-spotlight", page: $page, remembered: $remembered)
                        .task(id: featured.map(\.id)) { account.needDetails(Array(featured)) }
                }
                Group {
                    if tab == .novels { novelRows }
                    else {
                        ExploreRows(surface: .reading, refreshID: widgetRefreshID, widgetInset: Spotlight.margin,
                                    unavailable: account.connected ? [] : [.personal], controls: { DiscoveryFeedShortcuts(inset: Spotlight.margin) }) { rows in block(rows) }
                    }
                }.padding(.top, 26).frame(maxWidth: HomeView.maximumWidth).frame(maxWidth: .infinity)
                foot.padding(.horizontal, Spotlight.margin).padding(.top, Spotlight.gap).padding(.bottom, 32)
                    .frame(maxWidth: HomeView.maximumWidth).frame(maxWidth: .infinity)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        // Another part starts at its own top.
        .id(tab)
        .background { fill.ignoresSafeArea() }
        .accessibilityIdentifier("manga-explore-scroll")
        .environment(\.panelFill, Spotlight.panel).environment(\.homeShelfInset, Spotlight.margin)
        .readingActionSheets()
        .modifier(ExploreWidgetSupport(surface: .reading, refreshID: widgetRefreshID))
        .task(id: preferences.mangaBakaContent) { await model.load(api: account.api, contentFilter: preferences.mangaBakaContent) }
        .task(id: "\(account.connected)-\(account.connectionID)-\(preferences.mangaBakaContent)") {
            await account.loadRecommendations(contentFilter: preferences.mangaBakaContent)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await account.loadRecommendations(contentFilter: preferences.mangaBakaContent) } }
        }
        .task { await account.loadTaxonomy() }
        .task(id: "\(tab == .novels)-\(preferences.mangaBakaContent)") {
            if tab == .novels { await novels.load(api: account.api, contentFilter: preferences.mangaBakaContent) }
        }
        .refreshable {
            widgetRefreshID += 1
            if tab == .novels { reloadNovels() }
            async let catalog: Void = model.load(api: account.api, contentFilter: preferences.mangaBakaContent, refresh: true)
            async let personal: Void = account.loadRecommendations(contentFilter: preferences.mangaBakaContent, refresh: true)
            async let feeds: Void = DiscoveryFeedLoader.shared.refresh(pinnedFeeds, api: account.api, contentFilter: preferences.mangaBakaContent)
            _ = await (catalog, personal, feeds)
        }
    }
    private func reload() { Task { await model.load(api: account.api, contentFilter: preferences.mangaBakaContent, refresh: true) } }

    // MARK: Novels, on iPhone

    private func reloadNovels() { Task { await novels.load(api: account.api, contentFilter: preferences.mangaBakaContent, refresh: true) } }
    private var waitsForPicture: Bool {
        tab == .novels ? novels.items[.trending] == nil && novels.errors[.trending] == nil : !model.loading.isEmpty && model.items[.trending] == nil
    }
    private var novelRows: some View {
        LazyVStack(alignment: .leading, spacing: Spotlight.gap) {
            if account.connected { MangaBakaPersonalShelf(width: min(220, (viewport.width - 2 * Spotlight.margin - 14) / 2), novels: true).padding(.horizontal, Spotlight.margin) }
            ForEach([MangaBakaShelf.rising, .popular], id: \.self) { shelf in
                PhoneSeriesShelf(title: shelf.word + " novels", query: PhoneNovelsModel.query(shelf), identifier: "explore-novels-" + shelf.rawValue, items: values(shelf),
                                 width: min(CGFloat(min(360, max(100, posters.shelfWidth))), viewport.width * 0.8),
                                 loading: novels.items[shelf] == nil && novels.errors[shelf] == nil, error: novels.errors[shelf], retry: reloadNovels)
            }
            MangaBakaStacksShelf().padding(.horizontal, Spotlight.margin)
            PhoneFormatsAndGenres(formats: false, genres: true, format: .novel, series: loaded).padding(.horizontal, Spotlight.margin)
        }
    }

    // MARK: The picture

    @ViewBuilder private func top(_ featured: [MangaBakaSeries], waits: Bool, fill: Color) -> some View {
        let height = PosterLayout.spotlightHeight(viewport, posters), known = Dictionary(featured.map { ("\($0.id)", $0) }, uniquingKeysWith: { first, _ in first })
        let current = selection.flatMap { known[$0] } ?? featured.first
        Group {
            if !featured.isEmpty {
                SpotlightHero(titles: featured.map { SpotlightTitle(id: "\($0.id)", artwork: .series($0), title: $0.displayTitle) }, viewport: viewport, height: height,
                              fill: fill, identifier: "reading-spotlight", selection: $selection, passed: $page.passed) { title in
                    if let series = known[title.id] {
                        NavigationLink(value: MangaBakaSeriesRoute(series: series)) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
                    }
                } info: { title in
                    if let series = known[title.id] { info(series) }
                }
            } else {
                if waits { SpotlightPlaceholder(viewport: viewport, height: height).accessibilityIdentifier("reading-spotlight-loading") }
                else { Color.clear.frame(height: Spotlight.header) }
                SpotlightTopMarker(top: viewport.top, passed: $page.passed)
            }
        }
        .animation(AppMotion.content(reduceMotion), value: featured.isEmpty)
        .onChange(of: !featured.isEmpty || waits, initial: true) { _, value in page.hasPicture = value }
        .task(id: featured.map(\.id)) { account.needDetails(featured) }
        .task(id: current?.id) {
            guard let current, let found = await SpotlightColor.find(.series(current), extensions: extensions), !Task.isCancelled else { return }
            if page.accent != found { withAnimation(Spotlight.change(reduceMotion)) { page.accent = found } }
            if current.id == featured.first?.id, remembered != found.hex { remembered = found.hex }
        }
    }
    private func facts(_ series: MangaBakaSeries) -> Text {
        let parts = [series.formatLabel] + series.genres.prefix(2).map(\.label)
        let rest = Text(parts.joined(separator: " · "))
        guard let score = series.rating, score > 0 else { return rest }
        return Text(Image(systemName: "star.fill")).font(.footnote).foregroundStyle(Spotlight.star)
            + Text(" \((score / 10).formatted(.number.precision(.fractionLength(1)))) · ") + rest
    }
    private func info(_ series: MangaBakaSeries) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
                VStack(alignment: .leading, spacing: 8) {
                    SpotlightText(kicker: "Trending on MangaBaka", title: series.displayTitle)
                    facts(series).font(.subheadline.monospacedDigit()).foregroundStyle(.primary.opacity(0.88)).lineLimit(2)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Opens the series").accessibilityIdentifier("reading-featured-title-\(series.id)")
            HStack(spacing: 10) {
                NavigationLink(value: MangaBakaSeriesRoute(series: series)) { SpotlightPill(title: "Open") }.buttonStyle(.plain)
                    .accessibilityLabel("Open \(series.displayTitle)").accessibilityIdentifier("reading-featured-details-\(series.id)")
                SeriesLibraryButton(series: series, size: 50, identifier: "reading-featured-library-\(series.id)")
            }.padding(.top, 18)
        }.multilineTextAlignment(.leading)
    }

    // MARK: Sections

    @ViewBuilder private func block(_ rows: [ExploreCatalogRow]) -> some View {
        let shelves = rows.compactMap(\.readingShelf)
        Group {
            if !shelves.isEmpty {
                ReadingShelfTabs(shelves: shelves, columns: viewport.isWide ? 6 : 3, model: model, values: values, retry: reload)
            } else if rows.contains(.formats) || rows.contains(.genres) {
                if tab == nil { ReadingFormatsAndGenres(formats: rows.contains(.formats), genres: rows.contains(.genres)) }
                else { PhoneFormatsAndGenres(formats: rows.contains(.formats), genres: rows.contains(.genres), series: loaded) }
            } else {
                switch rows.first {
                case .yourReading?: MangaReadingTiles()
                case .stacks?: MangaBakaStacksShelf()
                case .personal?: MangaBakaPersonalShelf(width: min(220, (viewport.width - 2 * Spotlight.margin - 14) / 2))
                default: EmptyView()
                }
            }
        }.padding(.horizontal, Spotlight.margin)
    }

    // MARK: The end of the page

    @ViewBuilder private var foot: some View { if tab == nil { buttons } else { PhoneReadingFoot(customize: customize) } }
    private var buttons: some View {
        VStack(spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { customizeButton("Customize"); ratingsButton }
                VStack(spacing: 10) { customizeButton("Customize Explore"); ratingsButton }
            }
            MangaBakaAttribution(centered: true)
        }
    }
    private func customizeButton(_ title: String) -> some View {
        SpotlightFootButton(title: title, symbol: "pencil", action: customize).accessibilityLabel("Customize Explore").accessibilityIdentifier("explore-customize-page")
    }
    private var ratingsButton: some View { MangaBakaContentButton(title: "Content ratings", wide: true) }
}

// MARK: Actions on a series

/// Adding a series to the MangaBaka library, from anywhere on a page.
private struct ReadingActionKey: EnvironmentKey { static let defaultValue: (@MainActor (MangaBakaSeries) -> Void)? = nil }
extension EnvironmentValues {
    var trackSeries: (@MainActor (MangaBakaSeries) -> Void)? {
        get { self[ReadingActionKey.self] }
        set { self[ReadingActionKey.self] = newValue }
    }
}
private struct ReadingActionSheets: ViewModifier {
    @EnvironmentObject private var account: MangaBakaStore
    @State private var tracking: MangaBakaSeries?
    @State private var signingIn = false
    func body(content: Content) -> some View {
        content.environment(\.trackSeries) { series in if account.connected { tracking = series } else { signingIn = true } }
            .sheet(item: $tracking) { series in AppNavigationStack { MangaBakaTrackingView(series: series) } }
            .sheet(isPresented: $signingIn) {
                AppNavigationStack { MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { signingIn = false } } } }
            }
    }
}
extension View { func readingActionSheets() -> some View { modifier(ReadingActionSheets()) } }

/// Adds a series to the MangaBaka library, or opens its entry once it is there.
struct SeriesLibraryButton: View {
    let series: MangaBakaSeries
    var size: CGFloat = 44
    var identifier: String? = nil
    @EnvironmentObject private var account: MangaBakaStore
    @Environment(\.trackSeries) private var track
    var body: some View {
        let listed = account.entries[series.id] != nil
        Button { track?(series) } label: {
            SpotlightRound(symbol: listed ? "checkmark" : "plus", size: size).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(listed ? "Edit \(series.displayTitle) in library" : "Add \(series.displayTitle) to library").accessibilityIdentifier(ifPresent: identifier)
    }
}
private struct SeriesMenu: View {
    let series: MangaBakaSeries
    @EnvironmentObject private var account: MangaBakaStore
    @Environment(\.trackSeries) private var track
    @Environment(\.stackNavigator) private var navigator
    var body: some View {
        if let track {
            let listed = account.entries[series.id] != nil
            Button(listed ? "Edit in library" : "Add to library", systemImage: listed ? "slider.horizontal.3" : "plus") { track(series) }
        }
        Button("Search in your sources", systemImage: "sparkle.magnifyingglass") { navigator?.open(MangaSearchRoute(titles: [series.displayTitle])) }
        if !series.genres.isEmpty {
            Menu("More like this", systemImage: "theatermasks") {
                ForEach(series.genres, id: \.name) { genre in
                    Button(genre.label) { navigator?.open(MangaBakaBrowseRoute(query: .init(genres: [MangaBakaGenre(value: genre.name, label: genre.label)]))) }
                }
            }
        }
    }
}

// MARK: Series

/// The line under a series' title: its rating and its format.
struct SeriesFacts: View {
    let series: MangaBakaSeries
    var body: some View {
        HStack(spacing: 5) {
            if let score = series.rating, score > 0 {
                SpotlightRating(score: score / 10)
                Text("·").accessibilityHidden(true)
            }
            Text(series.formatLabel)
        }.font(.footnote).foregroundStyle(.secondary).lineLimit(1)
    }
}

/// A series in a grid of covers. Fills the width it gets.
struct SeriesTile: View {
    let series: MangaBakaSeries
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    var body: some View {
        let series = details.complete(self.series)
        NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
            VStack(alignment: .leading, spacing: 9) {
                HomeGridCover(artwork: .series(series), cornerRadius: 14)
                    .overlay(alignment: .topTrailing) { if account.entries[series.id] != nil { SpotlightLibraryMark().padding(7) } }
                SpotlightTileText(title: series.displayTitle) { SeriesFacts(series: series) }
            }.foregroundStyle(.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { SeriesMenu(series: series) }.accessibilityIdentifier("explore-series-\(series.id)")
            .onAppear { account.needDetails(self.series) }
    }
}

// MARK: MangaBaka's lists

extension MangaBakaShelf {
    /// Its name as a word beside the others.
    var word: String {
        switch self {
        case .trending: return "Trending"; case .rising: return "Rising"; case .hiddenGems: return "Hidden gems"; case .popular: return "Popular"
        case .topRated: return "Top rated"; case .newReleases: return "New releases"; case .recentlyAdded: return "Recently added"; case .recommended: return "For you"
        }
    }
    var link: String {
        switch self {
        case .newReleases: return "See all new releases"; case .hiddenGems: return "See all hidden gems"; case .recommended: return "See all picks"
        default: return "See all \(word.lowercased()) titles"
        }
    }
}

/// Lists that stand next to each other share one place: their names are words
/// to switch between, over the first covers of the chosen one.
private struct ReadingShelfTabs: View {
    let shelves: [MangaBakaShelf]
    let columns: Int
    @ObservedObject var model: MangaBakaHomeModel
    let values: (MangaBakaShelf) -> [MangaBakaSeries]
    let retry: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chosen: MangaBakaShelf?
    private var shelf: MangaBakaShelf { chosen.flatMap { shelves.contains($0) ? $0 : nil } ?? shelves[0] }
    var body: some View {
        let shelf = self.shelf, items = values(shelf), columns = textSize.isAccessibilitySize ? 2 : self.columns
        VStack(alignment: .leading, spacing: 14) {
            if shelves.count > 1 { words } else { HomeWidgetHeader(title: shelf.word) }
            if !items.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: columns), spacing: 20) {
                    ForEach(items.prefix(6)) { SeriesTile(series: $0) }
                }
            } else if model.loading.contains(shelf) || (model.items[shelf] == nil && model.errors[shelf] == nil) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: columns), spacing: 20) {
                    ForEach(0..<6, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 9) {
                            Color.clear.aspectRatio(1 / 1.45, contentMode: .fit).background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            SpotlightTileText(title: " ") { Text(" ").font(.footnote) }
                        }
                    }
                }.accessibilityElement(children: .ignore).accessibilityLabel("Loading " + shelf.label)
            } else if model.errors[shelf] == nil {
                Text("No titles match your content ratings.").font(.subheadline).foregroundStyle(.secondary)
            }
            if let error = model.errors[shelf] { NoticeView(message: error, action: retry) }
            NavigationLink(value: MangaBakaBrowseRoute(query: .init(shelf: shelf))) {
                Text(shelf.link).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("explore-list-link")
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-lists")
    }
    private var words: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(shelves, id: \.self) { value in
                        let selected = value == shelf
                        Button {
                            withAnimation(AppMotion.content(reduceMotion)) { chosen = value; proxy.scrollTo(value, anchor: .center) }
                        } label: {
                            Text(value.word).wideText(21).foregroundStyle(.primary.opacity(selected ? 1 : 0.55)).lineLimit(1).fixedSize().frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).id(value).accessibilityAddTraits(selected ? [.isSelected, .isHeader] : []).accessibilityIdentifier("explore-list-" + value.rawValue)
                    }
                }
            }.contentMargins(.horizontal, Spotlight.margin, for: .scrollContent).padding(.horizontal, -Spotlight.margin).padding(.vertical, -6)
        }
    }
}

// MARK: Picked for you

/// MangaBaka's picks for the connected account, new every week.
struct MangaBakaPersonalShelf: View {
    var width: CGFloat = 188
    /// Only the novels among the picks, and nothing when there are none.
    var novels = false
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    @EnvironmentObject private var preferences: AppStore
    var body: some View {
        let state = account.recommendationState
        let items = state.items.map(details.complete).filter { $0.isVisible(contentFilter: preferences.mangaBakaContent) && (!novels || $0.type == "novel") }
        if !novels || !items.isEmpty { shelf(state, items: items) }
    }
    private func shelf(_ state: MangaBakaRecommendationsState, items: [MangaBakaSeries]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "For your next read", detail: "Picked for you by MangaBaka. New every week.") {
                HStack(spacing: 0) {
                    if state.loading { ProgressView().frame(width: 44, height: 44) }
                    else {
                        Button(action: refresh) {
                            Image(systemName: "arrow.clockwise").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Refresh manga recommendations").accessibilityIdentifier("explore-personal-refresh")
                    }
                    NavigationLink(value: MangaBakaBrowseRoute(query: .init(shelf: .recommended))) { SpotlightLink(title: "See all") }.buttonStyle(.plain)
                        .accessibilityLabel("See all picks for you").accessibilityIdentifier("explore-personal-see-all")
                }
            }
            if !items.isEmpty {
                HomeShelf(spacing: 14) { ForEach(items) { PersonalPick(series: $0, width: width) } }
            } else if state.loading {
                HomeShelf(spacing: 14) {
                    ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Spotlight.panel).frame(width: width, height: width * 1.45) }
                }.allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel("Loading picks for you")
            } else if state.error == nil {
                Text(state.emptyMessage).font(.subheadline).foregroundStyle(.secondary)
                Link("View recommendations on MangaBaka", destination: URL(string: "https://mangabaka.org/my/recommendations")!).font(.subheadline)
            }
            if let error = state.error { NoticeView(message: error, action: refresh) }
            if let notice = account.recommendationCacheNotice { Text(notice).font(.footnote).foregroundStyle(.orange) }
        }
        // Slim picks hidden for an unknown content rating are looked up too.
        .task(id: state.items.map(\.id)) { account.needDetails(state.items) }
        .accessibilityElement(children: .contain).accessibilityIdentifier("explore-personal")
    }
    private func refresh() { Task { await account.loadRecommendations(contentFilter: preferences.mangaBakaContent, refresh: true) } }
}
private struct PersonalPick: View {
    let series: MangaBakaSeries
    let width: CGFloat
    @EnvironmentObject private var account: MangaBakaStore
    var body: some View {
        NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
            VStack(alignment: .leading, spacing: 5) {
                HomeCover(artwork: .series(series), width: width, cornerRadius: 18)
                    .overlay(alignment: .topTrailing) { if account.entries[series.id] != nil { SpotlightLibraryMark().padding(9) } }.padding(.bottom, 6)
                Text(series.displayTitle).font(.callout.weight(.bold)).lineLimit(2)
                SeriesFacts(series: series)
                if !series.genres.isEmpty { Text(series.genres.prefix(3).map(\.label).joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
            }.multilineTextAlignment(.leading).frame(width: width, alignment: .topLeading).foregroundStyle(.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { SeriesMenu(series: series) }.accessibilityIdentifier("explore-personal-\(series.id)")
            .onAppear { account.needDetails(series) }
    }
}

// MARK: Formats and genres

struct ReadingFormatsAndGenres: View {
    let formats: Bool
    let genres: Bool
    /// Looks for a genre in one format only.
    var format: MangaBakaFormat? = nil
    @EnvironmentObject private var account: MangaBakaStore
    /// What people look for most comes first; the page behind "All tags" has everything.
    private static let first = ["action", "fantasy", "romance", "isekai", "comedy", "drama", "adventure", "mystery", "horror", "sci-fi", "sci fi", "slice of life",
                                "supernatural", "historical", "psychological", "sports", "martial arts", "school life", "thriller", "mecha"]
    static func popular(_ genres: [MangaBakaGenre], limit: Int) -> [MangaBakaGenre] {
        let known = Dictionary(genres.map { ($0.label.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        return Array(first.compactMap { known[$0] }.prefix(limit))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: formats && genres ? "Formats and genres" : (formats ? "Formats" : "Genres"))
            if formats {
                MangaBakaFlowLayout(spacing: 8) {
                    ForEach(MangaBakaFormat.allCases, id: \.self) { format in
                        NavigationLink(value: MangaBakaBrowseRoute(query: .init(format: format))) { SpotlightChip(title: format.label) }.buttonStyle(.plain)
                            .accessibilityHint(format.detail).accessibilityIdentifier("explore-format-" + format.rawValue)
                    }
                }
            }
            if genres {
                MangaBakaFlowLayout(spacing: 8, lineSpacing: 2) {
                    ForEach(Self.popular(account.catalogGenres, limit: 12)) { genre in
                        NavigationLink(value: MangaBakaBrowseRoute(query: .init(format: format, genres: [genre]))) { SpotlightWord(title: genre.label, color: GenreColor.color(genre.label)) }
                            .buttonStyle(.plain).accessibilityIdentifier("explore-reading-genre-" + genre.value)
                    }
                    PageLink { MangaBakaTaxonomyView() } label: { SpotlightWord(title: "All tags") }.buttonStyle(.plain)
                        .accessibilityLabel("Every genre, tag and content rating").accessibilityIdentifier("explore-all-tags")
                }
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-formats-genres")
    }
}
