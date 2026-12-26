import Foundation

/// Provider-scoped identities keep adaptations and their source material distinct.
public enum ExploreStory: Identifiable, Sendable {
    case anime(Anime), reading(MangaBakaSeries)
    public var id: String {
        switch self { case .anime(let value): return "anilist:\(value.id)"; case .reading(let value): return "mangabaka:\(value.id)" }
    }
    public var title: String {
        switch self { case .anime(let value): return value.displayTitle; case .reading(let value): return value.displayTitle }
    }
    public var format: String {
        switch self { case .anime: return "Anime"; case .reading(let value): return value.formatLabel }
    }
    public static func mix(anime: [Anime], reading: [MangaBakaSeries], novels: [MangaBakaSeries] = [], includeAdult: Bool, contentFilter: MangaBakaContentFilter? = nil) -> [Self] {
        var seen = Set<String>()
        let shows = anime.filter { includeAdult || $0.isAdult != true }.map(Self.anime)
        let books = (reading + novels).filter { $0.isVisible(contentFilter: contentFilter ?? .legacy(includeAdult: includeAdult)) }
        let buckets = [shows, books.filter { $0.type != "novel" }.map(Self.reading), books.filter { $0.type == "novel" }.map(Self.reading)]
        var result: [Self] = []
        for index in 0..<(buckets.map(\.count).max() ?? 0) {
            for bucket in buckets where index < bucket.count {
                let value = bucket[index]
                if seen.insert(value.id).inserted { result.append(value) }
            }
        }
        return result
    }
}
