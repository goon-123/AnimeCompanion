import SwiftUI
import AnimeCore

enum MangaReadingDestination: String, Hashable {
    case sources, saved, history
    var title: String {
        switch self { case .sources: return "Installed sources"; case .saved: return "Local series"; case .history: return "Reading history" }
    }
}

private struct MangaReadingNavigation: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: MangaReadingDestination.self) { destination in
            if destination == .history { MangaReadingHistoryView() }
            else { MangaHubView(destination: destination).toolbar(.visible, for: .navigationBar) }
        }.navigationDestination(for: MangaSearchRoute.self) { route in
            MangaTitleSearchView(options: route.options, linkingTo: route.linkingTo, origin: route.origin).id(route.id)
                .toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: MangaMigrationRoute.self) { route in
            MigrationCompareView(from: route.from, to: route.to).id(route)
                .toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: MangaTitleRoute.self) { route in
            MangaTitleDetailView(title: route.title, linkingTo: route.linkingTo, resumeOnOpen: route.resume).id(route)
                .toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: LinkedSeriesRoute.self) { route in
            LinkedSavedStoryView(link: route.link).id(route).toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: LinkedMangaRoute.self) { route in
            MangaTitleDetailView(title: route.link.title, linkingTo: route.link.library, resumeOnOpen: true).id(route.id)
                .toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: MangaSourceBrowseRoute.self) { route in
            MangaSourceBrowseView(source: route.source, initialQuery: route.initialQuery, linkingTo: route.linkingTo).id(route)
                .toolbar(.visible, for: .navigationBar)
        }
    }
}
/// Every `AppNavigationStack` registers these, so a route works from any screen or sheet.
extension View { func mangaReadingNavigation() -> some View { modifier(MangaReadingNavigation()) } }

// Manga pages always open through routes, never view destinations. In a
// stack with a route path, SwiftUI keeps a page opened by a view destination
// above every route pushed after it: a source page opened from a series page
// would open underneath it and only appear after going back.

/// A source's catalog, from the installed sources list or a search.
struct MangaSourceBrowseRoute: Hashable {
    let source: MangaSourceReference
    var initialQuery = ""
    var linkingTo: MangaSourceLinkTarget? = nil
    static func == (left: Self, right: Self) -> Bool {
        left.source.id == right.source.id && left.initialQuery == right.initialQuery && left.linkingTo?.id == right.linkingTo?.id
    }
    func hash(into hasher: inout Hasher) { hasher.combine(source.id); hasher.combine(initialQuery); hasher.combine(linkingTo?.id) }
}

/// Opens a saved series: its MangaBaka page when linked to the connected
/// account, otherwise the source it reads from.
struct SavedSeriesLink<Label: View>: View {
    let title: MangaTitleReference
    let link: MangaSourceLink?
    var resume = false
    @ViewBuilder let label: () -> Label
    var body: some View {
        if let link, !resume { NavigationLink(value: LinkedSeriesRoute(link: link), label: label) }
        else { NavigationLink(value: MangaTitleRoute(title: title, resume: resume), label: label) }
    }
}

/// A source title page. Usable from menus, where only value links navigate.
struct MangaTitleRoute: Hashable {
    let title: MangaTitleReference
    var resume = false
    var linkingTo: MangaSourceLinkTarget? = nil
    static func == (left: Self, right: Self) -> Bool {
        left.title.id == right.title.id && left.resume == right.resume && left.linkingTo?.id == right.linkingTo?.id
    }
    func hash(into hasher: inout Hasher) { hasher.combine(title.id); hasher.combine(resume); hasher.combine(linkingTo?.id) }
}

/// The one series page of a linked series: MangaBaka details with its chapters first.
struct LinkedSeriesRoute: Hashable {
    let link: MangaSourceLink
    static func == (left: Self, right: Self) -> Bool { left.link.id == right.link.id && left.link.title.id == right.link.title.id }
    func hash(into hasher: inout Hasher) { hasher.combine(link.id); hasher.combine(link.title.id) }
}

/// A small, local-only entry point beside discovery: the installed sources
/// and a search across them. Saved series live in My Library. No source search
/// or extension catalog refresh is performed merely to show these counts.
struct MangaReadingTiles: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.dynamicTypeSize) private var textSize
    private var mature: Bool { preferences.mangaBakaContent.allowsMatureSources }
    private var sourceCount: Int {
        extensions.state.installations.filter { $0.enabled && (mature || !$0.descriptor.adult) }.reduce(0) { $0 + $1.activeSources.count }
    }
    private var savedCount: Int { reading.libraryEntries(showMature: mature).count }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your sources").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                tile(MangaReadingDestination.sources, title: "Installed sources", symbol: "square.stack.3d.up", identifier: "sources",
                     detail: extensions.loading ? "Loading…" : extensions.unreadableState ? "Could not load sources" : "\(sourceCount) available")
                tile(MangaSearchRoute(titles: []), title: "Search all sources", symbol: "sparkle.magnifyingglass", identifier: "search",
                     detail: "Find a title in every source")
            }
            if !reading.loading && !reading.unreadable && savedCount > 0 {
                Button { navigation.openSavedSeries() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "books.vertical").foregroundStyle(Theme.accent)
                        Text("\(savedCount) saved series in My Library").foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("explore-open-saved-library")
                    .accessibilityHint("Opens the Saved section of My Library")
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-your-reading")
            .task {
                async let sources: Void = extensions.load(refreshCatalog: false)
                async let saved: Void = reading.load()
                _ = await (sources, saved)
            }
    }
    private func tile<Value: Hashable>(_ value: Value, title: String, symbol: String, identifier: String, detail: String) -> some View {
        NavigationLink(value: value) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol).font(.title3).foregroundStyle(Theme.accent)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, minHeight: 92, alignment: .leading).padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border, lineWidth: 0.75))
                .contentShape(RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier("explore-reading-" + identifier)
    }
}
