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
