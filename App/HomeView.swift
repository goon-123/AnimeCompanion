import SwiftUI
import UIKit
import AnimeCore

struct HomeView: View {
    @AppStorage(HomeArtworkSize.storageKey) private var artworkSize = HomeArtworkSize.large.rawValue
    static let maximumWidth: CGFloat = 1180
    static let margin: CGFloat = Spotlight.margin
    var body: some View {
        GeometryReader { geometry in
            HomeDashboardView(viewport: SpotlightViewport(geometry))
                .environment(\.homeVisuals, HomeVisualMetrics(isPad: !PhoneDesign.isOn,
                    availableWidth: max(0, min(geometry.size.width, Self.maximumWidth) - Self.margin * 2),
                    artworkSize: HomeArtworkSize(rawValue: artworkSize) ?? .large))
                .environment(\.panelFill, Spotlight.panel)
        }
    }
}

/// A picture of what to go on with, then the page in its color: every widget
/// and pinned feed in the order Edit Home gives them.
private struct HomeDashboardView: View {
    let viewport: SpotlightViewport
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var sourceLinks: MangaSourceLinkStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var weeklySchedule: WeeklyScheduleStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.colorScheme) private var scheme
    @AppStorage(HomeColumns.storageKey) private var columns = HomeColumns.automatic.rawValue
    @AppStorage(HomePageColor.storageKey) private var takesColor = true
    @AppStorage(HomePageColor.rememberedKey) private var remembered = ""
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(HomePreferences.storageKey) private var sections = ""
    @AppStorage(CommunityDestination.storageKey) private var communitySource = CommunityDestination.aniList.rawValue
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @AppStorage(HomePictureLook.storageKey) private var pictureLook = ""
    @State private var accent: PosterAccent?
    @State private var passed = false
    @State private var hasPicture = false
    @State private var refreshing = false
    @State private var editing = false
    @State private var configuring: HomeSlot?
    @State private var pickingWidgets = false
    @State private var settings = false
    @State private var newsRefreshID = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var homeVisitID = 0
    private var preferences: HomePreferences { HomePreferences(saved: sections) }
    private var feeds: DiscoveryFeeds { DiscoveryFeeds(saved: savedFeeds) }
    private var pinnedFeeds: [DiscoveryFeed] { preferences.feeds.compactMap { feeds[$0] } }
    private var hasRecentReading: Bool {
        !HomeRecentReading.records(reading: reading, extensions: extensions, preferences: anime, limit: 1).isEmpty
    }
    private var columnCount: Int {
        textSize.isAccessibilitySize || PhoneDesign.isOn ? 1 : (HomeColumns(rawValue: columns) ?? .automatic).count(width: Double(visuals.width))
    }
    private var fill: Color {
        guard takesColor, let color = accent ?? PosterAccent(hex: remembered) else { return Theme.background }
        return color.pageTint(dark: scheme == .dark).color
    }
    var body: some View {
        let preferences = self.preferences, fill = self.fill
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HomeSpotlight(viewport: viewport, preferences: preferences, fill: fill, accent: $accent, passed: $passed, hasPicture: $hasPicture)
                page(preferences)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.background { fill.ignoresSafeArea() }
            .overlay(alignment: .top) { header(preferences, fill) }
            .navigationTitle("Home").navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                Task { await anime.refreshLibraryIfNeeded() }
            }
            .onChange(of: scenePhase) { previous, current in
                if current == .active && previous != .active {
                    homeVisitID += 1
                    Task { await extensions.checkForUpdates() }
                }
            }
            .task {
                async let records: Void = reading.load()
                async let links: Void = sourceLinks.load()
                async let covers: Void = LinkedSeriesRecords.shared.load()
                _ = await (records, links, covers)
                // Look for newer versions of installed sources on launch.
                await extensions.checkForUpdates()
            }
            .task(id: "\(preferences.visible)-\(anime.includeAdult)-\(communitySource)", priority: .utility) {
                async let headlines: Void = warmHeadlines()
                async let community: Void = warmCommunity()
                _ = await (headlines, community)
            }
            .task(id: "\(books.connected)-\(books.connectionID)-\(books.revision)") { if books.connected { await books.loadLibrary(state: nil) } }
            .refreshable { await refresh() }
            .appSettingsSheet(isPresented: $settings)
            .sheet(isPresented: $editing) {
                AppNavigationStack { HomeCustomizationView { editing = false } }.presentationDragIndicator(.visible).presentationCornerRadius(32)
            }
            .sheet(isPresented: $pickingWidgets) { AppNavigationStack { HomeWidgetGallery() } }
            .sheet(item: $configuring) { slot in
                AppNavigationStack {
                    HomeWidgetSettingsView(slot: slot).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { configuring = nil } } }
                }
            }
            .accessibilityIdentifier("home-dashboard")
    }

    // MARK: The page

    private func page(_ preferences: HomePreferences) -> some View {
        // Read once for the whole page, not once per widget.
        let feeds = self.feeds
        let slots = preferences.pageSlots(feeds: Set(feeds.items.map(\.id)))
        let shown = slots.filter { slot in slot.section.map(shouldDisplay) ?? true }
        let rows = HomeRow.pack(shown, columns: columnCount) { slot in
            let feed = slot.feedID.flatMap { feeds[$0] }
            return preferences.isHalf(slot, feedIsCompact: feed?.style == .compact || feed?.style == .featured)
        }
        return LazyVStack(alignment: .leading, spacing: Spotlight.gap) {
            HomeExtensionUpdatesBanner()
            ForEach(rows) { row in line(row, feeds: feeds) }.transition(AppMotion.replacement(reduceMotion))
            if slots.isEmpty && preferences.pictures.isEmpty { emptyLayout }
            else {
                SpotlightFootButton(title: "Edit Home", symbol: "pencil") { editing = true }
                    .accessibilityIdentifier("home-edit")
            }
        }.padding(.horizontal, HomeView.margin).padding(.top, 26).padding(.bottom, 32)
            .frame(maxWidth: HomeView.maximumWidth, alignment: .leading).frame(maxWidth: .infinity)
    }
    @ViewBuilder private func line(_ row: HomeRow, feeds: DiscoveryFeeds) -> some View {
        if row.slots.count > 1 {
            let half = max(0, (visuals.width - Self.gutter) / 2)
            HStack(alignment: .top, spacing: Self.gutter) {
                ForEach(row.slots) { slot in widget(slot, feeds: feeds).frame(width: half, alignment: .topLeading) }
            }.environment(\.homeVisuals, visuals.fitting(half))
        } else if let slot = row.slots.first {
            widget(slot, feeds: feeds)
                // A shelf slides in from the screen's edge while the page fills it.
                .environment(\.homeShelfInset, visuals.width + HomeView.margin * 2 >= HomeView.maximumWidth ? 0 : HomeView.margin)
        }
    }
    @ViewBuilder private func widget(_ slot: HomeSlot, feeds: DiscoveryFeeds) -> some View {
        HomeWidgetFrame(slot: slot, saved: $sections, edit: { editing = true }, configure: { configuring = slot }) {
            switch slot {
            case .section(let section):
                HomeWidgetContent(section: section, saved: $sections, refreshID: newsRefreshID, activationID: homeVisitID)
            case .feed(let id):
                if let feed = feeds[id] { DiscoveryFeedSection(feed: feed, inset: 0, hostMenu: true) }
            }
        }.id(slot)
    }
    private var emptyLayout: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.stack.badge.plus").font(.largeTitle).foregroundStyle(Theme.accent)
            Text("A fresh start.").wideText(21)
            Text("Add only what you want on Home.").font(.subheadline).foregroundStyle(.secondary)
            Button { editing = true } label: { SpotlightPill(title: "Add widgets", symbol: "plus").frame(maxWidth: 240) }
                .buttonStyle(.plain).accessibilityIdentifier("home-empty-add")
        }.frame(maxWidth: .infinity).padding(.vertical, 44)
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-empty-layout")
    }
    private func shouldDisplay(_ section: HomeSection) -> Bool {
        if section == .welcome { return !anime.restoring && !books.restoring && !reading.loading && !anime.isSignedIn && !books.connected && !hasRecentReading }
        if section == .syncStatus { return (anime.loadingLibrary && anime.entries.isEmpty) || (books.loadingLibrary && books.library.isEmpty) || anime.libraryError != nil || books.libraryError != nil || reading.error != nil }
        return true
    }
    private static let gutter: CGFloat = 18

    // MARK: The header

    private func header(_ preferences: HomePreferences, _ fill: Color) -> some View {
        SpotlightHeader(onPicture: hasPicture && !passed, fill: fill, refreshing: refreshing) {
            if preferences.visible.contains(.greeting) {
                TimelineView(.everyMinute) { timeline in
                    SpotlightHeaderTitle(title: HomeGreeting.greeting(at: timeline.date), detail: timeline.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                }.accessibilityElement(children: .combine).accessibilityIdentifier("home-greeting")
            } else { SpotlightHeaderTitle(title: "Home") }
        } actions: {
            Button { navigator?.open(ExploreSearchRoute(scope: .catalogs)) } label: { SpotlightHeaderIcon(symbol: "magnifyingglass") }
                .buttonStyle(.plain).accessibilityLabel("Search").accessibilityIdentifier("home-toolbar-search")
            Button { editing = true } label: { SpotlightHeaderIcon(symbol: "slider.horizontal.3") }
                .buttonStyle(.plain).accessibilityLabel("Edit Home").accessibilityIdentifier("home-customize")
            Menu {
                Button("Add widgets", systemImage: "plus.square.on.square") { pickingWidgets = true }.accessibilityIdentifier("home-actions-gallery")
                Button("Reading history", systemImage: "clock.arrow.circlepath") { navigation.openReadingHistory() }
                    .accessibilityIdentifier("home-reading-history")
                if !viewport.isWide {
                    LookMenu(title: "Manga on the picture", symbol: "book.closed", looks: HomePictureLook.allCases, name: \.title,
                             selection: Binding(get: { HomePictureLook(saved: pictureLook) }, set: { pictureLook = $0.rawValue }), identifier: "home-picture-look")
                }
                Button("Settings", systemImage: "gearshape") { settings = true }
            } label: { SpotlightHeaderIcon(symbol: "ellipsis") }.menuStyle(.button).buttonStyle(.plain)
                .accessibilityLabel("Home actions").accessibilityIdentifier("home-actions")
        }
    }

    // MARK: Loading

    private func refresh() async {
        withAnimation { refreshing = true }
        newsRefreshID += 1
        async let shows: Void = refreshAnime()
        async let titles: Void = refreshBooks()
        async let week: Void = refreshWeek()
        async let pinned: Void = DiscoveryFeedLoader.shared.refresh(pinnedFeeds, api: books.api, contentFilter: anime.mangaBakaContent)
        _ = await (shows, titles, week, pinned)
        withAnimation { refreshing = false }
    }
    private func warmHeadlines() async {
        guard preferences.visible.contains(.news) else { return }
        _ = try? await anime.news.snapshot()
    }
    private func warmCommunity() async {
        guard preferences.visible.contains(.community), CommunityDestination(preference: communitySource) == .aniList else { return }
        guard let lineup = try? await anime.homeCatalog.season(.current(), includeAdult: anime.includeAdult), !Task.isCancelled else { return }
        _ = try? await anime.homeCommunity.feed(mediaIDs: lineup.value.filter { anime.isVisible($0) }.map(\.id), includeAdult: anime.includeAdult)
    }
    private func refreshAnime() async { if anime.isSignedIn { await anime.reloadLibrary() } }
    private func refreshWeek() async {
        guard anime.isSignedIn, (preferences.visible.contains(.weekly) || preferences.visible.contains(.today)) else { return }
        async let original: Void = weeklySchedule.load(in: ScheduleWeek(containing: ScheduleClock.now, firstWeekday: 1).window, using: anime.aniList, refresh: true)
        async let dubbed: Void = dubs.load(using: anime.dubs, refresh: true)
        _ = await (original, dubbed)
    }
    private func refreshBooks() async { if books.connected { await books.loadLibrary(state: nil, refresh: true) } }
}
