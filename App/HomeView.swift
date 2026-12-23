import SwiftUI
import UIKit
import AnimeCore

struct HomeView: View {
    @AppStorage(HomeArtworkSize.storageKey) private var artworkSize = HomeArtworkSize.large.rawValue
    static let maximumWidth: CGFloat = 1180
    static let margin: CGFloat = 20
    var body: some View {
        GeometryReader { geometry in
            HomeDashboardView()
                .environment(\.homeVisuals, HomeVisualMetrics(isPad: UIDevice.current.userInterfaceIdiom == .pad,
                    availableWidth: max(0, min(geometry.size.width, Self.maximumWidth) - Self.margin * 2),
                    artworkSize: HomeArtworkSize(rawValue: artworkSize) ?? .large))
        }
    }
}

private struct HomeDashboardView: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var sourceLinks: MangaSourceLinkStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var weeklySchedule: WeeklyScheduleStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage(HomeColumns.storageKey) private var columns = HomeColumns.automatic.rawValue
    @AppStorage(HomeHeaderBackdrop.storageKey) private var headerColor = true
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(HomePreferences.storageKey) private var sections = ""
    @AppStorage(HomeArtworkSize.storageKey) private var artworkSize = HomeArtworkSize.large.rawValue
    @EnvironmentObject private var contentPreferences: AppStore
    private var matureSources: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    @AppStorage(CommunityDestination.storageKey) private var communitySource = CommunityDestination.aniList.rawValue
    @State private var customize = false
    @State private var searchPassed = false
    @State private var configuring: HomeSlot?
    @State private var confirmReset = false
    @State private var pickingWidgets = false
    @State private var editing = false
    @State private var dragging: HomeSlot?
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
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
        textSize.isAccessibilitySize || UIDevice.current.userInterfaceIdiom != .pad ? 1 : (HomeColumns(rawValue: columns) ?? .automatic).count(width: Double(visuals.width))
    }
    var body: some View {
        ScrollView {
            dashboard
        }.background { editing ? AnyView(HomeEditCanvas()) : AnyView(Theme.background) }
            .safeAreaInset(edge: .top, spacing: 0) { if editing { editorBar } }
            .navigationTitle(editing ? "Edit Home" : "Home").navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onDrop(of: [HomeWidgetDrag.type], delegate: HomeWidgetDropDelegate(target: nil, saved: $sections, dragging: $dragging, enabled: editing))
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
                _ = await (records, links)
                // Look for newer versions of installed sources on launch.
                await extensions.checkForUpdates()
            }
            .task(id: "\(preferences.visible)-\(anime.includeAdult)-\(communitySource)", priority: .utility) {
                async let headlines: Void = warmHeadlines()
                async let community: Void = warmCommunity()
                _ = await (headlines, community)
            }
            .task(id: "\(books.connected)-\(books.connectionID)-\(books.revision)") { if books.connected { await books.loadLibrary(state: nil) } }
            .refreshable {
                newsRefreshID += 1
                async let shows: Void = refreshAnime()
                async let titles: Void = refreshBooks()
                async let week: Void = refreshWeek()
                async let pinned: Void = DiscoveryFeedLoader.shared.refresh(pinnedFeeds, api: books.api, contentFilter: contentPreferences.mangaBakaContent)
                _ = await (shows, titles, week, pinned)
            }
            .appSettingsSheet(isPresented: $settings)
            .sheet(isPresented: $customize) {
                AppNavigationStack {
                    HomeCustomizationView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customize = false } } }
                }
            }
            .sheet(isPresented: $pickingWidgets) { AppNavigationStack { HomeWidgetGallery() } }
            .sheet(item: $configuring) { slot in
                AppNavigationStack {
                    HomeWidgetSettingsView(slot: slot).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { configuring = nil } } }
                }
            }
            .confirmationDialog("Restore the default Home layout?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Restore layout") { withAnimation(AppMotion.content(reduceMotion)) { sections = HomePreferences().saved } }
            } message: { Text("This resets the order, visibility, sizes and styles of every widget and your shortcuts, and unpins feeds from Home. Your library and progress aren't changed.") }
            .accessibilityIdentifier("home-dashboard")
    }
    private var dashboard: some View {
        // Read once for the whole page, not once per widget.
        let feeds = self.feeds, preferences = self.preferences
        let slots = preferences.visibleSlots(feeds: Set(feeds.items.map(\.id)))
        let shown = slots.filter { slot in slot.section.map(shouldDisplay) ?? true }
        let rows = HomeRow.pack(shown, columns: columnCount) { slot in
            let feed = slot.feedID.flatMap { feeds[$0] }
            return preferences.isHalf(slot, feedIsCompact: feed?.style == .compact || feed?.style == .featured)
        }
        return LazyVStack(alignment: .leading, spacing: editing ? 14 : 22) {
            if !editing { HomeExtensionUpdatesBanner() }
            ForEach(rows) { row in line(row, feeds: feeds) }.transition(AppMotion.replacement(reduceMotion))
            if slots.isEmpty { emptyLayout }
        }.padding(HomeView.margin).padding(.top, -8).padding(.bottom, 20)
            .frame(maxWidth: HomeView.maximumWidth, alignment: .leading).frame(maxWidth: .infinity)
            .background(alignment: .top) { if headerColor && !editing { HomeHeaderBackdrop() } }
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
                .environment(\.homeShelfInset, editing || visuals.width + HomeView.margin * 2 >= HomeView.maximumWidth ? 0 : HomeView.margin)
                .padding(.bottom, slot == .section(.greeting) && !editing ? -10 : 0)
        }
    }
    private var emptyLayout: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.stack.badge.plus").font(.largeTitle).foregroundStyle(Theme.accent)
            Text("A fresh start.").font(.headline)
            Text("Add only what you want on Home.").font(.subheadline).foregroundStyle(.secondary)
            Button("Add widgets", systemImage: "plus") { editing = true; pickingWidgets = true }
                .buttonStyle(.borderedProminent).accessibilityIdentifier("home-empty-add")
        }.frame(maxWidth: .infinity).padding(.vertical, 44)
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-empty-layout")
    }
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { AccountSwitcherButton() }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if editing {
                Button("Done") { setEditing(false) }.fontWeight(.semibold)
                    .accessibilityLabel("Finish editing Home").accessibilityIdentifier("home-finish-editing")
            } else {
                // Search stays one tap away once its bar has scrolled off, or is hidden.
                if searchPassed || !preferences.visible.contains(.search) {
                    Button { navigator?.open(ExploreSearchRoute(scope: .all)) } label: { Image(systemName: "magnifyingglass").font(visuals.toolbarIconFont) }
                        .accessibilityLabel("Search").accessibilityIdentifier("home-toolbar-search")
                }
                Button { setEditing(true) } label: { Image(systemName: "slider.horizontal.3").font(visuals.toolbarIconFont) }
                    .accessibilityLabel("Customize Home").accessibilityIdentifier("home-customize")
                Menu {
                    Button("Add widgets", systemImage: "plus.square.on.square") { pickingWidgets = true }.accessibilityIdentifier("home-actions-gallery")
                    Button("Reading history", systemImage: "clock.arrow.circlepath") { navigation.openReadingHistory() }
                        .accessibilityIdentifier("home-reading-history")
                    Button("Settings", systemImage: "gearshape") { settings = true }
                } label: { Image(systemName: "ellipsis").font(visuals.toolbarIconFont) }
                    .accessibilityLabel("Home actions").accessibilityIdentifier("home-actions")
            }
        }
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
    private func shouldDisplay(_ section: HomeSection) -> Bool {
        if editing { return true }
        if section == .welcome { return !anime.restoring && !books.restoring && !reading.loading && !anime.isSignedIn && !books.connected && !hasRecentReading }
        if section == .syncStatus { return (anime.loadingLibrary && anime.entries.isEmpty) || (books.loadingLibrary && books.library.isEmpty) || anime.libraryError != nil || books.libraryError != nil || reading.error != nil }
        return true
    }
    private static let gutter: CGFloat = 18
    private func setEditing(_ on: Bool) { withAnimation(AppMotion.content(reduceMotion)) { editing = on; dragging = nil } }
    @ViewBuilder private func widget(_ slot: HomeSlot, feeds: DiscoveryFeeds) -> some View {
        HomeWidgetFrame(slot: slot, saved: $sections, editing: editing, dragging: $dragging, edit: { setEditing(true) }, configure: { configuring = slot }) {
            switch slot {
            case .section(let section):
                HomeWidgetContent(section: section, saved: $sections, editing: editing, refreshID: newsRefreshID, activationID: homeVisitID)
                    .modifier(HomeSearchTracker(enabled: section == .search, passed: $searchPassed))
            case .feed(let id):
                if let feed = feeds[id] { DiscoveryFeedSection(feed: feed, inset: 0, hostMenu: true) }
            }
        }.id(slot)
    }
    /// Pinned under the bar while editing, so its actions never scroll away.
    private var editorBar: some View {
        HStack(spacing: 8) {
            Button { pickingWidgets = true } label: { editorLabel("Add", "plus") }.accessibilityLabel("Add widgets").accessibilityIdentifier("home-add-widgets")
            Button { customize = true } label: { editorLabel("Arrange", "list.bullet") }.accessibilityLabel("Manage widgets").accessibilityIdentifier("home-manage-widgets")
            Menu {
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Picker("Columns", selection: $columns) { ForEach(HomeColumns.allCases) { Text($0.title).tag($0.rawValue) } }
                    Picker("Artwork size", selection: $artworkSize) { ForEach(HomeArtworkSize.allCases) { size in Text(size.title).tag(size.rawValue) } }
                }
                Toggle("Header color from artwork", isOn: $headerColor)
                Divider()
                Button("Restore default layout", systemImage: "arrow.counterclockwise") { confirmReset = true }
            } label: { editorLabel("Options", "ellipsis") }.accessibilityIdentifier("home-artwork-size-menu")
            Spacer(minLength: 0)
        }.buttonStyle(.plain).padding(.horizontal, HomeView.margin).padding(.vertical, 8).frame(maxWidth: HomeView.maximumWidth).frame(maxWidth: .infinity)
            .background(.bar).overlay(alignment: .bottom) { Divider() }
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-editor")
    }
    private func editorLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(Theme.accent)
            .padding(.horizontal, 13).frame(minHeight: 36).background(Theme.accent.opacity(0.14), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// Notices when Home's search bar has scrolled under the navigation bar.
private struct HomeSearchTracker: ViewModifier {
    let enabled: Bool
    @Binding var passed: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY < 0 } action: { value in
                if passed != value { withAnimation(.easeOut(duration: 0.2)) { passed = value } }
            }
        } else { content }
    }
}

/// Editing has its own surface: a dotted canvas the widgets sit on.
private struct HomeEditCanvas: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 22
            var dots = Path()
            for x in stride(from: step / 2, to: size.width, by: step) {
                for y in stride(from: step / 2, to: size.height, by: step) { dots.addEllipse(in: CGRect(x: x, y: y, width: 2, height: 2)) }
            }
            context.fill(dots, with: .color(.primary.opacity(0.13)))
        }.background(Theme.background).ignoresSafeArea().accessibilityHidden(true)
    }
}
