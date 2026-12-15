import Foundation

extension MangaBakaSeries {
    public var allTitles: [String] {
        var seen = Set<String>()
        let names = [title, nativeTitle ?? "", romanizedTitle ?? ""] + titles.map(\.title)
        return names.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

public struct SavedIdentity: Codable, Sendable {
    public let titles: [String]
    public let mangaBaka: Int?
    public let aniList: Int?
    public let mal: Int?

    public init(title: String, link: MangaSourceLinkTarget? = nil, series: MangaBakaSeries? = nil) {
        titles = [title] + (link?.searchTitles ?? []) + (series?.allTitles ?? [])
        mangaBaka = link?.seriesID ?? series?.id
        aniList = series?.anilistID
        mal = series?.malID
    }

    public static func normalize(_ title: String) -> String {
        let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    public static func uniqueMatch(_ title: String, results: MangaBakaPage<MangaBakaSeries>) -> MangaBakaSeries? {
        let key = normalize(title)
        guard !key.isEmpty, !results.hasNext, (results.total ?? 0) <= results.items.count else { return nil }
        let matches = results.items.filter { series in
            series.type != "novel" && series.allTitles.contains { normalize($0) == key }
        }
        guard Set(matches.map(\.id)).count == 1 else { return nil }
        return matches.first
    }

    public enum Match: String, Sendable {
        case duplicate = "Duplicate"
        case possible = "Possible duplicate"
    }
    public struct Pair: Identifiable, Sendable {
        public let first: String
        public let second: String
        public let match: Match
        public var id: String { first + ":" + second }
    }

    /// Compare entries only within the same provider or exact title bucket.
    public static func pairs(_ entries: [String: Self], ignored: Set<String>) -> [Pair] {
        var buckets: [String: [String]] = [:]
        var pairs: [Pair] = []
        for id in entries.keys.sorted() {
            guard let entry = entries[id] else { continue }
            var keys = Set(entry.titles.map(normalize).filter { !$0.isEmpty })
            for (provider, value) in [("mb", entry.mangaBaka), ("al", entry.aniList), ("mal", entry.mal)] {
                if let value, value > 0 { keys.insert(provider + ":" + String(value)) }
            }
            var matches: [String: Match] = [:]
            for key in keys {
                for other in buckets[key] ?? [] {
                    if key.contains(":") { matches[other] = .duplicate }
                    else if matches[other] == nil { matches[other] = .possible }
                }
                buckets[key, default: []].append(id)
            }
            for other in matches.keys.sorted() {
                let pair = Pair(first: other, second: id, match: matches[other] ?? .possible)
                if !ignored.contains(pair.id) { pairs.append(pair) }
            }
        }
        return pairs
    }
}
