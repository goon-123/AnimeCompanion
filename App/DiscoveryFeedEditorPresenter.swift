import SwiftUI
import AnimeCore

/// What the feed editor opens for. Every entry point (the feed manager,
/// Save as feed in Discovery, Edit Home and Customize Explore, a feed's own menu)
/// asks for the editor with one of these, so the editor always opens the same
/// way, with the same steps inside it.
struct DiscoveryFeedEditorRequest: Identifiable {
    enum Kind {
        case new(MangaBakaQuery, home: Bool, explore: Bool)
        case edit(DiscoveryFeed)
    }
    let id = UUID()
    let kind: Kind

    /// A new feed from a search, or an empty one. Pinned to Explore unless said.
    static func new(_ query: MangaBakaQuery = MangaBakaQuery(), home: Bool = false, explore: Bool = true) -> Self {
        Self(kind: .new(query, home: home, explore: explore))
    }
    static func edit(_ feed: DiscoveryFeed) -> Self { Self(kind: .edit(feed)) }
}

extension View {
    /// The one way to present the feed editor. Each presenter keeps a single
    /// request, so a screen never stacks two editor sheets, and the editor's
    /// own steps (filters, genres and tags) push inside it instead of opening
    /// a second sheet on top.
    func discoveryFeedEditor(_ request: Binding<DiscoveryFeedEditorRequest?>) -> some View {
        sheet(item: request) { request in
            switch request.kind {
            case .new(let query, let home, let explore): DiscoveryFeedEditor(query: query, pinHome: home, pinExplore: explore)
            case .edit(let feed): DiscoveryFeedEditor(existing: feed)
            }
        }
    }
}
