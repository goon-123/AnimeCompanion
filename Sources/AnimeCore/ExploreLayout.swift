import Foundation

public enum ExploreSurface: String, CaseIterable, Sendable {
    case anime, discovery, grid, reading
    /// The iPhone's two pages. iPad keeps `anime` and `reading`, and the pins of feeds.
    case phoneAnime, phoneReading
    public var storageKey: String { "explore.layout.\(rawValue).v1" }
    /// Manga Explore and the layouts that show manga next to anime.
    public var acceptsFeeds: Bool { self != .anime && !isPhone }
    public var isPhone: Bool { self == .phoneAnime || self == .phoneReading }
    /// Feeds are names inside For you here, not rows of their own.
    public var feedsInForYou: Bool { self == .reading || self == .phoneReading }
    /// The page this one was arranged as before the iPhone had its own.
    public var shared: ExploreSurface {
        switch self { case .phoneAnime: return .anime; case .phoneReading: return .reading; default: return self }
    }
    public static let feedSurfaces: [ExploreSurface] = allCases.filter(\.acceptsFeeds)
    public var catalog: [ExploreCatalogRow] {
        switch self {
        case .anime: return [.spotlight, .trending, .topTen, .studios, .animeGenres, .seasonal, .previousSeason, .topAnime, .upcoming]
        case .discovery: return [.directory, .spotlight, .yourReading, .trending, .topTen, .studios, .animeGenres, .seasonal, .previousSeason, .topAnime, .novels, .manga, .personal, .gems, .upcoming]
        case .grid: return [.directory, .posterWall, .yourReading, .trending, .topTen, .studios, .animeGenres, .seasonal, .previousSeason, .topAnime]
        case .reading: return [.spotlight, .yourReading, .stacks, .personal, .formats, .genres, .readingTrending, .rising, .gems, .popular, .topReading, .newReleases, .recentlyAdded]
        case .phoneAnime: return [.spotlight, .animeFormats, .topTen, .seasonal, .upcoming, .topAnime, .trending, .previousSeason, .animeGenres, .studios]
        case .phoneReading: return [.formats, .stacks, .yourReading, .personal, .readingTrending, .newReleases, .popular, .topReading, .rising, .recentlyAdded, .gems, .genres]
        }
    }
    /// iPad's anime and manga page open with one large picture, above their rows.
    public var hasPicture: Bool { self == .anime || self == .reading }
    /// MangaBaka's lists that stand next to each other are tabs over one set of covers.
    public var groupsLists: Bool { hasPicture || self == .phoneReading }
    /// Pages with a large picture on top, which can be turned off. On iPhone only the anime page.
    public var offersPicture: Bool { hasPicture || self == .phoneAnime }
    /// The arrangement of a page nobody changed, with the rows it leaves out.
    public var defaultOrder: [ExploreRow] {
        switch self {
        case .anime:
            return [.catalog(.spotlight), .widget(.seasonCountdown), .catalog(.topTen), .catalog(.trending), .catalog(.seasonal), .catalog(.upcoming),
                    .catalog(.previousSeason), .catalog(.topAnime), .catalog(.studios), .catalog(.animeGenres)]
        case .reading:
            return [.spotlight, .personal, .yourReading, .rising, .popular, .topReading, .newReleases, .recentlyAdded, .gems, .readingTrending,
                    .stacks, .formats, .genres].map(ExploreRow.catalog)
        case .phoneAnime:
            var rows = catalog.map(ExploreRow.catalog)
            rows.insert(.widget(.seasonCountdown), at: 4)
            return rows
        case .discovery, .grid, .phoneReading: return catalog.map(ExploreRow.catalog)
        }
    }
    /// Trending stays off until it is asked for: the picture and the Top 10 show
    /// it already. The iPhone's anime page starts with fewer rows.
    public var defaultHidden: Set<ExploreRow> {
        switch self {
        case .anime: return [.catalog(.trending)]
        case .phoneAnime: return [.catalog(.trending), .catalog(.previousSeason)]
        case .discovery, .grid, .reading, .phoneReading: return []
        }
    }
    public var defaultRows: [ExploreRow] { defaultOrder.filter { !defaultHidden.contains($0) } }
    /// What a row is called on this page. The iPhone names its lists like their tabs.
    public func title(_ row: ExploreRow) -> String {
        if self == .reading, row == .catalog(.personal) { return "For you and feeds" }
        guard isPhone, case .catalog(let catalog) = row else { return row.title }
        if let shelf = catalog.readingShelf { return shelf.word }
        return catalog == .personal ? "For you and feeds" : (catalog == .trending ? "Trending this week" : row.title)
    }
    /// What earlier versions saved for a page nobody arranged.
    fileprivate func isEarlierDefault(order: [String], hidden: Set<String>) -> Bool {
        switch self {
        case .anime:
            // Build 128 and before saved every row, all shown.
            if order == catalog.map({ ExploreRow.catalog($0).id }) { return hidden.isEmpty }
            return order == ["catalog.spotlight", "catalog.trending", "catalog.topTen", "catalog.seasonal", "catalog.previousSeason", "catalog.topAnime",
                             "widget.seasonCountdown", "catalog.upcoming", "catalog.studios", "catalog.animeGenres"]
                && hidden == ["catalog.topTen", "catalog.studios", "catalog.animeGenres"]
        case .reading: return hidden.isEmpty && order == catalog.map { ExploreRow.catalog($0).id }
        case .discovery, .grid, .phoneAnime, .phoneReading: return false
        }
    }
}

public enum ExploreCatalogRow: String, CaseIterable, Sendable {
    case spotlight, directory, trending, seasonal, previousSeason, topAnime, upcoming
    case novels, manga, personal, gems, posterWall, formats, genres
    case readingTrending, rising, popular, topReading, newReleases, recentlyAdded
    case studios, animeGenres, topTen, yourReading, stacks, animeFormats
    public var title: String {
        switch self {
        case .spotlight: return "Picture on top"
        case .yourReading: return "Your sources"
        case .stacks: return "Stacks"
        case .directory: return "Browse by format"
        case .trending: return "Trending anime"
        case .topTen: return "Top 10 this week"
        case .seasonal: return "This season"
        case .previousSeason: return "Last season"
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
        case .studios: return "Animation studios"
        case .animeGenres: return "Genres"
        case .animeFormats: return "Kinds of shows"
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

/// Rows that share one place on a page: reading lists standing next to each
/// other become tabs, and formats and genres stand under one heading.
public struct ExploreBlock: Hashable, Identifiable, Sendable {
    public let rows: [ExploreRow]
    public var id: String { rows.first?.id ?? "" }
    public var shelves: [MangaBakaShelf] {
        rows.compactMap { row in
            guard case .catalog(let catalog) = row else { return nil }
            return catalog.readingShelf
        }
    }
    public init(_ rows: [ExploreRow]) { self.rows = rows }
    fileprivate func takes(_ row: ExploreRow, pairsGenres: Bool) -> Bool {
        guard case .catalog(let next) = row, case .catalog(let last)? = rows.last else { return false }
        if next.readingShelf != nil { return last.readingShelf != nil }
        return pairsGenres && Set([next, last]) == [.formats, .genres] && rows.count == 1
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
        // A page nobody arranged takes the current default. An arranged one keeps
        // its rows, order and choices; feeds pinned to either stay pinned.
        let keptFeeds = (value?.order ?? []).compactMap(ExploreRow.init(id:)).filter { $0.feedID != nil && surface.acceptsFeeds }
        let untouched = value.map { value in
            (value.version ?? 1) < 3 && (value.cardSizes ?? [:]).isEmpty &&
                surface.isEarlierDefault(order: value.order.filter { !$0.hasPrefix("feed.") }, hidden: Set(value.hidden))
        } ?? true
        let usesDefaults = untouched
        var seen = Set<ExploreRow>()
        order = (usesDefaults ? surface.defaultOrder : (value?.order ?? []).compactMap(ExploreRow.init(id:))).filter { row in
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
        // The picture came back to the iPhone's anime page after build 245.
        if surface == .phoneAnime, seen.insert(.catalog(.spotlight)).inserted { order.insert(.catalog(.spotlight), at: 0) }
        order += surface.catalog.map(ExploreRow.catalog).filter { seen.insert($0).inserted }
        // Up to build 248 the iPhone had a row for each list. They are tabs in one
        // place since, where the first one stood, and none of them has to be left out.
        let gathersLists = surface == .phoneReading && !usesDefaults && (value?.version ?? 1) < 4
        hidden = usesDefaults ? surface.defaultHidden : Set((value?.hidden ?? []).compactMap(ExploreRow.init(id:))).intersection(order)
        // A previously hidden ranked Trending row stays hidden on upgrade.
        if addsRanking, !usesDefaults, value?.hidden.contains("catalog.trending") == true { hidden.insert(.catalog(.topTen)) }
        cardSizes = (value?.cardSizes ?? [:]).reduce(into: [:]) { result, entry in
            if let row = ExploreCatalogRow(rawValue: entry.key), row.supportsCardSize, surface.catalog.contains(row),
               let size = ExploreCollectionSize(rawValue: entry.value) { result[row] = size }
        }
        widgetOptions = HomePreferences(saved: value?.widgets, mergesCompanion: false)
        if usesDefaults && surface.shared == .anime {
            widgetOptions.setLayout(.compact, for: .seasonCountdown)
        }
        if gathersLists { gatherLists() }
        if usesDefaults { for feed in keptFeeds { if let id = feed.feedID { pinFeed(id) } } }
    }
    private mutating func gatherLists() {
        let lists = surface.catalog.filter { $0.readingShelf != nil }.map(ExploreRow.catalog)
        guard let first = visible.first(where: lists.contains), let index = order.firstIndex(of: first) else { return }
        let place = order[..<index].filter { !lists.contains($0) }.count
        order.removeAll(where: lists.contains)
        order.insert(contentsOf: lists, at: place)
        hidden.subtract([.catalog(.rising), .catalog(.gems)])
    }
    /// The iPhone's page for someone who had arranged the shared one: the widgets
    /// they added and the rows they hid come along. Nil when nothing would change.
    public static func phone(_ surface: ExploreSurface, from shared: ExplorePreferences) -> ExplorePreferences? {
        var value = ExplorePreferences(surface: surface)
        let start = value
        for row in shared.order {
            switch row {
            case .widget(let section):
                if value.order.contains(row) { value.setVisible(row, !shared.hidden.contains(row)); continue }
                guard !shared.hidden.contains(row) else { continue }
                value.addWidget(section, copying: shared.widgetOptions)
            case .catalog(let catalog):
                if shared.hidden.contains(row), !shared.surface.defaultHidden.contains(row) { value.setVisible(row, false) }
                if catalog.supportsCardSize { value.setCardSize(shared.cardSize(for: catalog), for: catalog) }
            case .feed: continue
            }
        }
        value.cardSizes = value.cardSizes.filter { $0.value != .small }
        return value == start ? nil : value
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
            widgetOptions.copyOptions(section, from: home)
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
    /// Puts every feed inside For you, which then has to be on the page.
    public mutating func gatherFeeds(_ ids: [UUID]) {
        ids.forEach { pinFeed($0) }
        if !feeds.isEmpty, surface.feedsInForYou { setVisible(.catalog(.personal), true) }
    }
    public mutating func unpinFeed(_ id: UUID) { order.removeAll { $0 == .feed(id) }; hidden.remove(.feed(id)) }
    /// Whether one large title opens the page.
    public var showsPicture: Bool { visible.contains(.catalog(.spotlight)) }
    /// What stands below the picture, in order, given which feeds still exist.
    public func blocks(feeds existing: Set<UUID>) -> [ExploreBlock] {
        visible(feeds: existing).filter { $0 != .catalog(.spotlight) }.reduce(into: []) { blocks, row in
            if let last = blocks.last, last.takes(row, pairsGenres: surface.hasPicture) { blocks[blocks.count - 1] = ExploreBlock(last.rows + [row]) }
            else { blocks.append(ExploreBlock([row])) }
        }
    }
    /// Moves everything in a block past the block before or after it.
    public mutating func move(_ block: ExploreBlock, by offset: Int, feeds existing: Set<UUID>) {
        let blocks = self.blocks(feeds: existing)
        guard offset != 0, let index = blocks.firstIndex(of: block), blocks.indices.contains(index + offset) else { return }
        let neighbor = blocks[index + offset]
        var remaining = order.filter { !block.rows.contains($0) }
        let place = offset < 0 ? neighbor.rows.first.flatMap(remaining.firstIndex(of:)) : neighbor.rows.last.flatMap(remaining.firstIndex(of:)).map { $0 + 1 }
        guard let place else { return }
        remaining.insert(contentsOf: block.rows, at: place)
        order = remaining
    }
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
        let value = Saved(version: 4, order: order.map(\.id), hidden: hidden.map(\.id).sorted(), widgets: widgetOptions.saved, cardSizes: sizes)
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
