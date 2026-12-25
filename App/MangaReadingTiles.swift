import SwiftUI
import UIKit
import AnimeCore

enum MangaReadingDestination: String, Hashable {
    case sources, history
    var title: String {
        switch self { case .sources: return "Installed sources"; case .history: return "Reading history" }
    }
}

private struct MangaReadingNavigation: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: MangaReadingDestination.self) { destination in
            if destination == .history { MangaReadingHistoryView() }
            else if PhoneDesign.isOn { PhoneSourcesView() }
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

/// Your own sources beside discovery: a search across all of them, the list of
/// what is installed, and what was saved from them. No source search or
/// extension catalog refresh is performed merely to show these counts.
struct MangaReadingTiles: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.dynamicTypeSize) private var textSize
    private static let field = Theme.adaptive(light: UIColor(white: 1, alpha: 0.6), dark: UIColor(white: 0, alpha: 0.32))
    private var mature: Bool { preferences.mangaBakaContent.allowsMatureSources }
    private var sourceCount: Int {
        extensions.state.installations.filter { $0.enabled && (mature || !$0.descriptor.adult) }.reduce(0) { $0 + $1.activeSources.count }
    }
    private var savedCount: Int { reading.libraryEntries(showMature: mature).count }
    private var summary: String {
        let sources = sourceCount
        if sources == 0 {
            return extensions.loading ? "Loading your sources…" : (extensions.unreadableState ? "Your installed sources could not be read." : "Nothing installed yet")
        }
        let saved = reading.loading || reading.unreadable ? 0 : savedCount
        return "\(sources) installed" + (saved > 0 ? ", \(saved) series saved from them" : "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Your sources").wideText(21).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                Text(summary).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            NavigationLink(value: MangaSearchRoute(titles: [])) {
                HStack(spacing: 11) {
                    Image(systemName: "magnifyingglass"); Text("Search all sources"); Spacer(minLength: 0)
                }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 16).frame(minHeight: 50)
                    .background(Self.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Finds a title in every source you installed").accessibilityIdentifier("explore-reading-search")
            let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                NavigationLink(value: MangaReadingDestination.sources) { button("Installed sources", symbol: "puzzlepiece.extension") }
                    .buttonStyle(.plain).accessibilityIdentifier("explore-reading-sources")
                Button { navigation.openSavedSeries() } label: { button("Saved series", symbol: "bookmark") }
                    .buttonStyle(.plain).accessibilityHint("Opens Local in My Library").accessibilityIdentifier("explore-open-saved-library")
            }
        }.padding(18).panelBackground(24)
            .accessibilityElement(children: .contain).accessibilityIdentifier("explore-your-reading")
            .task {
                async let sources: Void = extensions.load(refreshCatalog: false)
                async let saved: Void = reading.load()
                _ = await (sources, saved)
            }
    }
    private func button(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 48)
            .background(Color.primary.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
    }
}
