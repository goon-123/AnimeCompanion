import SwiftUI
import AnimeCore

/// Explore: the anime catalog and the manga catalog, each with its own page.
/// The two share a tab, not identities or tracking credentials.
struct MediaExploreView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var reading: MangaBakaStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @AppStorage("app.mediaSection") private var mode = "anime"
    @AppStorage(ExploreDesign.storageKey) private var designValue = ExploreDesign.classic.rawValue
    @AppStorage(ExplorePageColor.anime) private var animeColor = ""
    @AppStorage(ExplorePageColor.reading) private var readingColor = ""
    @AppStorage(HomePageColor.storageKey) private var takesColor = true
    @AppStorage(SeasonTilesLook.storageKey) private var seasonLook = ""
    @AppStorage(ReadingPageLook.storageKey) private var readingLook = ""
    @State private var visitedCatalogs = Set<String>()
    @State private var animePage = ExplorePageState()
    @State private var readingPage = ExplorePageState()
    @State private var designs = false
    @State private var customizing = false
    @State private var settings = false
    @State private var ratings = false
    @State private var seasons = false
    @State private var filters = false
    @State private var display = false
    private var design: ExploreDesign { ExploreDesign(preference: designValue) }
    private var written: Bool { mode == "written" }
    private var phoneReading: Bool { PhoneDesign.phoneReading(readingLook) }

    var body: some View {
        Group {
            if design == .classic { catalogs }
            else {
                UnifiedExploreView(design: design, designs: $designs).id(design.rawValue)
                    .overlay(alignment: .bottomTrailing) { floatingSearch.padding(.trailing, 18).padding(.bottom, 16) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .task(id: "\(design.rawValue)-\(preferences.mangaBakaContent.saved)", priority: .utility) {
            guard design == .classic else { return }
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            await preferences.readingExplore.load(api: reading.api, contentFilter: preferences.mangaBakaContent)
        }
        .appSettingsSheet(isPresented: $settings)
        .sheet(isPresented: $customizing) {
            AppNavigationStack {
                ExploreCustomizationView(surface: written ? .readingPage : .animePage).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customizing = false } } }
            }
        }
        .sheet(isPresented: $ratings) {
            AppNavigationStack { MangaBakaContentSettingsView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { ratings = false } } } }
        }
        .sheet(isPresented: $designs) {
            AppNavigationStack { ExploreDesignSettingsView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { designs = false } } } }
        }
    }

    /// Once visited, both pages stay as they are, with their place kept.
    private var catalogs: some View {
        let page = written ? readingPage : animePage
        let fill = (written ? phoneReading : PhoneDesign.isOn) && !page.hasPicture ? Theme.background : ExplorePageColor.fill(page.accent, remembered: written ? readingColor : animeColor, takesColor: takesColor, dark: scheme == .dark)
        return GeometryReader { geometry in
            let viewport = SpotlightViewport(geometry)
            ZStack {
                if !written || visitedCatalogs.contains("anime") {
                    ExploreView(viewport: viewport, page: $animePage, showSeasons: $seasons, showDisplay: $display, showDubFilters: $filters) { customizing = true }
                        .opacity(written ? 0 : 1).allowsHitTesting(!written).accessibilityHidden(written)
                        .environment(\.scenePhase, written ? .inactive : scenePhase)
                }
                if written || visitedCatalogs.contains("written") {
                    MangaBakaExploreView(viewport: viewport, page: $readingPage) { customizing = true }
                        .opacity(written ? 1 : 0).allowsHitTesting(written).accessibilityHidden(!written)
                        .environment(\.scenePhase, written ? scenePhase : .inactive)
                }
            }.animation(AppMotion.catalogSwitch(reduceMotion), value: mode)
        }
        .onAppear { visitedCatalogs.insert(mode) }
        .onChange(of: mode) { _, value in visitedCatalogs.insert(value) }
        .overlay(alignment: .top) {
            SpotlightHeader(onPicture: page.hasPicture && !page.passed, fill: fill) {
                if PhoneDesign.isOn { PhoneExploreTabs(written: written, change: switchMedia) } else { ExploreCatalogSwitch(mode: mode, change: switchMedia) }
            } actions: {
                Group {
                    // Each side searches its own catalog first. For anime that is the page with its filters.
                    if !written { NavigationLink(value: DiscoveryRoute.search) { SpotlightHeaderIcon(symbol: "magnifyingglass") } }
                    else { NavigationLink(value: ExploreSearchRoute(scope: .reading)) { SpotlightHeaderIcon(symbol: "magnifyingglass") } }
                }.buttonStyle(.plain).accessibilityLabel("Search").accessibilityIdentifier(written ? "explore-search" : "unified-explore-search")
                options
            }
        }
        .navigationTitle("Explore").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .navigationBar)
    }
    private var options: some View {
        Menu {
            if written {
                NavigationLink(value: MangaBakaBrowseRoute(query: .init())) { Label("Search with filters", systemImage: "line.3.horizontal.decrease") }
                NavigationLink(value: MangaSearchRoute(titles: [])) { Label("Search all sources", systemImage: "sparkle.magnifyingglass") }
                NavigationLink(value: MangaReadingDestination.sources) { Label("Installed sources", systemImage: "puzzlepiece.extension") }
                NavigationLink(value: DiscoveryFeedManagerRoute()) { Label("Discovery feeds", systemImage: "rectangle.stack") }
                NavigationLink(value: MangaBakaStacksRoute()) { Label("MangaBaka Stacks", systemImage: "square.stack.3d.up") }
                Button("Content ratings", systemImage: "checkmark.shield") { ratings = true }
                Menu {
                    Picker("Page style", selection: Binding(get: { phoneReading }, set: { readingLook = ($0 ? ReadingPageLook.phone : .tablet).rawValue })) {
                        Text("iPhone").tag(true); Text("iPad").tag(false)
                    }.pickerStyle(.inline).labelsHidden()
                } label: { Label("Page style", systemImage: "ipad.and.iphone") }.accessibilityIdentifier("explore-page-style")
            } else {
                Button("Dub filters", systemImage: "mic") { filters = true }
                Button("Browse seasons", systemImage: "calendar") { seasons = true }
                Button("Display options", systemImage: "rectangle.grid.2x2") { display = true }
                if PhoneDesign.isOn {
                    LookMenu(title: "Season tiles", symbol: "leaf", looks: SeasonTilesLook.allCases, name: \.title,
                             selection: Binding(get: { SeasonTilesLook(saved: seasonLook) }, set: { seasonLook = $0.rawValue }), identifier: "explore-season-tiles")
                }
                // These were a row of buttons on iPad's page until build 252.
                if !PhoneDesign.isOn {
                    Menu("Genres", systemImage: "tag") {
                        ForEach(DiscoveryGenres.all, id: \.self) { genre in Button(genre) { navigator?.openGenre(genre) } }
                    }.accessibilityIdentifier("explore-genre-menu")
                    Button("Animation studios", systemImage: "building.2") { navigator?.open { StudioDirectoryView() } }.accessibilityIdentifier("explore-studio-directory")
                }
                NavigationLink(value: ExploreSearchRoute(scope: .all)) { Label("Search everything", systemImage: "sparkle.magnifyingglass") }
            }
            Divider()
            Button("Customize Explore", systemImage: "slider.horizontal.3") { customizing = true }
            Button("Explore design", systemImage: "rectangle.3.group") { designs = true }.accessibilityIdentifier("explore-designs")
            Button("Settings", systemImage: "gearshape") { settings = true }
        } label: { SpotlightHeaderIcon(symbol: "ellipsis") }.menuStyle(.button).buttonStyle(.plain).accessibilityLabel("Explore options").accessibilityIdentifier("explore-customize")
    }
    private var floatingSearch: some View {
        NavigationLink(value: ExploreSearchRoute(scope: .catalogs)) {
            Image(systemName: "magnifyingglass").font(.system(size: 21, weight: .semibold)).frame(width: 48, height: 48)
                .contentShape(Circle()).floatingHeaderGlass(in: Circle())
        }.buttonStyle(.plain).accessibilityLabel("Search").accessibilityIdentifier("unified-explore-search")
    }
    private func switchMedia() {
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction) {
            let state = navigation.explore
            state.path = NavigationPath(); state.detailPath = NavigationPath()
            state.animeID = nil; state.column = .sidebar; state.visibility = .all
        }
        let next = written ? "anime" : "written"
        // Mount the destination inside the same transaction as its opacity.
        // Once visited, both catalogs keep their model and scroll identity.
        withAnimation(AppMotion.catalogSwitch(reduceMotion)) {
            visitedCatalogs.insert(next)
            mode = next
        }
    }
}
