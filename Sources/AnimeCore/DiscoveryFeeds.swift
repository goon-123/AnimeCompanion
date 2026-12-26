import Foundation

/// A saved Manga Discovery search: every genre, tag, exclusion, filter and sort,
/// stored without MangaBaka's display metadata so it survives catalog changes.
public struct DiscoveryFeedQuery: Codable, Hashable, Sendable {
    public struct Genre: Codable, Hashable, Sendable { public let value: String; public let label: String }
    public struct Tag: Codable, Hashable, Sendable { public let id: Int?; public let name: String; public let path: String }
    public struct Publisher: Codable, Hashable, Sendable { public let id: Int?; public let name: String }
    public var shelf: String
    public var format: String?
    public var text: String
    public var status: String?
    public var genres: [Genre]
    public var tags: [Tag]
    public var excludedTags: [Tag]
    public var contentRatings: [String]
    public var publisher: Publisher?

    public init(_ query: MangaBakaQuery) {
        shelf = query.shelf == .recommended ? MangaBakaShelf.popular.rawValue : query.shelf.rawValue
        format = query.format?.rawValue
        text = String(query.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        status = query.status
        genres = query.genres.map { Genre(value: $0.value, label: $0.label) }
        tags = query.tags.map { Tag(id: $0.id, name: $0.name, path: $0.path) }
        excludedTags = query.excludedTags.map { Tag(id: $0.id, name: $0.name, path: $0.path) }
        contentRatings = MangaBakaContentRating.allCases.filter(query.contentRatings.contains).map(\.rawValue)
        publisher = query.publisher.map { Publisher(id: $0.id, name: $0.name) }
    }

    /// The live query. Unknown values from a newer app are dropped, not guessed.
    public var query: MangaBakaQuery {
        let shelf = MangaBakaShelf(rawValue: self.shelf).flatMap { $0 == .recommended ? nil : $0 } ?? .popular
        return MangaBakaQuery(shelf: shelf, format: format.flatMap(MangaBakaFormat.init(rawValue:)), text: text, status: status,
            genres: genres.map { MangaBakaGenre(value: $0.value, label: $0.label) },
            tags: tags.map { MangaBakaTag(id: $0.id, name: $0.name, path: $0.path) },
            excludedTags: excludedTags.map { MangaBakaTag(id: $0.id, name: $0.name, path: $0.path) },
            contentRatings: Set(contentRatings.compactMap(MangaBakaContentRating.init(rawValue:))),
            publisher: publisher.map { MangaBakaPublisher(id: $0.id, name: $0.name) })
    }

    /// Short labels for chips: what is included first, then what is left out.
    public var chips: [String] {
        let live = query
        var values: [String] = []
        if let format = live.format { values.append(format.label) }
        values += genres.map(\.label) + tags.map { MangaBakaTag(id: $0.id, name: $0.name).label }
        if let publisher { values.append(publisher.name) }
        if let status = live.status { values.append(PublicationStatus(name: status).label) }
        values += live.contentRatings.sorted { $0.rawValue < $1.rawValue }.map(\.label)
        if !text.isEmpty { values.append("“\(text)”") }
        values += excludedTags.map { "Not " + MangaBakaTag(id: $0.id, name: $0.name).label }
        return values
    }

    /// The sort a feed uses. Searching by text is always by relevance.
    public var sortLabel: String { text.isEmpty ? query.shelf.label : "Relevance" }

    /// A starting name, so saving takes one tap: "Action & Cultivation".
    public var suggestedName: String {
        let live = query
        let named = genres.map(\.label) + tags.map { MangaBakaTag(id: $0.id, name: $0.name).label }
        if !named.isEmpty {
            let base = named.prefix(2).joined(separator: " & ")
            return live.format.map { base + " " + $0.label } ?? base
        }
        if let publisher { return publisher.name }
        if !text.isEmpty { return text.capitalized }
        if let format = live.format { return live.shelf == .popular ? format.label : live.shelf.label + " · " + format.label }
        return live.shelf.label
    }

    /// Whether the saved search narrows the catalog at all.
    public var isEmpty: Bool { query.filterCount == 0 && text.isEmpty && query.shelf == .popular }
}

public enum DiscoveryFeedStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case carousel, shelf, grid, featured, compact
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .carousel: return "Carousel"
        case .shelf: return "Cover strip"
        case .grid: return "Grid"
        case .featured: return "Featured card"
        case .compact: return "Compact card"
        }
    }
    public var detail: String {
        switch self {
        case .carousel: return "A row of covers to swipe through."
        case .shelf: return "Small covers in a low strip, without titles."
        case .grid: return "A tidy grid of small covers."
        case .featured: return "A large card with a cover collage."
        case .compact: return "One slim row that opens the feed."
        }
    }
    public var symbol: String {
        switch self {
        case .carousel: return "rectangle.split.3x1"
        case .shelf: return "square.stack.3d.down.right"
        case .grid: return "square.grid.3x2"
        case .featured: return "rectangle.stack"
        case .compact: return "rectangle"
        }
    }
}

/// Named accents, so a feed looks right in every theme instead of storing raw colors.
public enum DiscoveryFeedAccent: String, Codable, CaseIterable, Identifiable, Sendable {
    case mint, teal, sky, indigo, violet, pink, rose, orange, amber, lime
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    /// sRGB components for the app to turn into a color.
    public var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .mint: return (0.24, 0.84, 0.70)
        case .teal: return (0.19, 0.69, 0.78)
        case .sky: return (0.35, 0.67, 0.98)
        case .indigo: return (0.40, 0.43, 0.95)
        case .violet: return (0.64, 0.43, 0.96)
        case .pink: return (0.96, 0.40, 0.70)
        case .rose: return (0.95, 0.33, 0.40)
        case .orange: return (0.98, 0.55, 0.24)
        case .amber: return (0.98, 0.76, 0.22)
        case .lime: return (0.60, 0.85, 0.28)
        }
    }
}

public struct DiscoveryFeed: Codable, Hashable, Identifiable, Sendable {
    public static let symbols = [
        "sparkles", "flame.fill", "bolt.fill", "moon.stars.fill", "crown.fill", "diamond.fill", "heart.fill", "star.fill",
        "book.fill", "wand.and.stars", "theatermasks.fill", "shield.fill", "mountain.2.fill", "leaf.fill", "tornado",
        "clock.fill", "trophy.fill", "eye.fill", "drop.fill", "snowflake", "sun.max.fill", "pawprint.fill", "globe.asia.australia.fill", "music.note"
    ]
    public static let nameLimit = 40
    public let id: UUID
    public var name: String
    public var symbol: String
    public var accent: DiscoveryFeedAccent
    public var query: DiscoveryFeedQuery
    public var style: DiscoveryFeedStyle
    public var favorite: Bool
    /// Leave out series already in the local library or the MangaBaka library.
    public var excludeLibrary: Bool
    public var created: Date

    public init(id: UUID = UUID(), name: String, symbol: String = "sparkles", accent: DiscoveryFeedAccent = .mint,
                query: DiscoveryFeedQuery, style: DiscoveryFeedStyle = .carousel, favorite: Bool = false,
                excludeLibrary: Bool = false, created: Date = Date()) {
        self.id = id
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = String((trimmed.isEmpty ? query.suggestedName : trimmed).prefix(Self.nameLimit))
        self.symbol = Self.symbols.contains(symbol) ? symbol : "sparkles"
        self.accent = accent; self.query = query; self.style = style
        self.favorite = favorite; self.excludeLibrary = excludeLibrary; self.created = created
    }
    private enum CodingKeys: String, CodingKey { case id, name, symbol, accent, query, style, favorite, excludeLibrary, created }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A feed from a newer app keeps working: unknown looks fall back to defaults.
        self.init(id: try c.decode(UUID.self, forKey: .id), name: (try? c.decode(String.self, forKey: .name)) ?? "",
            symbol: (try? c.decode(String.self, forKey: .symbol)) ?? "sparkles",
            accent: (try? c.decode(DiscoveryFeedAccent.self, forKey: .accent)) ?? .mint,
            query: try c.decode(DiscoveryFeedQuery.self, forKey: .query),
            style: (try? c.decode(DiscoveryFeedStyle.self, forKey: .style)) ?? .carousel,
            favorite: (try? c.decode(Bool.self, forKey: .favorite)) ?? false,
            excludeLibrary: (try? c.decode(Bool.self, forKey: .excludeLibrary)) ?? false,
            created: (try? c.decode(Date.self, forKey: .created)) ?? Date(timeIntervalSince1970: 0))
    }

    /// Feeds that suggest what they can be, before anything is saved.
    public static func examples(genres: [MangaBakaGenre], tags: [MangaBakaTag]) -> [DiscoveryFeed] {
        func genre(_ names: [String]) -> [MangaBakaGenre] {
            names.compactMap { name in genres.first { $0.value.caseInsensitiveCompare(name) == .orderedSame || $0.label.caseInsensitiveCompare(name) == .orderedSame } }
        }
        func tag(_ names: [String]) -> [MangaBakaTag] {
            names.compactMap { name in tags.first { $0.name.caseInsensitiveCompare(name) == .orderedSame || $0.label.caseInsensitiveCompare(name) == .orderedSame } }
        }
        var values: [DiscoveryFeed] = []
        let power = MangaBakaQuery(genres: genre(["Action"]), tags: tag(["Cultivation", "Overpowered Protagonist", "Overpowered Main Character"]))
        if !power.genres.isEmpty || !power.tags.isEmpty {
            values.append(.init(name: "Power & Progression", symbol: "bolt.fill", accent: .orange, query: .init(power), style: .featured))
        }
        values.append(.init(name: "Hidden Gems", symbol: "diamond.fill", accent: .violet, query: .init(MangaBakaQuery(shelf: .hiddenGems))))
        let dark = MangaBakaQuery(genres: genre(["Psychological", "Fantasy"]), tags: tag(["Survival", "Dark Fantasy"]))
        if !dark.genres.isEmpty || !dark.tags.isEmpty {
            values.append(.init(name: "Dark Fantasy", symbol: "moon.stars.fill", accent: .indigo, query: .init(dark)))
        }
        values.append(.init(name: "Recently Released Manhwa", symbol: "clock.fill", accent: .sky,
                            query: .init(MangaBakaQuery(shelf: .newReleases, format: .manhwa)), style: .grid))
        return values
    }
}

/// Every saved feed, in the order the person arranged them.
public struct DiscoveryFeeds: Equatable, Sendable {
    public static let storageKey = "discovery.feeds.v1"
    public static let limit = 40
    public private(set) var items: [DiscoveryFeed]

    public init(items: [DiscoveryFeed] = []) {
        var seen = Set<UUID>()
        self.items = Array(items.filter { seen.insert($0.id).inserted }.prefix(Self.limit))
    }
    public init(saved: String?) {
        guard let data = saved?.data(using: .utf8), data.count <= 1_000_000,
              let values = try? JSONDecoder().decode([DiscoveryFeed].self, from: data) else { self.init(); return }
        self.init(items: values)
    }
    public var saved: String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return String(decoding: (try? encoder.encode(items)) ?? Data("[]".utf8), as: UTF8.self)
    }
    public subscript(id: UUID) -> DiscoveryFeed? { items.first { $0.id == id } }
    public var favorites: [DiscoveryFeed] { items.filter(\.favorite) }
    public var others: [DiscoveryFeed] { items.filter { !$0.favorite } }
    /// Favorites first, each group in the saved order.
    public var arranged: [DiscoveryFeed] { favorites + others }
    public var isFull: Bool { items.count >= Self.limit }

    @discardableResult public mutating func add(_ feed: DiscoveryFeed) -> Bool {
        guard !isFull, self[feed.id] == nil else { return false }
        items.append(feed); return true
    }
    public mutating func update(_ feed: DiscoveryFeed) {
        guard let index = items.firstIndex(where: { $0.id == feed.id }) else { return }
        items[index] = DiscoveryFeed(id: feed.id, name: feed.name, symbol: feed.symbol, accent: feed.accent, query: feed.query,
            style: feed.style, favorite: feed.favorite, excludeLibrary: feed.excludeLibrary, created: feed.created)
    }
    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    /// A suggested name with a number behind it when a feed has that name already.
    public func unusedName(_ name: String) -> String {
        let base = String(name.prefix(DiscoveryFeed.nameLimit))
        var result = base, number = 2
        while items.contains(where: { $0.name == result }) {
            let end = " \(number)"
            result = base.prefix(DiscoveryFeed.nameLimit - end.count) + end; number += 1
        }
        return result
    }
    /// A copy right after the original, named so the two can be told apart.
    @discardableResult public mutating func duplicate(_ id: UUID, now: Date = Date()) -> DiscoveryFeed? {
        guard !isFull, let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        let original = items[index]
        let base = String(original.name.prefix(DiscoveryFeed.nameLimit - 7))
        var name = base + " copy", number = 2
        while items.contains(where: { $0.name == name }) { name = base + " copy \(number)"; number += 1 }
        let copy = DiscoveryFeed(name: name, symbol: original.symbol, accent: original.accent, query: original.query,
            style: original.style, favorite: false, excludeLibrary: original.excludeLibrary, created: now)
        items.insert(copy, at: index + 1)
        return copy
    }
    public mutating func setFavorite(_ id: UUID, _ favorite: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].favorite = favorite
    }
    /// Reorder within one group (favorites or the rest), as each group is listed.
    public mutating func move(favorites: Bool, fromOffsets offsets: IndexSet, toOffset destination: Int) {
        var group = items.filter { $0.favorite == favorites }
        guard !offsets.isEmpty, offsets.allSatisfy(group.indices.contains), (0...group.count).contains(destination) else { return }
        let moving = offsets.map { group[$0] }
        group = group.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        group.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
        var iterator = group.makeIterator()
        items = items.map { $0.favorite == favorites ? iterator.next()! : $0 }
    }
}

/// The last results a feed showed, kept so it opens instantly and offline.
public struct DiscoveryFeedSnapshot: Codable, Sendable {
    public let feedID: UUID
    /// The request the results answer. A changed feed never shows stale results.
    public let signature: String
    public let date: Date
    /// MangaBaka's own response, decoded the same way as a live one.
    public let data: Data
    /// Series that were not in the previous results.
    public let fresh: [Int]
    public init(feedID: UUID, signature: String, date: Date, data: Data, fresh: [Int]) {
        self.feedID = feedID; self.signature = signature; self.date = date; self.data = data; self.fresh = fresh
    }
    public func series() throws -> [MangaBakaSeries] {
        try JSONDecoder().decode(MangaBakaPage<MangaBakaSeries>.self, from: data).items
    }
    /// Newly listed series, given the earlier results.
    public static func fresh(_ current: [Int], previous: [Int]?) -> [Int] {
        guard let previous, !previous.isEmpty else { return [] }
        let known = Set(previous)
        return current.filter { !known.contains($0) }
    }
}

public enum DiscoveryFeedResults {
    /// Results are refreshed in the background once they are this old.
    public static let staleAfter: TimeInterval = 30 * 60
    public static let previewLimit = 18

    /// What the feed shows: the content settings, its own ratings, and, when asked,
    /// without series the person already has. Order and duplicates are handled here.
    public static func visible(_ series: [MangaBakaSeries], feed: DiscoveryFeed, contentFilter: MangaBakaContentFilter,
                               library: DiscoveryLibrary = .init()) -> [MangaBakaSeries] {
        let query = feed.query.query
        var seen = Set<Int>()
        return series.filter { item in
            guard seen.insert(item.id).inserted, query.includes(item, contentFilter: contentFilter) else { return false }
            return !feed.excludeLibrary || !library.contains(item)
        }
    }
}

/// The series a person already has, by MangaBaka ID or by title for unlinked saves.
public struct DiscoveryLibrary: Equatable, Sendable {
    public let ids: Set<Int>
    public let titleKeys: Set<String>
    public init(ids: Set<Int> = [], titles: [String] = []) {
        self.ids = ids
        titleKeys = Set(titles.map(SeriesMatcher.romanizedKey).filter { $0.count >= 3 })
    }
    public var isEmpty: Bool { ids.isEmpty && titleKeys.isEmpty }
    public func contains(_ series: MangaBakaSeries) -> Bool {
        if ids.contains(series.id) { return true }
        guard !titleKeys.isEmpty else { return false }
        return series.searchTitles.contains { titleKeys.contains(SeriesMatcher.romanizedKey($0)) }
    }
}

extension DiscoveryFeedQuery {
    /// Identifies the results this query and content setting produce, without the date,
    /// so a "new releases" feed keeps its cached results from one day to the next.
    public func signature(contentFilter: MangaBakaContentFilter, limit: Int) -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let body = String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self)
        return body + "|" + contentFilter.saved + "|\(limit)"
    }
}

/// Feed results on disk, one small file per feed, outside device backups.
public struct DiscoveryFeedCache: Sendable {
    private let persistence = AppDataSession()
    private let directory: URL
    public static let maximumBytes = 2_000_000
    public init(directory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        .appendingPathComponent("DiscoveryFeeds", isDirectory: true)) {
        self.directory = directory
    }
    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString.lowercased() + ".json") }
    public func load(_ id: UUID) -> DiscoveryFeedSnapshot? {
        let url = file(id)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.maximumBytes,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(DiscoveryFeedSnapshot.self, from: data),
              snapshot.feedID == id, (try? snapshot.series()) != nil else { return nil }
        return snapshot
    }
    public func save(_ snapshot: DiscoveryFeedSnapshot) throws {
        let bytes = try JSONEncoder().encode(snapshot)
        guard bytes.count <= Self.maximumBytes else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try persistence.write(bytes, to: file(snapshot.feedID), options: .atomic)
    }
    public func remove(_ id: UUID) { try? FileManager.default.removeItem(at: file(id)) }
    /// Drop results for feeds that no longer exist.
    public func prune(keeping ids: Set<UUID>) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        let kept = Set(ids.map { $0.uuidString.lowercased() + ".json" })
        for url in files where url.pathExtension == "json" && !kept.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
