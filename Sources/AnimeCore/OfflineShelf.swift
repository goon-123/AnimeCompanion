import Foundation

/// How Downloads orders the shows it can play without a connection.
public enum OfflineShowOrder: String, CaseIterable, Identifiable, Sendable {
    case newest, title, size
    public static let storageKey = "downloads.order.v1"
    public var id: String { rawValue }
    public var title: String {
        switch self { case .newest: return "Newest first"; case .title: return "By title"; case .size: return "Largest first" }
    }
}

/// Everything saved of one show.
public struct OfflineShow: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let animeID: Int?
    /// By episode; two files of one episode, the newest first.
    public let items: [OfflineDownload]
    public var bytes: Int64 { items.reduce(0) { $0 + $1.received } }
    public var newest: Date { items.map(\.createdAt).max() ?? .distantPast }
    public var countText: String {
        let known = items.allSatisfy { $0.episode != nil }, noun = known ? "episode" : "file"
        return items.count == 1 ? "1 " + noun : "\(items.count) \(noun)s"
    }
    /// Several files of one episode are told apart by their names.
    public func repeats(_ item: OfflineDownload) -> Bool {
        item.episode != nil && items.contains { $0.id != item.id && $0.episode == item.episode }
    }
    /// How many episodes a card shows before it offers the rest.
    public static let folded = 2
    public func shown(all: Bool) -> [OfflineDownload] { all || items.count <= Self.folded + 1 ? items : Array(items.prefix(Self.folded)) }
}

public extension Array where Element == OfflineDownload {
    /// The files that are ready, one entry for each show.
    func offlineShows(order: OfflineShowOrder) -> [OfflineShow] {
        var groups: [String: [OfflineDownload]] = [:]
        for item in self where item.state == .ready { groups[item.showID, default: []].append(item) }
        let shows = groups.map { id, items in
            OfflineShow(id: id, title: items[0].title, animeID: items[0].animeID, items: items.sorted { first, second in
                let left = first.episode ?? .max, right = second.episode ?? .max
                if left != right { return left < right }
                if first.episode == nil, first.filename != second.filename { return first.filename.localizedStandardCompare(second.filename) == .orderedAscending }
                return first.createdAt > second.createdAt
            })
        }
        return shows.sorted { first, second in
            switch order {
            case .newest where first.newest != second.newest: return first.newest > second.newest
            case .size where first.bytes != second.bytes: return first.bytes > second.bytes
            default:
                let titles = first.title.localizedStandardCompare(second.title)
                return titles == .orderedSame ? first.id < second.id : titles == .orderedAscending
            }
        }
    }
}

public extension OfflineDownload {
    /// Files of one show belong together, whichever source each came from.
    var showID: String { animeID.map { "anime-\($0)" } ?? "title-" + title }
    /// "Starfall Relay, episode 8"
    var name: String { episode.map { "\(title), episode \($0)" } ?? title }
}
