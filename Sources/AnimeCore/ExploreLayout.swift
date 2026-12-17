import Foundation

public enum ExploreSurface: String, CaseIterable, Sendable {
    case anime, discovery, grid, reading
    public var storageKey: String { "explore.layout.\(rawValue).v1" }
    /// Manga Explore and the layouts that show manga next to anime.
    public var acceptsFeeds: Bool { self != .anime }
    public static let feedSurfaces: [ExploreSurface] = allCases.filter(\.acceptsFeeds)
    public var catalog: [ExploreCatalogRow] {
        switch self {
        case .anime: return [.spotlight, .trending, .topTen, .studios, .animeGenres, .seasonal, .previousSeason, .topAnime, .upcoming]
        case .discovery: return [.directory, .spotlight, .yourReading, .trending, .topTen, .studios, .animeGenres, .seasonal, .previousSeason, .topAnime, .novels, .manga, .personal, .gems, .upcoming]
        case .grid: return [.directory, .posterWall, .yourReading, .trending, .topTen, .studios, .animeGenres, .seasonal, .previousSeason, .topAnime]
        case .reading: return [.spotlight, .yourReading, .stacks, .personal, .formats, .genres, .readingTrending, .rising, .gems, .popular, .topReading, .newReleases, .recentlyAdded]
        }
    }
    public var defaultRows: [ExploreRow] {
        if self == .anime {
            return [.catalog(.spotlight), .catalog(.trending), .catalog(.seasonal), .catalog(.previousSeason),
                    .catalog(.topAnime), .widget(.seasonCountdown), .catalog(.upcoming)]
        }
        return catalog.map(ExploreRow.catalog)
    }
}

public enum ExploreCatalogRow: String, CaseIterable, Sendable {
    case spotlight, directory, trending, seasonal, previousSeason, topAnime, upcoming
    case novels, manga, personal, gems, posterWall, formats, genres
    case readingTrending, rising, popular, topReading, newReleases, recentlyAdded
    case studios, animeGenres, topTen, yourReading, stacks
    public var title: String {
        switch self {
        case .spotlight: return "Spotlight"
        case .yourReading: return "Your sources"
        case .stacks: return "MangaBaka Stacks"
        case .directory: return "Browse by format"
        case .trending: return "Trending anime"
        case .topTen: return "Top 10 trending anime"
        case .seasonal: return "This season"
        case .previousSeason: return "Previous season"
        case .topAnime: return "Top anime of all time"
        case .upcoming: return "Coming soon"
        case .novels: return "Novels"
        case .manga: return "Manga & manhwa"
        case .personal: return "For your next read"
        case .gems: return "Hidden gems"
        case .posterWall: return "A world of stories"
        case .formats: return "Reading formats"
        case .genres: return "Genres & tags"
        case .readingTrending: return "Trending reads"
        case .rising: return "Rising reads"
        case .popular: return "Popular reads"
        case .topReading: return "Top rated reads"
        case .newReleases: return "New releases"
        case .recentlyAdded: return "Recently added"
        case .studios: return "Animation Studios"
        case .animeGenres: return "Anime Genres"
        }
    }
    public var discoveryCategory: DiscoveryCategory? {
        switch self {
        case .trending, .topTen: return .trending
        case .seasonal: return .seasonal
        case .previousSeason: return .previousSeason
        case .topAnime: return .topRated
        case .upcoming: return .upcoming
        default: return nil
        }
    }
    public var readingShelf: MangaBakaShelf? {
        switch self {
        case .readingTrending: return .trending
        case .rising: return .rising
        case .gems: return .hiddenGems
        case .popular: return .popular
        case .topReading: return .topRated
        case .newReleases: return .newReleases
        case .recentlyAdded: return .recentlyAdded
        default: return nil
        }
    }
    public var supportsCardSize: Bool { self == .studios || self == .animeGenres }
}

public enum ExploreCollectionSize: String, CaseIterable, Codable, Identifiable, Sendable {
    case small, medium, large
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum ExploreRow: Hashable, Identifiable, Sendable {
    /// A saved discovery feed pinned to Explore. Its title comes from the feed.
    case catalog(ExploreCatalogRow), widget(HomeSection), feed(UUID)
    public var id: String {
        switch self {
        case .catalog(let row): return "catalog." + row.rawValue
        case .widget(let section): return "widget." + section.rawValue
        case .feed(let id): return "feed." + id.uuidString.lowercased()
        }
    }
    public var title: String {
        switch self { case .catalog(let row): return row.title; case .widget(let section): return section.title; case .feed: return "Discovery feed" }
    }
    public var feedID: UUID? { if case .feed(let id) = self { return id }; return nil }
    public init?(id: String) {
        let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[0] == "catalog", let row = ExploreCatalogRow(rawValue: parts[1]) { self = .catalog(row) }
        else if parts[0] == "widget", let section = HomeSection(rawValue: parts[1]) { self = .widget(section) }
        else if parts[0] == "feed", let id = UUID(uuidString: parts[1]) { self = .feed(id) }
        else { return nil }
    }
}

/// Explore keeps its own arrangement and widget options. Home is never written.
/// Unadded widgets stay out of the reorder list until the user chooses them.
public struct ExplorePreferences: Equatable, Sendable {
    public let surface: ExploreSurface
    public private(set) var order: [ExploreRow]
    public private(set) var hidden: Set<ExploreRow>
    private var cardSizes: [ExploreCatalogRow: ExploreCollectionSize]
    public var widgetOptions: HomePreferences
    public var visible: [ExploreRow] { order.filter { !hidden.contains($0) } }
    public var hasWidgets: Bool { visible.contains { if case .widget = $0 { return true }; return false } }
    private struct Saved: Codable {
        var version: Int?
        let order: [String]; let hidden: [String]; let widgets: String?
        let cardSizes: [String: String]?
    }
    public init(surface: ExploreSurface, saved: String = "") {
        self.surface = surface
        let data = Data(saved.utf8.prefix(65_537))
        let value = data.count <= 65_536 ? (try? JSONDecoder().decode(Saved.self, from: data)) : nil
        // Upgrade the untouched stock layout, while retaining user arrangements.
        let oldStock = surface == .anime && value?.version == nil && value?.hidden.isEmpty == true &&
            value?.order == surface.catalog.map { ExploreRow.catalog($0).id }
        let usesDefaults = value == nil || oldStock
        var seen = Set<ExploreRow>()
        order = (usesDefaults ? surface.defaultRows : (value?.order ?? []).compactMap(ExploreRow.init(id:))).filter { row in
            if case .catalog(let catalog) = row, !surface.catalog.contains(catalog) { return false }
            if case .feed = row, !surface.acceptsFeeds { return false }
            return seen.insert(row).inserted
        }
        let addsRanking = !order.contains(.catalog(.topTen)) && surface.catalog.contains(.topTen)
        if addsRanking, let index = order.firstIndex(of: .catalog(.trending)) {
            order.insert(.catalog(.topTen), at: index + 1)
            seen.insert(.catalog(.topTen))
        }
        // Add the two reading shortcuts beneath the banner without resetting
        // existing row order, hidden rows, card sizes or widget preferences.
        if surface.catalog.contains(.yourReading), !seen.contains(.catalog(.yourReading)) {
            let anchor: ExploreRow = surface == .grid ? .catalog(.posterWall) : .catalog(.spotlight)
            let index = order.firstIndex(of: anchor).map { $0 + 1 } ?? 0
            order.insert(.catalog(.yourReading), at: index)
            seen.insert(.catalog(.yourReading))
        }
        // Stacks join layouts saved before them under Your sources and the feeds pinned there.
        if surface.catalog.contains(.stacks), !seen.contains(.catalog(.stacks)) {
            let current = order
            var index = [ExploreRow.catalog(.yourReading), .catalog(.spotlight)].compactMap { current.firstIndex(of: $0) }.first.map { $0 + 1 } ?? 0
            while index < order.count, order[index].feedID != nil { index += 1 }
            order.insert(.catalog(.stacks), at: index)
            seen.insert(.catalog(.stacks))
        }
        order += surface.catalog.map(ExploreRow.catalog).filter { seen.insert($0).inserted }
        hidden = Set((value?.hidden ?? []).compactMap(ExploreRow.init(id:))).intersection(order)
        if usesDefaults { hidden.formUnion(order.filter { !surface.defaultRows.contains($0) }) }
        // A previously hidden ranked Trending row stays hidden on upgrade.
        if addsRanking, value?.hidden.contains("catalog.trending") == true { hidden.insert(.catalog(.topTen)) }
        cardSizes = (value?.cardSizes ?? [:]).reduce(into: [:]) { result, entry in
            if let row = ExploreCatalogRow(rawValue: entry.key), row.supportsCardSize, surface.catalog.contains(row),
               let size = ExploreCollectionSize(rawValue: entry.value) { result[row] = size }
        }
        widgetOptions = HomePreferences(saved: value?.widgets)
        if usesDefaults && surface == .anime {
            widgetOptions.setLayout(.banner, for: .seasonCountdown)
        }
    }
    public func cardSize(for row: ExploreCatalogRow) -> ExploreCollectionSize { cardSizes[row] ?? .small }
    public mutating func setCardSize(_ size: ExploreCollectionSize, for row: ExploreCatalogRow) {
        guard row.supportsCardSize, surface.catalog.contains(row) else { return }
        cardSizes[row] = size
    }
    public mutating func setVisible(_ row: ExploreRow, _ shown: Bool) {
        // A feed row is there because it is pinned; hiding it unpins it.
        if case .feed(let id) = row { if shown { pinFeed(id) } else { unpinFeed(id) }; return }
        if !order.contains(row) {
            guard shown, case .widget = row else { return }
            order.append(row)
        }
        if shown { hidden.remove(row) } else { hidden.insert(row) }
    }
    public mutating func addWidget(_ section: HomeSection, copying home: HomePreferences) {
        let row = ExploreRow.widget(section)
        if !order.contains(row) {
            widgetOptions.setSize(home.size(for: section), for: section)
            widgetOptions.setLayout(home.layout(for: section), for: section)
            if section == .featureLinks {
                for (index, shortcut) in home.shortcuts.enumerated() { widgetOptions.setShortcut(shortcut, at: index) }
            }
        }
        setVisible(row, true)
    }
    public mutating func setAllVisible(_ shown: Bool) { hidden = shown ? [] : Set(order.filter { $0.feedID == nil }) }
    /// Pinned feeds on this page, in their place among the rows.
    public var feeds: [UUID] { order.compactMap(\.feedID) }
    /// Pin a feed: it goes under the spotlight and Your sources, where it is seen.
    public mutating func pinFeed(_ id: UUID) {
        guard surface.acceptsFeeds else { return }
        let row = ExploreRow.feed(id)
        hidden.remove(row)
        guard !order.contains(row) else { return }
        let anchors: [ExploreRow] = [.catalog(.yourReading), .catalog(.spotlight), .catalog(.posterWall), .catalog(.directory)]
        let current = order
        let index = anchors.compactMap { current.firstIndex(of: $0) }.first.map { $0 + 1 } ?? 0
        // After any feeds already pinned there, so a new feed doesn't jump ahead of older ones.
        var position = index
        while position < order.count, order[position].feedID != nil { position += 1 }
        order.insert(row, at: position)
    }
    public mutating func unpinFeed(_ id: UUID) { order.removeAll { $0 == .feed(id) }; hidden.remove(.feed(id)) }
    /// Rows to show, given which feeds still exist.
    public func visible(feeds existing: Set<UUID>) -> [ExploreRow] {
        visible.filter { $0.feedID.map(existing.contains) ?? true }
    }
    public mutating func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard !offsets.isEmpty, offsets.allSatisfy({ order.indices.contains($0) }), (0...order.count).contains(destination) else { return }
        let moving = offsets.map { order[$0] }
        var remaining = order.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        remaining.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
        order = remaining
    }
    public mutating func move(_ row: ExploreRow, by offset: Int) {
        guard let index = visible.firstIndex(of: row), visible.indices.contains(index + offset),
              let from = order.firstIndex(of: row), let target = order.firstIndex(of: visible[index + offset]) else { return }
        move(fromOffsets: IndexSet(integer: from), toOffset: offset < 0 ? target : target + 1)
    }
    public var saved: String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let sizes = Dictionary(uniqueKeysWithValues: cardSizes.map { ($0.key.rawValue, $0.value.rawValue) })
        let value = Saved(version: 2, order: order.map(\.id), hidden: hidden.map(\.id).sorted(), widgets: widgetOptions.saved, cardSizes: sizes)
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
