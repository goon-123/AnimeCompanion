import SwiftUI
import AnimeCore

/// MangaBaka's records of the linked series Home shows, kept on the device so
/// their covers are there at launch and offline.
@MainActor
final class LinkedSeriesRecords: ObservableObject {
    static let shared = LinkedSeriesRecords()
    @Published private(set) var records: [Int: MangaBakaSeries] = [:]
    /// The saved copy was read: Home waits for it rather than change its covers a moment later.
    @Published private(set) var ready = false
    private static let key = "linked-series-v1"
    private static let maximum = 60
    private let cache: HomeContentCache
    private var saved: [Int: Data] = [:]
    /// Asked for in this launch. A record a day old or more is asked for again.
    private var fresh = Set<Int>()
    private var savedAt = Date.distantPast
    private var loading: Task<Void, Never>?

    private init() {
        #if DEBUG
        // Test libraries use their own series numbers.
        let preview = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--ui-") }
        cache = HomeContentCache(directory: preview ? nil : HomeContentCache.defaultDirectory)
        #else
        cache = HomeContentCache()
        #endif
    }
    func load() async {
        if ready { return }
        if let loading { await loading.value; return }
        let task = Task {
            if let snapshot = await cache.load([Int: Data].self, key: Self.key) {
                saved = snapshot.value; savedAt = snapshot.savedAt
                records = snapshot.value.compactMapValues { MangaBakaClient.series(from: $0) }
                if Date().timeIntervalSince(savedAt) < 86400 { fresh = Set(records.keys) } else { savedAt = .distantPast }
            }
            ready = true
        }
        loading = task; await task.value; loading = nil
    }
    /// Gets what is missing or old. A failure leaves what is shown as it is, and
    /// is tried again the next time Home appears.
    func need(_ ids: [Int], api: MangaBakaClient) async {
        await load()
        let wanted = Array(Set(ids).subtracting(fresh).sorted().prefix(24))
        guard !wanted.isEmpty, !Task.isCancelled else { return }
        fresh.formUnion(wanted)
        // The page may close meanwhile: the answer is still worth keeping.
        await Task {
            guard let found = try? await api.detailRecords(ids: wanted) else { fresh.subtract(wanted); return }
            var next = saved.merging(found) { _, new in new }
            for id in next.keys.sorted() where next.count > Self.maximum && !ids.contains(id) { next[id] = nil }
            saved = next
            records = next.compactMapValues { MangaBakaClient.series(from: $0) }
            // Only what was looked at since the date it is saved with.
            if savedAt == .distantPast { savedAt = Date() }
            await cache.save(HomeContentSnapshot(next.filter { fresh.contains($0.key) }, savedAt: savedAt), key: Self.key)
        }.value
    }
}

/// A source title on Home that is linked to MangaBaka.
struct HomeBookLink {
    let link: MangaSourceLink
    /// Nil until MangaBaka's record is known: the source's cover is shown until then.
    let series: MangaBakaSeries?
}

/// The connected account's links, looked up once for a whole widget.
@MainActor struct HomeBookLinks {
    let reading: MangaReadingStore
    let books: MangaBakaStore
    let filter: MangaBakaContentFilter
    let records: [Int: MangaBakaSeries]
    private let byTitle: [String: [MangaSourceLink]]
    init(reading: MangaReadingStore, books: MangaBakaStore, links: MangaSourceLinkStore, filter: MangaBakaContentFilter, records: [Int: MangaBakaSeries]) {
        self.reading = reading; self.books = books; self.filter = filter; self.records = records
        byTitle = books.connected ? links.linksByTitle : [:]
    }
    /// Any of the series' sources may be the one that was linked.
    func link(_ title: MangaTitleReference) -> HomeBookLink? {
        guard !byTitle.isEmpty else { return nil }
        let members = reading.linkedSources(of: title.id).map(\.id)
        guard let link = books.tracking(memberIDs: members.contains(title.id) ? members : members + [title.id], byTitle: byTitle).link else { return nil }
        let id = link.library.seriesID
        guard let series = records[id] ?? books.catalogDetails[id] ?? books.entries[id]?.series else { return HomeBookLink(link: link, series: nil) }
        if series.isVisible(contentFilter: filter) { return HomeBookLink(link: link, series: series.coverURL == nil ? nil : series) }
        // Its page would only say that it is hidden: the source's page still opens.
        return MangaBakaContentRating(rawValue: series.contentRating ?? "") == nil ? HomeBookLink(link: link, series: nil) : nil
    }
}

extension View {
    /// Keeps the records of the linked series shown here.
    func linkedSeriesRecords(_ ids: [Int], api: MangaBakaClient) -> some View {
        task(id: ids) { await LinkedSeriesRecords.shared.need(ids, api: api) }
    }
}
