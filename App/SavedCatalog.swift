import SwiftUI
import AnimeCore
import CryptoKit

/// Two saved series that may be one series, with what suggests it.
struct SeriesMatchPair: Identifiable {
    let first: MangaLibraryEntry
    let second: MangaLibraryEntry
    let match: SeriesMatch
    var id: String { [first.id, second.id].sorted().joined(separator: ":") }
}

/// What the device knows about saved series, to suggest which are one series:
/// catalog entries (looked up slowly, at most one every few seconds, and
/// cached for a week), alternative titles and authors from the sources, and
/// fingerprints of covers already kept on the device. Matching runs off the
/// main thread; nothing is linked without the person's confirmation.
@MainActor
final class SavedCatalog: ObservableObject {
    struct Item: Equatable {
        let title: MangaTitleReference
        let link: MangaSourceLinkTarget?
        var id: String { title.id }
        var name: String { title.manga.title }
    }
    private struct Cache: Codable {
        let identity: SavedIdentity
        let expires: Date
    }
    private static let dismissals = "savedSeries.ignoredPairs"
    @Published private(set) var identities: [String: SavedIdentity] = [:]
    /// Saved series that may be one series, best first.
    @Published private(set) var matches: [SeriesMatch] = []
    @Published var warning: String?
    /// The series bar has a sheet up, which an alert would close.
    @Published var barSheetOpen = false
    private var ignored = Set(UserDefaults.standard.stringArray(forKey: dismissals) ?? [])
    private var pendingWarnings = Set<String>()
    /// Record ID → linked series ID. Sources of one series are never duplicates of each other.
    private var series: [String: String] = [:]
    private var items: [Item] = []
    private var covers: [String: UInt64] = [:]
    private(set) var fingerprints: [String: SeriesFingerprint] = [:]
    private var matching: Task<Void, Never>?

    func saved(_ id: String) { pendingWarnings.insert(id) }
    /// The person linked or unlinked these themselves, so they know what they have.
    func settled(_ ids: [String]) { pendingWarnings.subtract(ids) }

    /// The fingerprint of a saved title's kept cover, when it has one.
    func cover(of id: String) -> UInt64? { covers[id] }

    /// "Not the same series": every pair of their sources stays apart.
    func ignore(_ pair: SeriesMatchPair) {
        for a in pair.first.memberIDs {
            for b in pair.second.memberIDs { ignored.insert(min(a, b) + ":" + max(a, b)) }
        }
        UserDefaults.standard.set(Array(ignored), forKey: Self.dismissals)
        let gone = Set(pair.first.memberIDs + pair.second.memberIDs)
        matches.removeAll { gone.contains($0.first) && gone.contains($0.second) }
    }

    /// Series-level pairs among `entries`: the best match between any of their sources.
    func pairs(in entries: [MangaLibraryEntry]) -> [SeriesMatchPair] {
        let byMember = Dictionary(entries.flatMap { entry in entry.memberIDs.map { ($0, entry) } }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var pairs: [SeriesMatchPair] = []
        for match in matches {
            guard let a = byMember[match.first], let b = byMember[match.second], a.id != b.id else { continue }
            let pair = SeriesMatchPair(first: a, second: b, match: match)
            if seen.insert(pair.id).inserted { pairs.append(pair) }
        }
        return pairs
    }

    /// Saved series that look like `title`, best first, for the person to confirm.
    func matches(for title: MangaTitleReference, cover: UInt64?, among entries: [MangaLibraryEntry]) -> [(entry: MangaLibraryEntry, match: SeriesMatch)] {
        let wanted = SeriesFingerprint(title: title, identity: identities[title.id], cover: cover ?? covers[title.id])
        let candidates = entries.filter { !$0.contains(title.id) }
        let byMember = Dictionary(candidates.flatMap { entry in entry.memberIDs.map { ($0, entry) } }, uniquingKeysWith: { first, _ in first })
        let others = candidates.flatMap(\.sources).map { record in
            fingerprints[record.id] ?? SeriesFingerprint(record: record, identity: identities[record.id], cover: covers[record.id])
        }
        var seen = Set<String>()
        var found: [(entry: MangaLibraryEntry, match: SeriesMatch)] = []
        for match in SeriesMatcher.matches(for: wanted, among: others) {
            guard let entry = byMember[match.other(than: title.id)], seen.insert(entry.id).inserted else { continue }
            found.append((entry, match))
        }
        return found
    }

    func check(_ items: [Item], linked: [String: String] = [:], filter: MangaBakaContentFilter, api: MangaBakaClient) async {
        series = linked
        self.items = items
        var values: [String: SavedIdentity] = [:]
        var missing: [(Item, String)] = []
        for item in items {
            let keyParts = [item.id, item.name, item.link?.id ?? "", filter.saved]
            let digest = SHA256.hash(data: Data(keyParts.joined(separator: "\u{0}").utf8))
            let key = "savedSeries.lookup." + Data(digest).base64EncodedString()
            let cached = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) }
            values[item.id] = cached?.identity ?? SavedIdentity(title: item.name, link: item.link)
            if (cached?.expires ?? .distantPast) <= Date() { missing.append((item, key)) }
        }
        identities = values
        covers = await CoverFingerprints.shared.known(items.map(\.id))
        rebuild()

        // Covers already on the device, a batch at a time.
        var titles = items.map(\.title)[...]
        while !Task.isCancelled, !titles.isEmpty {
            let batch = await CoverFingerprints.shared.compute(titles)
            guard batch.examined > 0 else { break }
            titles = titles.dropFirst(batch.examined)
            guard !batch.hashes.isEmpty else { continue }
            covers.merge(batch.hashes) { _, new in new }
            rebuild()
        }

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
                    guard !SavedIdentity.normalize(item.name).isEmpty else { continue }
                    // Release notes in a title ("(Official)", "RAW") would find nothing.
                    let name = SeriesTitleCleaner.clean(item.name)
                    let page = try await api.browse(MangaBakaQuery(text: name), limit: 100, contentFilter: filter)
                    result = SavedIdentity.uniqueMatch(item.name, results: page) ?? SavedIdentity.uniqueMatch(name, results: page)
                }
                try Task.checkCancellation()
                let visible = result.flatMap { $0.isVisible(contentFilter: filter) ? $0 : nil }
                let identity = SavedIdentity(title: item.name, link: item.link, series: visible)
                let cache = Cache(identity: identity, expires: Date().addingTimeInterval(visible == nil ? 86400 : 604800))
                UserDefaults.standard.set(try JSONEncoder().encode(cache), forKey: key)
                identities[item.id] = identity
                fingerprints[item.id] = SeriesFingerprint(title: item.title, identity: identity, cover: covers[item.id])
                rematch()
            } catch is CancellationError { return }
            catch MangaBakaError.rateLimited(let seconds) {
                try? await Task.sleep(for: .seconds(max(3, seconds)))
            } catch { continue }
        }
    }

    private func rebuild() {
        fingerprints = Dictionary(items.map { item in
            (item.id, SeriesFingerprint(title: item.title, identity: identities[item.id], cover: covers[item.id]))
        }, uniquingKeysWith: { first, _ in first })
        rematch()
    }

    /// Finds pairs off the main thread; a newer request replaces an older one.
    private func rematch() {
        let prints = Array(fingerprints.values), group = series, ignored = ignored
        matching?.cancel()
        matching = Task { [weak self] in
            let found = await Task.detached(priority: .utility) {
                SeriesMatcher.matches(prints, group: group, ignored: ignored)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.matches = found
            self.warnAboutNewSaves()
        }
    }

    /// A series saved just now that is likely a saved series already.
    private func warnAboutNewSaves() {
        guard !pendingWarnings.isEmpty else { return }
        for match in matches where match.confidence >= .likely {
            guard let id = [match.first, match.second].first(where: pendingWarnings.contains) else { continue }
            pendingWarnings.remove(id)
            let name = items.first { $0.id == id }?.name ?? "This series"
            warning = "“\(name)” looks like another saved series. Both are saved. Review them in My Library → Local → Possible duplicates."
            return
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
            .map { SavedCatalog.Item(title: $0.title, link: byTitle[$0.id]?.library) }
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
