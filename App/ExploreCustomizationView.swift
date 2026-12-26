import SwiftUI
import UIKit
import AnimeCore

struct ExploreCustomizationView: View {
    let surface: ExploreSurface
    @AppStorage private var saved: String
    @State private var confirmReset = false
    @State private var pickingWidgets = false
    @State private var customizingShortcuts = false
    @Environment(\.stackNavigator) private var navigator
    init(surface: ExploreSurface) {
        self.surface = surface; _saved = AppStorage(wrappedValue: "", surface.storageKey)
    }
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @State private var pickingFeeds = false
    @AppStorage(HomePageColor.storageKey) private var takesColor = true
    private var preferences: ExplorePreferences { ExplorePreferences(surface: surface, saved: saved) }
    private var widgetOptions: Binding<String> {
        Binding(get: { preferences.widgetOptions.saved }, set: { json in update { $0.widgetOptions = HomePreferences(saved: json) } })
    }
    /// Rows to list: every catalog row and widget, and feeds that still exist.
    /// The picture has its own place, always on top.
    private var rows: [ExploreRow] {
        let feeds = DiscoveryFeeds(saved: savedFeeds)
        return preferences.order.filter { row in row.feedID.map { !surface.feedsInForYou && feeds[$0] != nil } ?? !(surface.offersPicture && row == .catalog(.spotlight)) }
    }
    var body: some View {
        List {
            if surface.offersPicture {
                Section {
                    Toggle("Picture on top", isOn: Binding(get: { preferences.showsPicture }, set: { shown in update { $0.setVisible(.catalog(.spotlight), shown) } }))
                        .accessibilityIdentifier("explore-visible-catalog.spotlight")
                    Toggle("Color the page from the picture", isOn: $takesColor).accessibilityIdentifier("explore-page-color")
                } footer: { Text("The color choice is shared with Home.") }
            }
            Section {
                // List edit mode disables NavigationLink rows. Keep the reorder
                // handles active and push destinations with explicit buttons.
                Button { pickingWidgets = true } label: {
                    HStack {
                        Label("Add a Home widget", systemImage: "plus.circle.fill")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }.foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("explore-add-widgets")
                    .accessibilityHint("Open the Home widget picker")
            } footer: {
                Text("Add any Home widget here. Explore keeps its own order, visibility, layouts and preview sizes."
                     + (surface.feedsInForYou ? " Your feeds are inside For you: hold one to edit, copy or hide it." : ""))
            }
            if surface.acceptsFeeds {
                Section {
                    Button { pickingFeeds = true } label: {
                        HStack {
                            Label("Add a discovery feed", systemImage: "rectangle.stack.badge.plus")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }.foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("explore-add-feeds")
                } footer: { Text(surface.feedsInForYou ? "Choose which feeds are inside For you." : "Pinned feeds sit among your rows. Turning one off here unpins it from Explore.") }
            }
            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        if let id = row.feedID, let feed = DiscoveryFeeds(saved: savedFeeds)[id] {
                            Toggle(isOn: Binding(get: { true }, set: { if !$0 { DiscoveryFeedPins.setExplore(id, false) } })) {
                                HStack(spacing: 10) {
                                    DiscoveryFeedIcon(feed: feed, size: 26)
                                    Text(feed.name).font(.subheadline.weight(.semibold))
                                }
                            }.accessibilityIdentifier("explore-visible-" + row.id)
                            DiscoveryFeedStylePicker(feed: feed)
                        } else {
                            Toggle(isOn: Binding(get: { !preferences.hidden.contains(row) }, set: { shown in update { $0.setVisible(row, shown) } })) {
                                Text(surface.title(row)).font(.subheadline.weight(.semibold))
                            }.accessibilityIdentifier("explore-visible-" + row.id)
                        }
                        if case .catalog(let catalog) = row, catalog.supportsCardSize {
                            Picker("Card size", selection: Binding(get: { preferences.cardSize(for: catalog) }, set: { size in update { $0.setCardSize(size, for: catalog) } })) {
                                ForEach(ExploreCollectionSize.allCases) { size in Text(size.title).tag(size) }
                            }.pickerStyle(.segmented).accessibilityIdentifier("explore-card-size-" + catalog.rawValue)
                        }
                        if case .widget(let section) = row {
                            Text(section.detail).font(.caption).foregroundStyle(.secondary)
                            if section == .featureLinks {
                                Button("Customize shortcuts") { customizingShortcuts = true }.font(.caption)
                                    .frame(minHeight: 44).accessibilityIdentifier("explore-widget-shortcuts")
                            }
                            if !section.styles.isEmpty || section.supportsLayout || section.supportsItemLimit {
                                Button("Style and size") { navigator?.open { [surface] in ExploreWidgetOptionsPage(surface: surface, section: section) } }.font(.caption)
                                    .frame(minHeight: 44).accessibilityIdentifier("explore-widget-options-" + section.rawValue)
                            }
                        }
                    }.padding(.vertical, 4)
                        // Two buttons share the row; each must act alone.
                        .buttonStyle(.borderless)
                        .accessibilityAction(named: "Move up") { update { $0.move(row, by: -1) } }
                        .accessibilityAction(named: "Move down") { update { $0.move(row, by: 1) } }
                }.onMove { offsets, destination in
                    // The list leaves out deleted feeds; map back to the saved order.
                    let shown = rows, order = preferences.order
                    let from = IndexSet(offsets.compactMap { order.firstIndex(of: shown[$0]) })
                    let to = destination < shown.count ? (order.firstIndex(of: shown[destination]) ?? order.count) : order.count
                    update { $0.move(fromOffsets: from, toOffset: to) }
                }
            } header: { Text("Rows & widgets") }
            footer: { Text("Drag the handles to rearrange catalog rows and widgets together. Changes save immediately for this Explore layout.") }
            Section {
                Button("Show all rows") { update { $0.setAllVisible(true) } }
                Button("Hide all rows") { update { $0.setAllVisible(false) } }
                Button("Restore Explore layout") { confirmReset = true }
            }
        }.environment(\.editMode, .constant(.active))
            .navigationTitle("Customize Explore").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $pickingWidgets) {
                ExploreWidgetPicker(surface: surface).environment(\.editMode, .constant(.inactive))
            }
            .navigationDestination(isPresented: $pickingFeeds) {
                DiscoveryFeedPinPicker(place: .explore).environment(\.editMode, .constant(.inactive))
            }
            .navigationDestination(isPresented: $customizingShortcuts) {
                HomeShortcutCustomizationView(saved: widgetOptions)
            }
            .confirmationDialog("Restore this Explore layout?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Restore layout") { saved = ExplorePreferences(surface: surface).saved }
            } message: { Text("This restores the default order, visibility and widget sizes for this Explore layout.") }
    }
    private func update(_ change: (inout ExplorePreferences) -> Void) { var value = preferences; change(&value); saved = value.saved }
}

/// One widget's look on this Explore layout, separate from Home's.
private struct ExploreWidgetOptionsPage: View {
    let surface: ExploreSurface
    let section: HomeSection
    @AppStorage private var saved: String
    init(surface: ExploreSurface, section: HomeSection) {
        self.surface = surface; self.section = section; _saved = AppStorage(wrappedValue: "", surface.storageKey)
    }
    var body: some View {
        let options = ExplorePreferences(surface: surface, saved: saved).widgetOptions.saved
        Form {
            Section { HomeWidgetLivePreview(slot: .section(section), saved: options).listRowBackground(Theme.background) }
            HomeWidgetOptions(slot: .section(section), saved: Binding(get: { options }, set: { json in
                var value = ExplorePreferences(surface: surface, saved: saved)
                value.widgetOptions = HomePreferences(saved: json); saved = value.saved
            }), offersWidth: false)
        }.navigationTitle(section.title).navigationBarTitleDisplayMode(.inline)
    }
}

private struct ExploreWidgetPicker: View {
    let surface: ExploreSurface
    @AppStorage private var saved: String
    @AppStorage(HomePreferences.storageKey) private var home = ""
    @State private var query = ""
    init(surface: ExploreSurface) { self.surface = surface; _saved = AppStorage(wrappedValue: "", surface.storageKey) }
    private var preferences: ExplorePreferences { ExplorePreferences(surface: surface, saved: saved) }
    private var matches: [HomeSection] { HomeSection.allCases.filter { query.isEmpty || ($0.title + " " + $0.detail).localizedCaseInsensitiveContains(query) } }
    var body: some View {
        List {
            Section {
                Text("Choose a widget, then go back to drag it into place among your Explore rows.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(matches) { section in
                HStack(spacing: 12) {
                    Image(systemName: section.symbol).font(.title3).foregroundStyle(Theme.accent).frame(width: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(section.title).font(.subheadline.weight(.semibold))
                        Text(section.detail).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if preferences.visible.contains(.widget(section)) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).frame(width: 44).accessibilityLabel("Already on Explore")
                    } else {
                        Button {
                            var value = preferences; value.addWidget(section, copying: HomePreferences(saved: home)); saved = value.saved
                        } label: { Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44, height: 44) }
                            .buttonStyle(.borderless).accessibilityLabel("Add \(section.title) to Explore").accessibilityIdentifier("explore-add-" + section.rawValue)
                    }
                }.padding(.vertical, 6)
            }
            if matches.isEmpty { Text("No widgets match your search.").foregroundStyle(.secondary) }
        }.navigationTitle("Add widgets").navigationBarTitleDisplayMode(.inline).searchable(text: $query, prompt: "Find a Home widget")
    }
}

/// Catalog rows, Home widgets and pinned feeds in the one saved order of a page.
/// On the anime and the manga page the picture stands above them, and lists next
/// to each other share one place; the other two designs show every row by itself.
struct ExploreRows<Controls: View, Content: View>: View {
    let surface: ExploreSurface
    @AppStorage private var saved: String
    @Environment(\.exploreWidgetActivation) private var activationID
    let refreshID: Int
    let widgetInset: CGFloat
    /// Rows with nothing to show right now: they take no space.
    let unavailable: Set<ExploreCatalogRow>
    let controls: () -> Controls
    let content: ([ExploreCatalogRow]) -> Content
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @State private var editor: DiscoveryFeedEditorRequest?
    @State private var width: CGFloat = 0
    /// `controls` stand right under the picture, after a season countdown that is one line there.
    init(surface: ExploreSurface, refreshID: Int, widgetInset: CGFloat = 0, unavailable: Set<ExploreCatalogRow> = [],
         @ViewBuilder controls: @escaping () -> Controls, @ViewBuilder content: @escaping ([ExploreCatalogRow]) -> Content) {
        self.surface = surface; self.refreshID = refreshID; self.widgetInset = widgetInset; self.unavailable = unavailable
        self.controls = controls; self.content = content
        _saved = AppStorage(wrappedValue: "", surface.storageKey)
    }
    private var preferences: ExplorePreferences { ExplorePreferences(surface: surface, saved: saved) }
    private var widgetOptions: Binding<String> {
        Binding(get: { preferences.widgetOptions.saved }, set: { json in update { $0.widgetOptions = HomePreferences(saved: json) } })
    }
    /// Feeds with a row of their own.
    private func known(_ feeds: DiscoveryFeeds) -> Set<UUID> { surface.feedsInForYou ? [] : Set(feeds.items.map(\.id)) }
    private func blocks(_ preferences: ExplorePreferences, _ feeds: DiscoveryFeeds) -> [ExploreBlock] {
        let known = self.known(feeds)
        let blocks = surface.groupsLists ? preferences.blocks(feeds: known) : preferences.visible(feeds: known).filter { !(surface.offersPicture && $0 == .catalog(.spotlight)) }.map { ExploreBlock([$0]) }
        return unavailable.isEmpty ? blocks : blocks.filter { !$0.rows.allSatisfy { row in if case .catalog(let value) = row { return unavailable.contains(value) }; return false } }
    }
    var body: some View {
        let feeds = DiscoveryFeeds(saved: savedFeeds), preferences = self.preferences
        let blocks = self.blocks(preferences, feeds)
        let leads = blocks.first?.rows == [.widget(.seasonCountdown)] && preferences.widgetOptions.layout(for: .seasonCountdown) == .compact
        LazyVStack(alignment: .leading, spacing: surface.hasPicture || surface.isPhone ? Spotlight.gap : 26) {
            if surface.hasPicture {
                VStack(alignment: .leading, spacing: 22) {
                    if leads, let block = blocks.first { row(block, feeds: feeds, preferences: preferences, blocks: blocks) }
                    controls()
                }
            }
            ForEach(leads ? Array(blocks.dropFirst()) : blocks) { block in row(block, feeds: feeds, preferences: preferences, blocks: blocks) }
            if preferences.visible.isEmpty {
                ContentUnavailableView("Make Explore yours", systemImage: "rectangle.stack.badge.plus",
                    description: Text("Use Customize Explore to show catalog rows or add Home widgets."))
                    .accessibilityIdentifier("explore-empty-layout")
            }
        }.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .discoveryFeedEditor($editor)
    }
    private func row(_ block: ExploreBlock, feeds: DiscoveryFeeds, preferences: ExplorePreferences, blocks: [ExploreBlock]) -> some View {
        let feedID = block.rows.first?.feedID
        return blockContent(block, feeds: feeds, preferences: preferences).contextMenu {
            if let feedID, let feed = feeds[feedID] {
                DiscoveryFeedMenu(feed: feed) { editor = .edit(feed) }
                Divider()
            }
            ForEach(block.rows) { row in
                if case .catalog(let catalog) = row, catalog.supportsCardSize {
                    Picker(surface.hasPicture ? "Size" : "Card size", selection: Binding(get: { preferences.cardSize(for: catalog) }, set: { size in update { $0.setCardSize(size, for: catalog) } })) {
                        ForEach(ExploreCollectionSize.allCases) { size in Text(size.title).tag(size) }
                    }
                }
            }
            Button("Move up", systemImage: "arrow.up") { move(block, by: -1) }.disabled(blocks.first == block)
            Button("Move down", systemImage: "arrow.down") { move(block, by: 1) }.disabled(blocks.last == block)
            if let feedID {
                // A feed is unpinned from every Explore layout at once.
                Button("Unpin feed", systemImage: "pin.slash") { DiscoveryFeedPins.setExplore(feedID, false) }
            } else if block.rows.count > 1 {
                Menu("Hide", systemImage: "eye.slash") {
                    ForEach(block.rows) { row in Button(surface.title(row)) { update { $0.setVisible(row, false) } } }
                }
            } else {
                Button("Hide row", systemImage: "eye.slash") { update { value in block.rows.forEach { value.setVisible($0, false) } } }
            }
        }.accessibilityIdentifier(ifPresent: feedID == nil ? "explore-row-" + block.id : nil)
    }
    @ViewBuilder private func blockContent(_ block: ExploreBlock, feeds: DiscoveryFeeds, preferences: ExplorePreferences) -> some View {
        switch block.rows.first {
        case .catalog(let first)?:
            content(block.rows.compactMap { if case .catalog(let row) = $0 { return row }; return nil })
                .environment(\.exploreCollectionSize, preferences.cardSize(for: first))
        case .widget(let section)?:
            HomeWidgetContent(section: section, saved: widgetOptions, refreshID: refreshID, activationID: activationID)
                // Widgets fit the width they get; artwork keeps Explore's own size.
                .environment(\.homeVisuals, HomeVisualMetrics(availableWidth: max(0, width - widgetInset * 2)))
                .environment(\.homeShelfInset, widgetInset)
                .padding(.horizontal, widgetInset)
        case .feed(let id)?:
            if let feed = feeds[id] { DiscoveryFeedSection(feed: feed, inset: widgetInset, hostMenu: true) }
        case nil: EmptyView()
        }
    }
    private func move(_ block: ExploreBlock, by offset: Int) {
        let known = self.known(DiscoveryFeeds(saved: savedFeeds)), paged = surface.groupsLists
        update { value in
            if paged { value.move(block, by: offset, feeds: known) } else if let row = block.rows.first { value.move(row, by: offset) }
        }
    }
    private func update(_ change: (inout ExplorePreferences) -> Void) { var value = preferences; change(&value); saved = value.saved }
}
extension ExploreRows where Controls == EmptyView {
    init(surface: ExploreSurface, refreshID: Int, widgetInset: CGFloat = 0, @ViewBuilder content: @escaping ([ExploreCatalogRow]) -> Content) {
        self.init(surface: surface, refreshID: refreshID, widgetInset: widgetInset, controls: { EmptyView() }, content: content)
    }
}

private struct ExploreWidgetActivationKey: EnvironmentKey { static let defaultValue = 0 }
private struct ExploreCollectionSizeKey: EnvironmentKey { static let defaultValue = ExploreCollectionSize.small }
extension EnvironmentValues {
    var exploreCollectionSize: ExploreCollectionSize {
        get { self[ExploreCollectionSizeKey.self] }
        set { self[ExploreCollectionSizeKey.self] = newValue }
    }
}
extension EnvironmentValues {
    var exploreWidgetActivation: Int { get { self[ExploreWidgetActivationKey.self] } set { self[ExploreWidgetActivationKey.self] = newValue } }
}

/// Shared stores are loaded once per Explore page, even when several widgets use them.
struct ExploreWidgetSupport: ViewModifier {
    let surface: ExploreSurface
    let refreshID: Int
    @AppStorage private var saved: String
    @AppStorage(HomeArtworkSize.storageKey) private var artworkSize = HomeArtworkSize.large.rawValue
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var week: WeeklyScheduleStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @Environment(\.scenePhase) private var scene
    @State private var width: CGFloat = 380
    @State private var activation = 0
    @State private var appeared = false
    init(surface: ExploreSurface, refreshID: Int) { self.surface = surface; self.refreshID = refreshID; _saved = AppStorage(wrappedValue: "", surface.storageKey) }
    private var hasWidgets: Bool { ExplorePreferences(surface: surface, saved: saved).hasWidgets }
    func body(content: Content) -> some View {
        content.environment(\.homeVisuals, HomeVisualMetrics(isPad: !PhoneDesign.isOn,
                    availableWidth: max(0, min(width, 1180) - 40), artworkSize: HomeArtworkSize(rawValue: artworkSize) ?? .large))
            .environment(\.exploreWidgetActivation, activation)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onAppear { if appeared { activation += 1 }; appeared = true }
            .onChange(of: scene) { previous, current in if current == .active && previous != .active { activation += 1 } }
            .task(id: "\(hasWidgets)-\(books.connected)-\(books.connectionID)-\(books.revision)") {
                guard hasWidgets else { return }
                await reading.load(); await links.load()
                if !reading.state.records.isEmpty { await extensions.load() }
                if books.connected { await books.loadLibrary(state: nil) }
                await anime.refreshLibraryIfNeeded()
            }
            .task(id: refreshID) {
                guard hasWidgets, refreshID > 0 else { return }
                async let shows: Void = refreshAnime()
                async let titles: Void = refreshBooks()
                async let releases: Void = refreshWeek()
                _ = await (shows, titles, releases)
            }
    }
    private func refreshAnime() async { if anime.isSignedIn { await anime.reloadLibrary() } }
    private func refreshBooks() async { if books.connected { await books.loadLibrary(state: nil, refresh: true) } }
    private func refreshWeek() async {
        let rows = ExplorePreferences(surface: surface, saved: saved).visible
        guard anime.isSignedIn, rows.contains(.widget(.weekly)) || rows.contains(.widget(.today)) else { return }
        async let original: Void = week.load(in: ScheduleWeek(containing: ScheduleClock.now, firstWeekday: 1).window, using: anime.aniList, refresh: true)
        async let dubbed: Void = dubs.load(using: anime.dubs, refresh: true)
        _ = await (original, dubbed)
    }
}
