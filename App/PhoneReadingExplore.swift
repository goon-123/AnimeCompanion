import SwiftUI
import AnimeCore

// Explore's Manga & Novels page on iPhone. iPad has `MangaBakaExploreContent`.

/// What to read by format, reading lists, your sources, picks and feeds, then
/// one row for each of MangaBaka's lists.
struct PhoneReadingExplore: View {
    let viewport: SpotlightViewport
    let customize: () -> Void
    @ObservedObject var model: MangaBakaHomeModel
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @StateObject private var covers = PhoneKindCovers()
    @State private var widgetRefreshID = 0
    /// Opened from the page, not from its row: rows come and go while scrolling and loading.
    @State private var editor: DiscoveryFeedEditorRequest?
    private var posters = PosterPreferences(.explore)

    init(viewport: SpotlightViewport, model: MangaBakaHomeModel, customize: @escaping () -> Void) {
        self.viewport = viewport; self.model = model; self.customize = customize
    }
    private var filter: MangaBakaContentFilter { preferences.mangaBakaContent }
    private func values(_ shelf: MangaBakaShelf) -> [MangaBakaSeries] { (model.items[shelf] ?? []).filter { $0.isVisible(contentFilter: filter) } }
    private var coverWidth: CGFloat { min(CGFloat(min(360, max(100, posters.shelfWidth))), viewport.width * 0.8) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ExploreRows(surface: .phoneReading, refreshID: widgetRefreshID, widgetInset: Spotlight.margin, controls: { EmptyView() }) { rows in
                    ForEach(rows, id: \.self) { row($0) }
                }.padding(.top, Spotlight.header + 22)
                PhoneReadingFoot(customize: customize).padding(.horizontal, Spotlight.margin).padding(.top, Spotlight.gap).padding(.bottom, 32)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { Theme.background.ignoresSafeArea() }
        .accessibilityIdentifier("manga-explore-scroll")
        .environment(\.panelFill, Spotlight.panel).environment(\.homeShelfInset, Spotlight.margin)
        .readingActionSheets().discoveryFeedEditor($editor)
        .modifier(ExploreWidgetSupport(surface: .phoneReading, refreshID: widgetRefreshID))
        .task(id: filter) { await model.load(api: account.api, contentFilter: filter) }
        .task(id: "\(account.connected)-\(account.connectionID)-\(filter)") { await account.loadRecommendations(contentFilter: filter) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await account.loadRecommendations(contentFilter: filter) } }
        }
        .task { await account.loadTaxonomy() }
        .task(id: "\(filter)-\(model.items[.popular] != nil || model.errors[.popular] != nil)") { await fillCovers() }
        .refreshable {
            widgetRefreshID += 1
            async let catalog: Void = model.load(api: account.api, contentFilter: filter, refresh: true)
            async let personal: Void = account.loadRecommendations(contentFilter: filter, refresh: true)
            async let feeds: Void = DiscoveryFeedLoader.shared.refresh(openedFeeds, api: account.api, contentFilter: filter)
            _ = await (catalog, personal, feeds)
        }
    }
    /// The feeds looked at since the app started. The others load when they are chosen.
    private var openedFeeds: [DiscoveryFeed] { DiscoveryFeeds(saved: savedFeeds).items.filter { DiscoveryFeedLoader.shared.state($0.id) != nil } }

    // MARK: Rows

    @ViewBuilder private func row(_ row: ExploreCatalogRow) -> some View {
        switch row {
        case .formats:
            PhoneGreeting(question: "What will you read?", kinds: Self.kinds, covers: covers.covers, identifier: "explore-format-") { kind in
                MangaBakaBrowseRoute(query: .init(format: MangaBakaFormat(rawValue: kind.id)))
            }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-formats")
        case .stacks: MangaBakaStacksShelf(tiles: true).padding(.horizontal, Spotlight.margin)
        case .yourReading: PhoneSourcesShelf()
        case .personal: PhoneForYou(editor: $editor)
        case .genres:
            let genres = ReadingFormatsAndGenres.popular(account.catalogGenres, limit: 12)
            PhoneGenres(detail: "Every genre, tag and content rating", genres: genres.map { PhoneGenre(id: $0.value, title: $0.label) }, identifier: "explore-reading-genre-") {
                MangaBakaTaxonomyView()
            } route: { id in MangaBakaBrowseRoute(query: .init(genres: genres.filter { $0.value == id })) }
        default:
            if let shelf = row.readingShelf {
                PhoneSeriesShelf(title: shelf.label, query: .init(shelf: shelf), identifier: "explore-reading-list-" + shelf.rawValue, items: values(shelf), width: coverWidth,
                                 loading: model.loading.contains(shelf) || (model.items[shelf] == nil && model.errors[shelf] == nil), error: model.errors[shelf]) {
                    Task { await model.load(api: account.api, contentFilter: filter, refresh: true) }
                }
            }
        }
    }

    // MARK: The formats' covers

    private static let kinds = zip(MangaBakaFormat.allCases, PhoneKind.tints).map { PhoneKind(id: $0.rawValue, title: $0.label, detail: $0.detail, tint: $1) }
    private static func calm(_ series: MangaBakaSeries) -> Bool { series.coverURL != nil && series.contentRating == MangaBakaContentRating.safe.rawValue }
    private func fillCovers() async {
        guard model.items[.popular] != nil || model.errors[.popular] != nil else { return }
        let listed = (values(.popular) + values(.topRated) + values(.trending)).filter(Self.calm)
        var known: [String: HomeArtwork] = [:]
        for series in listed where known[series.type] == nil { known[series.type] = .series(series) }
        let api = account.api, filter = self.filter
        await covers.fill(Self.kinds.map(\.id), key: "\(filter)", known: known) { id in
            guard let format = MangaBakaFormat(rawValue: id) else { return nil }
            let found = try? await api.browse(.init(format: format), limit: 12, contentFilter: filter).items.filter { $0.isVisible(contentFilter: filter) && $0.coverURL != nil }
            return (found?.first(where: Self.calm) ?? found?.first).map(HomeArtwork.series)
        }
    }
}

// MARK: Your sources

/// Every source as its icon, the ones read from most first.
struct PhoneSourcesShelf: View {
    /// iPad's page also has the search of every source and what was saved from them.
    var searches = false
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    var body: some View {
        let listed = extensions.listedSources(mature: preferences.mangaBakaContent.allowsMatureSources)
        let sources = reading.state.byUse(listed)
        // One extension can have the same source in several languages.
        let names = Dictionary(grouping: sources, by: \.name).filter { $0.value.count > 1 }
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "Your sources") {
                NavigationLink(value: MangaReadingDestination.sources) { SpotlightLink(title: "Manage") }.buttonStyle(.plain)
                    .accessibilityLabel("Manage your sources").accessibilityIdentifier("explore-reading-sources")
            }
            if !sources.isEmpty {
                HomeShelf(spacing: 10) {
                    ForEach(sources) { source in
                        NavigationLink(value: MangaSourceBrowseRoute(source: source)) {
                            VStack(spacing: 8) {
                                PhoneSourceIcon(source: source, size: 68, cornerRadius: 17)
                                Text(names[source.name] == nil ? source.name : source.name + " " + source.language.uppercased())
                                    .font(.footnote.weight(.medium)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
                            }.frame(width: 84).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(source.name + ", " + MangaInstalledSourcesView.languageLabel(source.language))
                            .contextMenu { PhoneSourceMenu(source: source, navigator: navigator) }
                            .accessibilityIdentifier("explore-source-" + source.sourceID)
                    }
                }
            } else if extensions.loading {
                HomeShelf(spacing: 26) {
                    ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Spotlight.panel).frame(width: 68, height: 68) }
                }.allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel("Loading your sources")
            } else {
                PageLink { PhoneAddSources() } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent).frame(width: 30).accessibilityHidden(true)
                        Text(extensions.unreadableState ? "Your installed sources could not be read." : "Add your first source").font(.headline)
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }.padding(.horizontal, 16).frame(minHeight: 64)
                        .background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }.buttonStyle(.plain).accessibilityIdentifier("explore-add-first-source")
            }
            if searches {
                HStack(spacing: 8) {
                    NavigationLink(value: MangaSearchRoute(titles: [])) { SpotlightChip(title: "Search all sources", symbol: "magnifyingglass") }
                        .accessibilityHint("Finds a title in every source you installed").accessibilityIdentifier("explore-reading-search")
                    Button { navigation.openSavedSeries() } label: { SpotlightChip(title: "Saved series", symbol: "bookmark") }
                        .accessibilityHint("Opens Local in My Library").accessibilityIdentifier("explore-open-saved-library")
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal, Spotlight.margin)
            .accessibilityElement(children: .contain).accessibilityIdentifier("explore-your-reading")
            .task {
                async let sources: Void = extensions.load(refreshCatalog: false)
                async let saved: Void = reading.load()
                _ = await (sources, saved)
            }
    }
}

// MARK: For you

/// MangaBaka's picks and the feeds made here, behind one row of names. The
/// chosen one fills the row of covers under them.
struct PhoneForYou: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stackNavigator) private var navigator
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    /// Which feeds show on Explore is kept with iPad's page, for both.
    @AppStorage(ExploreSurface.reading.storageKey) private var savedPins = ""
    @State private var chosen: UUID?
    /// "For you" was tapped, although there are no picks without an account.
    @State private var wantsPicks = false
    var coverWidth: CGFloat = 150
    @Binding var editor: DiscoveryFeedEditorRequest?
    @State private var deleting: DiscoveryFeed?
    private var feeds: [DiscoveryFeed] {
        let pinned = Set(ExplorePreferences(surface: .reading, saved: savedPins).feeds)
        return DiscoveryFeeds(saved: savedFeeds).arranged.filter { pinned.contains($0.id) }
    }
    var body: some View {
        let feeds = self.feeds
        let current = feeds.first { $0.id == chosen } ?? (account.connected || wantsPicks ? nil : feeds.first)
        VStack(alignment: .leading, spacing: 12) {
            HomeWidgetHeader(title: current?.name ?? "For you") {
                if let current {
                    NavigationLink(value: DiscoveryFeedRoute(id: current.id)) { SpotlightLink(title: "See all") }.buttonStyle(.plain)
                        .accessibilityLabel("See all, " + current.name).accessibilityIdentifier("explore-feed-see-all")
                } else if account.connected {
                    NavigationLink(value: MangaBakaBrowseRoute(query: .init(shelf: .recommended))) { SpotlightLink(title: "See all") }.buttonStyle(.plain)
                        .accessibilityLabel("See all picks for you").accessibilityIdentifier("explore-personal-see-all")
                }
            }.padding(.horizontal, Spotlight.margin)
            names(feeds, current: current)
            Group {
                if let current { PhoneFeedCovers(feed: current, width: coverWidth).id(current.id) } else { PhonePicks(width: coverWidth) }
            }.padding(.horizontal, Spotlight.margin).padding(.top, 2)
        }
        .onChange(of: feeds.map(\.id)) { old, new in
            // A feed just made is the one to look at.
            if let added = new.first(where: { !old.contains($0) }) { chosen = added }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("explore-personal")
    }
    private func choose(_ id: UUID?) {
        withAnimation(AppMotion.content(reduceMotion)) { chosen = id; wantsPicks = id == nil }
    }
    private func names(_ feeds: [DiscoveryFeed], current: DiscoveryFeed?) -> some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button { choose(nil) } label: { SpotlightChip(title: "For you", selected: current == nil) }.buttonStyle(.plain).id("for-you")
                            .accessibilityAddTraits(current == nil ? .isSelected : []).accessibilityIdentifier("explore-feed-for-you")
                        ForEach(feeds) { feed in
                            Button { choose(feed.id) } label: { SpotlightChip(title: feed.name, selected: current?.id == feed.id) }.buttonStyle(.plain).id(feed.id.uuidString)
                                .contextMenu { menu(feed) }
                                .accessibilityAddTraits(current?.id == feed.id ? .isSelected : []).accessibilityIdentifier("explore-feed-" + feed.name)
                        }
                    }
                }
                .contentMargins(.leading, Spotlight.margin, for: .scrollContent).contentMargins(.trailing, 24, for: .scrollContent)
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 24)
                    }
                }
                .onChange(of: current?.id) { _, id in withAnimation(AppMotion.content(reduceMotion)) { proxy.scrollTo(id?.uuidString ?? "for-you", anchor: .center) } }
            }
            Button { editor = .new() } label: {
                Image(systemName: "plus").font(.body.weight(.bold)).foregroundStyle(Theme.onAccent).frame(width: 44, height: 44)
                    .background(Theme.accent, in: Circle()).contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel("New feed").accessibilityIdentifier("explore-new-feed")
                .contextMenu {
                    Button("New feed", systemImage: "plus") { editor = .new() }
                    Button("All feeds", systemImage: "rectangle.stack") { navigator?.open(DiscoveryFeedManagerRoute()) }
                }
        }.padding(.trailing, Spotlight.margin)
            .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { feed in
                Button("Delete feed", role: .destructive) { DiscoveryFeedActions.delete(feed.id) }
            } message: { _ in Text("The feed is removed from Home and Explore. Your library isn't changed.") }
    }
    @ViewBuilder private func menu(_ feed: DiscoveryFeed) -> some View {
        Button("Edit", systemImage: "slider.horizontal.3") { editor = .edit(feed) }
        Button("Copy", systemImage: "plus.square.on.square") {
            if let copy = DiscoveryFeedActions.duplicate(feed.id) { DiscoveryFeedPins.setExplore(copy.id, true) }
        }.disabled(DiscoveryFeeds(saved: savedFeeds).isFull)
        Button("Refresh", systemImage: "arrow.clockwise") {
            Task { await DiscoveryFeedLoader.shared.load(feed, api: account.api, contentFilter: preferences.mangaBakaContent, refresh: true) }
        }
        Button("All feeds", systemImage: "rectangle.stack") { navigator?.open(DiscoveryFeedManagerRoute()) }
        Divider()
        Button("Hide from Explore", systemImage: "eye.slash") { DiscoveryFeedPins.setExplore(feed.id, false) }
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = feed }
    }
}

/// The large covers under For you.
private struct PhoneLargeCovers: View {
    let width: CGFloat
    let items: [MangaBakaSeries]
    let loading: Bool
    let empty: String
    var body: some View {
        if !items.isEmpty { HomeShelf { ForEach(items) { SeriesTile(series: $0, large: width).frame(width: width) } } }
        else if loading { SpotlightShelfPlaceholder(width: width) }
        else if !empty.isEmpty { Text(empty).font(.subheadline).foregroundStyle(.secondary) }
    }
}

/// MangaBaka's picks for the connected account, new every week.
private struct PhonePicks: View {
    let width: CGFloat
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    @State private var signingIn = false
    var body: some View {
        let state = account.recommendationState
        VStack(alignment: .leading, spacing: 12) {
            if account.connected {
                PhoneLargeCovers(width: width, items: state.items.map(details.complete).filter { $0.isVisible(contentFilter: preferences.mangaBakaContent) },
                                 loading: state.loading, empty: state.error == nil ? state.emptyMessage : "")
                if let error = state.error {
                    NoticeView(message: error) { Task { await account.loadRecommendations(contentFilter: preferences.mangaBakaContent, refresh: true) } }
                }
                if let notice = account.recommendationCacheNotice { Text(notice).font(.footnote).foregroundStyle(.orange) }
            } else {
                Text("Connect MangaBaka for picks based on what you read, new every week. Or tap + to make a feed of your own.").font(.subheadline).foregroundStyle(.secondary)
                Button { signingIn = true } label: { SpotlightChip(title: "Connect MangaBaka", symbol: "person.crop.circle.badge.plus") }.buttonStyle(.plain)
                    .accessibilityIdentifier("explore-connect-mangabaka")
            }
        }
        // Slim picks hidden for an unknown content rating are looked up too.
        .task(id: state.items.map(\.id)) { account.needDetails(state.items) }
        .sheet(isPresented: $signingIn) {
            AppNavigationStack { MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { signingIn = false } } } }
        }
    }
}

/// One feed's series.
private struct PhoneFeedCovers: View {
    let feed: DiscoveryFeed
    let width: CGFloat
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    @ObservedObject private var slot: DiscoveryFeedLoader.Slot
    init(feed: DiscoveryFeed, width: CGFloat) { self.feed = feed; self.width = width; _slot = ObservedObject(wrappedValue: DiscoveryFeedLoader.shared.slot(feed.id)) }
    var body: some View {
        let filter = preferences.mangaBakaContent, state = slot.state
        let library = feed.excludeLibrary ? DiscoveryFeedLibrary.make(account: account, reading: reading, links: links) : DiscoveryLibrary()
        let items = DiscoveryFeedResults.visible((state?.items ?? []).map(details.complete), feed: feed, contentFilter: filter, library: library)
        VStack(alignment: .leading, spacing: 12) {
            PhoneLargeCovers(width: width, items: items, loading: state == nil || state?.loading == true || (state?.updated == nil && state?.error == nil),
                             empty: state?.error == nil ? "No series match this feed yet. It fills in as series are added." : "")
            if let error = state?.error {
                NoticeView(message: error) { Task { await DiscoveryFeedLoader.shared.load(feed, api: account.api, contentFilter: filter, refresh: true) } }
            }
        }
        .task(id: feed.query.signature(contentFilter: filter, limit: DiscoveryFeedLoader.pageLimit)) {
            await DiscoveryFeedLoader.shared.load(feed, api: account.api, contentFilter: filter)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("discovery-feed-" + feed.name)
    }
}
