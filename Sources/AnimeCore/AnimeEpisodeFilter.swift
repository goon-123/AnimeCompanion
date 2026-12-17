import Foundation

public enum AnimeEpisodeFilter: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case all, unwatched, watched
    public static let storageKey = "episodes.defaultFilter.v1"
    public static func defaultValue(saved: String) -> Self { Self(rawValue: saved) ?? .unwatched }
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public func includes(episode: Int, watchedThrough: Int) -> Bool {
        switch self {
        case .all: return true
        case .unwatched: return episode > watchedThrough
        case .watched: return episode <= watchedThrough
        }
    }
}

/// Anime whose episode list runs newest first. Every other anime lists oldest first.
public struct EpisodeOrderPreferences: Equatable, Sendable {
    public static let storageKey = "episodes.newestFirst.v1"
    public static let limit = 500
    /// Most recently changed last, so the oldest choices are dropped first.
    public private(set) var ids: [Int]
    public init(saved: String? = nil) {
        let decoded = saved.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([Int].self, from: $0) } ?? []
        var seen = Set<Int>()
        ids = Array(decoded.reversed().filter { seen.insert($0).inserted }.reversed().suffix(Self.limit))
    }
    public func newestFirst(_ id: Int) -> Bool { ids.contains(id) }
    public mutating func set(_ newestFirst: Bool, for id: Int) {
        ids.removeAll { $0 == id }
        guard newestFirst else { return }
        ids.append(id)
        if ids.count > Self.limit { ids.removeFirst(ids.count - Self.limit) }
    }
    public var saved: String { String(decoding: (try? JSONEncoder().encode(ids)) ?? Data("[]".utf8), as: UTF8.self) }
}
