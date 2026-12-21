import SwiftUI
import AnimeCore

struct DiscoveryFeedRoute: Hashable { let id: UUID }
struct DiscoveryFeedManagerRoute: Hashable {}

extension DiscoveryFeedAccent {
    var color: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue) }
}

extension DiscoveryFeed {
    /// The subtle wash behind a feed's header and cards.
    var gradient: LinearGradient {
        LinearGradient(colors: [accent.color.opacity(0.32), accent.color.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Where each feed is pinned. Pins are entries in the Home and Explore layouts,
/// so placement, hiding and ordering all use the existing customization.
enum DiscoveryFeedPins {
    static func home(_ id: UUID, saved: String? = UserDefaults.standard.string(forKey: HomePreferences.storageKey)) -> Bool {
        HomePreferences(saved: saved).feeds.contains(id)
    }
    static func explore(_ id: UUID, saved: String? = UserDefaults.standard.string(forKey: ExploreSurface.reading.storageKey)) -> Bool {
        ExplorePreferences(surface: .reading, saved: saved ?? "").feeds.contains(id)
    }
    static func setHome(_ id: UUID, _ pinned: Bool) {
        let defaults = UserDefaults.standard
        var value = HomePreferences(saved: defaults.string(forKey: HomePreferences.storageKey))
        if pinned { value.pinFeed(id) } else { value.unpinFeed(id) }
        defaults.set(value.saved, forKey: HomePreferences.storageKey)
    }
    /// Manga Explore and both mixed Explore layouts, so the pin follows any design.
    static func setExplore(_ id: UUID, _ pinned: Bool) {
        let defaults = UserDefaults.standard
        for surface in ExploreSurface.feedSurfaces {
            var value = ExplorePreferences(surface: surface, saved: defaults.string(forKey: surface.storageKey) ?? "")
            if pinned { value.pinFeed(id) } else { value.unpinFeed(id) }
            defaults.set(value.saved, forKey: surface.storageKey)
        }
    }
}

/// Saving, deleting and duplicating feeds, so every screen does it the same way.
enum DiscoveryFeedActions {
    static var feeds: DiscoveryFeeds { DiscoveryFeeds(saved: UserDefaults.standard.string(forKey: DiscoveryFeeds.storageKey)) }
    private static func write(_ feeds: DiscoveryFeeds) { UserDefaults.standard.set(feeds.saved, forKey: DiscoveryFeeds.storageKey) }

    @discardableResult static func save(_ feed: DiscoveryFeed, home: Bool, explore: Bool) -> Bool {
        var value = feeds
        if value[feed.id] != nil { value.update(feed) } else if !value.add(feed) { return false }
        write(value)
        DiscoveryFeedPins.setHome(feed.id, home)
        DiscoveryFeedPins.setExplore(feed.id, explore)
        return true
    }
    static func update(_ change: (inout DiscoveryFeeds) -> Void) { var value = feeds; change(&value); write(value) }
    @MainActor static func delete(_ id: UUID) {
        update { $0.remove(id) }
        DiscoveryFeedPins.setHome(id, false)
        DiscoveryFeedPins.setExplore(id, false)
        DiscoveryFeedLoader.shared.forget(id)
    }
    @discardableResult static func duplicate(_ id: UUID) -> DiscoveryFeed? {
        var value = feeds
        let copy = value.duplicate(id)
        write(value)
        return copy
    }
}

/// Feed results for the whole app: cached on disk, shown at once, refreshed when stale.
@MainActor
final class DiscoveryFeedLoader: ObservableObject {
    static let shared = DiscoveryFeedLoader()
    static let pageLimit = 30
    struct State: Equatable {
        var signature = ""
        var items: [MangaBakaSeries] = []
        var fresh: Set<Int> = []
        var updated: Date?
        var loading = false
        var error: String?
        fileprivate var data: Data?
    }
    /// One feed's state, for the views that show that feed: a change to
    /// another feed, or a "loading" mark elsewhere, doesn't redraw them.
    @MainActor final class Slot: ObservableObject {
        @Published fileprivate(set) var state: State?
    }
    private(set) var states: [UUID: State] = [:]
    private var slots: [UUID: Slot] = [:]
    private var tasks: [UUID: (signature: String, task: Task<Void, Never>)] = [:]
    private let cache = DiscoveryFeedCache()

    func state(_ id: UUID) -> State? { states[id] }
    func slot(_ id: UUID) -> Slot {
        if let slot = slots[id] { return slot }
        let slot = Slot(); slot.state = states[id]; slots[id] = slot
        return slot
    }
    private func set(_ id: UUID, _ state: State?) {
        states[id] = state
        if let slot = slots[id], slot.state != state { slot.state = state }
    }

    func load(_ feed: DiscoveryFeed, api: MangaBakaClient, contentFilter: MangaBakaContentFilter, refresh: Bool = false) async {
        let signature = feed.query.signature(contentFilter: contentFilter, limit: Self.pageLimit)
        if !refresh, let running = tasks[feed.id], running.signature == signature { await running.task.value; return }
        if states[feed.id]?.signature != signature { await restore(feed.id, signature: signature) }
        if !refresh, let state = states[feed.id], state.error == nil, let updated = state.updated,
           Date().timeIntervalSince(updated) < DiscoveryFeedResults.staleAfter { return }
        tasks[feed.id]?.task.cancel()
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.fetch(feed, api: api, contentFilter: contentFilter, refresh: refresh, signature: signature)
        }
        tasks[feed.id] = (signature, task)
        await task.value
        if tasks[feed.id]?.signature == signature { tasks[feed.id] = nil }
    }
    /// Refresh several feeds together, as a page's pull to refresh does.
    func refresh(_ feeds: [DiscoveryFeed], api: MangaBakaClient, contentFilter: MangaBakaContentFilter) async {
        await withTaskGroup(of: Void.self) { group in
            for feed in feeds { group.addTask { await self.load(feed, api: api, contentFilter: contentFilter, refresh: true) } }
        }
    }
    /// Seen: the "new" marks go away, here and after a relaunch.
    func markSeen(_ id: UUID) {
        guard var state = states[id], !state.fresh.isEmpty else { return }
        state.fresh = []; set(id, state)
        if let data = state.data, let date = state.updated { persist(.init(feedID: id, signature: state.signature, date: date, data: data, fresh: [])) }
    }
    func forget(_ id: UUID) {
        tasks[id]?.task.cancel(); tasks[id] = nil; set(id, nil); slots[id] = nil
        let cache = self.cache
        Task.detached(priority: .utility) { cache.remove(id) }
    }

    private func restore(_ id: UUID, signature: String) async {
        let cache = self.cache
        let snapshot = await Task.detached(priority: .userInitiated) { cache.load(id) }.value
        var state = State(signature: signature)
        if let snapshot, snapshot.signature == signature, let items = try? snapshot.series() {
            state.items = items; state.fresh = Set(snapshot.fresh); state.updated = snapshot.date; state.data = snapshot.data
        }
        // Another load may have finished meanwhile; keep the newer one.
        if states[id]?.signature != signature { set(id, state) }
    }
    private func fetch(_ feed: DiscoveryFeed, api: MangaBakaClient, contentFilter: MangaBakaContentFilter, refresh: Bool, signature: String) async {
        mutate(feed.id, signature) { $0.loading = true; $0.error = nil }
        do {
            let result = try await api.feedPage(feed.query.query, limit: Self.pageLimit, contentFilter: contentFilter, refresh: refresh)
            try Task.checkCancellation()
            guard let previous = states[feed.id], previous.signature == signature else { return }
            let ids = result.items.map(\.id)
            var fresh = DiscoveryFeedSnapshot.fresh(ids, previous: previous.items.isEmpty ? nil : previous.items.map(\.id))
            // Nothing newer: keep earlier "new" marks that are still listed until they're seen.
            if fresh.isEmpty { fresh = ids.filter(previous.fresh.contains) }
            let now = Date()
            mutate(feed.id, signature) {
                $0.items = result.items; $0.fresh = Set(fresh); $0.updated = now; $0.loading = false
                if let data = result.data { $0.data = data }
            }
            if let data = result.data { persist(.init(feedID: feed.id, signature: signature, date: now, data: data, fresh: fresh)) }
        } catch is CancellationError {
            mutate(feed.id, signature) { $0.loading = false }
        } catch {
            // Results already shown stay; the error is shown beside them.
            mutate(feed.id, signature) { $0.loading = false; $0.error = error.localizedDescription }
        }
    }
    private func mutate(_ id: UUID, _ signature: String, _ change: (inout State) -> Void) {
        guard var state = states[id], state.signature == signature else { return }
        change(&state); set(id, state)
    }
    private func persist(_ snapshot: DiscoveryFeedSnapshot) {
        let cache = self.cache
        Task.detached(priority: .utility) { try? cache.save(snapshot) }
    }
}

/// What "already in my library" means for feeds: the MangaBaka list, series
/// linked to saved source series, and saved series by title.
@MainActor
enum DiscoveryFeedLibrary {
    /// The last answer. Every feed on a page asks on each redraw; folding a
    /// large library's titles each time made scrolling past feeds stutter.
    private static var last: (ids: Set<Int>, titles: [String], value: DiscoveryLibrary)?

    static func make(account: MangaBakaStore, reading: MangaReadingStore, links: MangaSourceLinkStore) -> DiscoveryLibrary {
        let saved = reading.state.records.filter(\.saved)
        let savedIDs = Set(saved.map(\.id))
        var ids = Set(account.library.compactMap { $0.seriesID ?? $0.series?.id })
        for link in links.state.links.values where savedIDs.contains(link.title.id) { ids.insert(link.library.seriesID) }
        let titles = saved.map(\.title.manga.title)
        if let last, last.ids == ids, last.titles == titles { return last.value }
        let value = DiscoveryLibrary(ids: ids, titles: titles)
        last = (ids, titles, value)
        return value
    }
}

extension View {
    /// A feed keeps its own identifier when Home or Explore hosts it.
    @ViewBuilder func accessibilityIdentifier(ifPresent identifier: String?) -> some View {
        if let identifier { accessibilityIdentifier(identifier) } else { self }
    }
}
