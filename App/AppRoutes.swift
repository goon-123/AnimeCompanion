import SwiftUI
import AnimeCore

/// Opens a page on the stack the caller is in, so Back always returns to the
/// page it was opened from. Every `AppNavigationStack` provides one: a tab, an
/// iPad column and a sheet each push onto their own stack. Buttons that open a
/// page use this; nothing on a page should switch tabs or clear another stack.
///
/// A sheet that reads `stackNavigator` outside its own `AppNavigationStack` gets
/// the page it was presented from, to open a page there after it closes.
@MainActor
final class StackNavigator: ObservableObject {
    /// Used by stacks that were not given a path of their own.
    @Published var path = NavigationPath()
    /// The tab's or sheet's own path, when it keeps one.
    private(set) var external: Binding<NavigationPath>?

    func attach(_ path: Binding<NavigationPath>?) { external = path }
    func open<Route: Hashable>(_ route: Route) {
        if let external { external.wrappedValue.append(route) } else { path.append(route) }
    }
    /// Searches the installed sources for a series.
    func findReadingSource(titles: [String], linkingTo target: MangaSourceLinkTarget? = nil) {
        open(MangaSearchRoute(titles: titles, linkingTo: target))
    }
    func findReadingSource(for series: MangaBakaSeries, linkingTo target: MangaSourceLinkTarget? = nil) {
        open(MangaSearchRoute(series: series, linkingTo: target))
    }
    /// For buttons, where a `PageLink` can't be used, such as a list being reordered.
    func open<Page: View>(@ViewBuilder page: @escaping () -> Page) {
        open(PageRoute(id: UUID(), inDetail: false, split: false, page: { AnyView(page()) }))
    }
    func findReadingSource(for anime: Anime) {
        findReadingSource(titles: MangaSearchTitles.suggestions(for: anime))
    }
    func openGenre(_ genre: String) {
        open(DiscoveryRoute(category: .trending, titleOverride: genre, genre: genre, shortcutID: UUID()))
    }
    func openSchedule() {
        open(HomeDestination.schedule(ScheduleHomeRoute(day: ScheduleClock.now)))
    }
}

private struct StackNavigatorKey: EnvironmentKey { static let defaultValue: StackNavigator? = nil }
extension EnvironmentValues {
    var stackNavigator: StackNavigator? {
        get { self[StackNavigatorKey.self] }
        set { self[StackNavigatorKey.self] = newValue }
    }
}

/// A page without a route of its own. Holds what the link would have shown.
struct PageRoute: Hashable {
    let id: UUID
    let inDetail: Bool
    let split: Bool
    let page: () -> AnyView
    static func == (left: Self, right: Self) -> Bool { left.id == right.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Use instead of `NavigationLink { page } label: { }` whenever the page can lead
/// to others. In a stack with a path, SwiftUI keeps a page opened by a view
/// destination above every route opened after it, so the next page would open
/// underneath and Back would skip pages. This opens the page as a route.
struct PageLink<Page: View, Label: View>: View {
    @Environment(\.animeDetailContext) private var inDetail
    @Environment(\.animeSplitPresentation) private var split
    @State private var id = UUID()
    private let page: () -> Page
    private let label: Label
    init(@ViewBuilder page: @escaping () -> Page, @ViewBuilder label: () -> Label) {
        self.page = page; self.label = label()
    }
    var body: some View {
        NavigationLink(value: PageRoute(id: id, inDetail: inDetail, split: split, page: { AnyView(page()) })) { label }
    }
}
extension PageLink where Label == Text {
    init(_ title: String, @ViewBuilder page: @escaping () -> Page) {
        self.init(page: page) { Text(title) }
    }
}

private struct PageNavigation: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: PageRoute.self) { route in
            route.page().id(route.id)
                .environment(\.animeDetailContext, route.inDetail)
                .environment(\.animeSplitPresentation, route.split)
                .toolbar(.visible, for: .navigationBar)
        }
        .navigationDestination(for: ExploreSearchRoute.self) { route in
            UnifiedExploreSearchView(initialScope: route.scope, initialText: route.text).id(route)
        }
        .navigationDestination(for: HomeDestination.self) { destination in
            HomeDestinationPage(destination: destination).environment(\.animeSplitPresentation, false)
                .toolbar(.visible, for: .navigationBar)
        }
        .navigationDestination(for: MangaBakaAnimeRoute.self) { route in
            AnimeDetailView(mediaID: route.id).id(route.id)
                .environment(\.animeDetailContext, true).toolbar(.visible, for: .navigationBar)
        }
        .navigationDestination(for: MangaBakaAnimeSearchRoute.self) { route in
            DiscoveryBrowseView(category: .trending, selection: .current(), titleOverride: PhoneDesign.isOn ? DiscoveryRoute.search.titleOverride : nil, initialQuery: route.title)
                .id(route).toolbar(.visible, for: .navigationBar)
        }
    }
}

private struct HomeDestinationPage: View {
    let destination: HomeDestination
    var body: some View {
        switch destination {
        case .schedule(let route):
            if route.page == .airing { HomeAiringNowView() } else { ScheduleView(landing: route) }
        case .news(let collection): NewsView(initialCollection: collection)
        case .readingHistory: MangaReadingHistoryView()
        }
    }
}

extension View {
    /// Every page the app can open. `AppNavigationStack` registers these once at
    /// its root, so any page can open any other from a tab, column or sheet.
    /// Do not register them again on a page.
    func appRoutes() -> some View {
        mangaReadingNavigation().animeNavigation().mangaBakaNavigation().modifier(PageNavigation())
    }
}
