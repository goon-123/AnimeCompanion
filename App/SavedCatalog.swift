import SwiftUI
import AnimeCore
import CryptoKit

@MainActor
final class SavedCatalog: ObservableObject {
    struct Item: Equatable {
        let id: String
        let title: String
        let link: MangaSourceLinkTarget?
    }
    private struct Cache: Codable {
        let identity: SavedIdentity
        let expires: Date
    }
    private static let dismissals = "savedSeries.ignoredPairs"
    @Published private(set) var identities: [String: SavedIdentity] = [:]
    @Published private(set) var pairs: [SavedIdentity.Pair] = []
    @Published var warning: String?
    private var ignored = Set(UserDefaults.standard.stringArray(forKey: dismissals) ?? [])
    private var pendingWarnings = Set<String>()
    /// Record ID → linked series ID. Sources of one series are never duplicates of each other.
    private var series: [String: String] = [:]

    func saved(_ id: String) { pendingWarnings.insert(id) }

    func ignore(_ pair: SavedIdentity.Pair) {
        ignored.insert(pair.id)
        UserDefaults.standard.set(Array(ignored), forKey: Self.dismissals)
        pairs.removeAll { $0.id == pair.id }
    }

    private func compare(_ items: [Item]) {
        pairs = SavedIdentity.pairs(identities, ignored: ignored).filter { pair in
            guard let first = series[pair.first], let second = series[pair.second] else { return true }
            return first != second
        }
        for pair in pairs {
            guard pendingWarnings.contains(pair.first) || pendingWarnings.contains(pair.second) else { continue }
            pendingWarnings.remove(pair.first)
            pendingWarnings.remove(pair.second)
            let name = items.first { $0.id == pair.second }?.title ?? "This series"
            warning = "“\(name)” matches another saved series. Both are saved. Link them as one series in Saved series → Possible duplicates."
            break
        }
    }

    func check(_ items: [Item], linked: [String: String] = [:], filter: MangaBakaContentFilter, api: MangaBakaClient) async {
        series = linked
        var values: [String: SavedIdentity] = [:]
        var missing: [(Item, String)] = []
        for item in items {
            let keyParts = [item.id, item.title, item.link?.id ?? "", filter.saved]
            let digest = SHA256.hash(data: Data(keyParts.joined(separator: "\u{0}").utf8))
            let key = "savedSeries.lookup." + Data(digest).base64EncodedString()
            let cached = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) }
            values[item.id] = cached?.identity ?? SavedIdentity(title: item.title, link: item.link)
            if (cached?.expires ?? .distantPast) <= Date() { missing.append((item, key)) }
        }
        identities = values
        compare(items)
        #if DEBUG
        if MangaReaderPreview.active { return }
        #endif
        for (item, key) in missing {
            do {
                try await Task.sleep(for: .seconds(3))
                let result: MangaBakaSeries?
                if let link = item.link {
                    result = try await api.details(id: link.seriesID)
                } else {
                    guard !SavedIdentity.normalize(item.title).isEmpty else { continue }
                    let page = try await api.browse(MangaBakaQuery(text: item.title), limit: 100, contentFilter: filter)
                    result = SavedIdentity.uniqueMatch(item.title, results: page)
                }
                try Task.checkCancellation()
                let visible = result.flatMap { $0.isVisible(contentFilter: filter) ? $0 : nil }
                let identity = SavedIdentity(title: item.title, link: item.link, series: visible)
                let cache = Cache(identity: identity, expires: Date().addingTimeInterval(visible == nil ? 86400 : 604800))
                UserDefaults.standard.set(try JSONEncoder().encode(cache), forKey: key)
                identities[item.id] = identity
                compare(items)
            } catch is CancellationError { return }
            catch MangaBakaError.rateLimited(let seconds) {
                try? await Task.sleep(for: .seconds(max(3, seconds)))
            } catch { continue }
        }
    }
}

struct SavedCatalogWorker: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.scenePhase) private var phase
    private struct Input: Equatable {
        let items: [SavedCatalog.Item]
        let linked: [String: String]
        let filter: MangaBakaContentFilter
        let active: Bool
    }
    var body: some View {
        let filter = preferences.mangaBakaContent
        let accountID = account.connected ? account.profile?.id : nil
        let byTitle = Dictionary(links.state.links.values.filter { $0.library.accountID == accountID }
            .map { ($0.title.id, $0) }, uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
        let items = reading.state.records.filter { $0.saved && (filter.allowsMatureSources || !$0.title.source.adult) }
            .map { SavedCatalog.Item(id: $0.id, title: $0.title.manga.title, link: byTitle[$0.id]?.library) }
        // Sources of one series: never reported as duplicates of each other.
        let linked = Dictionary(reading.state.linkedGroups.flatMap { group in group.members.map { ($0, group.id) } },
                                uniquingKeysWith: { first, _ in first })
        let input = Input(items: items, linked: linked, filter: filter, active: phase == .active && !reading.loading && !links.loading)
        Color.clear.task(id: input, priority: .background) {
            guard input.active else { return }
            await reading.catalog.check(items, linked: input.linked, filter: filter, api: account.api)
        }
    }
}
