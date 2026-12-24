import Foundation

public enum HomeSection: String, CaseIterable, Identifiable, Sendable {
    case greeting, search, featureLinks, welcome, syncStatus
    case weekly, news, community, watching, reading, airing, shortcuts
    case today, catchUp, libraryStats, planned, randomPick, savedNews
    case seasonSpotlight, nextEpisode, watchlistBanners
    case seasonCountdown, nextSeason, returningSeries, tonightPick, hallOfFame
    case trendingAnime, trendingAnimePlain
    case newChapters, activity
    /// Every widget people can add, in the order Home comes in: what to go on
    /// with, today, then the rest. `shortcuts` ("Your companion") joined Quick
    /// access; it stays readable for Explore layouts that already show it.
    public static let allCases: [HomeSection] = [
        .greeting, .watching, .reading, .welcome, .syncStatus, .featureLinks,
        .weekly, .nextEpisode, .newChapters, .tonightPick, .news, .community, .activity, .libraryStats,
        .search, .airing, .today, .catchUp, .planned, .randomPick, .savedNews,
        .seasonSpotlight, .watchlistBanners, .seasonCountdown, .nextSeason, .returningSeries, .hallOfFame,
        .trendingAnime, .trendingAnimePlain,
    ]
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .greeting: return "Greeting & date"
        case .search: return "Search"
        case .featureLinks: return "Quick access"
        case .welcome: return "Welcome & setup"
        case .syncStatus: return "Library sync status"
        case .weekly: return "Airing this week"
        case .news: return "Headlines"
        case .community: return "Community"
        case .watching: return "Continue watching"
        case .reading: return "Continue reading"
        case .airing: return "Up next"
        case .shortcuts: return "Your companion"
        case .today: return "Airing today"
        case .catchUp: return "Catch up"
        case .libraryStats: return "Library numbers"
        case .planned: return "Plan to watch"
        case .randomPick: return "Pick something for me"
        case .savedNews: return "Saved stories"
        case .seasonSpotlight: return "Seasonal spotlight"
        case .nextEpisode: return "Next episode"
        case .watchlistBanners: return "From your watchlist"
        case .seasonCountdown: return "Next season countdown"
        case .nextSeason: return "Next season premieres"
        case .returningSeries: return "Returning favorites"
        case .tonightPick: return "Tonight’s pick"
        case .hallOfFame: return "Your hall of fame"
        case .trendingAnime: return "Top 10 trending anime"
        case .trendingAnimePlain: return "Trending anime"
        case .newChapters: return "New chapters"
        case .activity: return "Activity"
        }
    }
    public var symbol: String {
        switch self {
        case .greeting: return "sun.max"
        case .search: return "magnifyingglass"
        case .featureLinks: return "square.grid.2x2"
        case .welcome: return "sparkles"
        case .syncStatus: return "arrow.triangle.2.circlepath"
        case .today: return "calendar.badge.clock"
        case .catchUp: return "play.rectangle.on.rectangle"
        case .libraryStats: return "chart.bar"
        case .planned: return "bookmark"
        case .randomPick: return "shuffle"
        case .savedNews: return "bookmark.square"
        case .seasonSpotlight: return "sparkles.rectangle.stack"
        case .nextEpisode: return "timer"
        case .watchlistBanners: return "rectangle.stack"
        case .seasonCountdown: return "calendar.badge.clock"
        case .nextSeason: return "sunrise.fill"
        case .returningSeries: return "arrow.clockwise"
        case .tonightPick: return "moon.stars.fill"
        case .hallOfFame: return "trophy.fill"
        case .trendingAnime: return "chart.line.uptrend.xyaxis"
        case .trendingAnimePlain: return "flame"
        case .newChapters: return "book.pages"
        case .activity: return "chart.bar.xaxis"
        case .watching: return "play.circle"; case .reading: return "book"
        case .weekly, .airing: return "calendar"; case .news: return "newspaper"; case .community: return "bubble.left.and.bubble.right"; case .shortcuts: return "square.grid.2x2" }
    }
    public var detail: String {
        switch self {
        case .greeting: return "A greeting and today’s date at the top of Home."
        case .search: return "A search bar on the page. The search button at the top is always there."
        case .featureLinks: return "Your shortcuts as icons. Choose which ones and in what order."
        case .welcome: return "Account setup when no library is connected."
        case .syncStatus: return "Library loading, sync errors and retry actions."
        case .weekly: return "Seven days of releases from your library."
        case .news: return "Latest headlines from your selected publishers."
        case .community: return "Anime conversations and episode discussions."
        case .watching: return "Resume anime from your watching list."
        case .reading: return "The chapter and page you stopped on, ready to resume."
        case .airing: return "Episodes that haven't aired yet, with countdowns."
        case .shortcuts: return "Reading sources, recommendations and settings."
        case .today: return "Today's original and English dub releases for your shows."
        case .catchUp: return "Episodes already out that you haven't watched."
        case .libraryStats: return "A quick look at your anime and reading libraries."
        case .planned: return "Titles saved to your AniList plan-to-watch list."
        case .randomPick: return "Shuffle your released plan-to-watch titles for an idea."
        case .savedNews: return "Return to articles you bookmarked in News."
        case .seasonSpotlight: return "Wide artwork banners for this season's popular anime."
        case .nextEpisode: return "A live countdown and artwork for your next original broadcast."
        case .watchlistBanners: return "A cinematic shelf of the shows you're currently watching."
        case .seasonCountdown: return "A cinematic countdown to the next anime season, with a live clock and lineup artwork."
        case .nextSeason: return "Discover next season’s popular premieres and their announced dates."
        case .returningSeries: return "Next-season sequels connected to your library, plus premieres you already saved."
        case .tonightPick: return "An artwork-led daily pick from released episodes and your plan-to-watch list."
        case .hallOfFame: return "Celebrate completed anime, ranked by your own AniList scores."
        case .trendingAnime: return "Ten trending anime with small ranking badges below the artwork."
        case .trendingAnimePlain: return "The original anime poster shelf, without ranking numbers."
        case .newChapters: return "Saved series with chapters after the last one you read."
        case .activity: return "Chapters and episodes you finished in the last seven days."
        }
    }
    /// Not on Home until someone adds them.
    public static let optionalWidgets: Set<Self> = [.search, .airing, .today, .catchUp, .planned, .randomPick, .savedNews, .seasonSpotlight, .watchlistBanners, .seasonCountdown, .nextSeason, .returningSeries, .hallOfFame, .trendingAnime, .trendingAnimePlain]
    /// What to go on with. As "Picture on top" these two share the big picture
    /// that opens Home; in any other style they are widgets like the rest.
    public static let pictures: [HomeSection] = [.watching, .reading]

    /// Arrangements this widget can be shown in, its usual one first.
    public var styles: [HomeWidgetStyle] {
        switch self {
        case .watching, .reading: return [.featured, .carousel, .grid, .list]
        case .news: return [.featured, .carousel, .list]
        case .airing, .today, .community, .savedNews: return [.list, .carousel]
        case .catchUp, .planned, .newChapters: return [.carousel, .grid, .list]
        case .featureLinks: return [.carousel, .grid, .list]
        case .weekly: return [.grid, .featured]
        case .seasonSpotlight, .watchlistBanners, .nextSeason, .returningSeries, .hallOfFame: return [.carousel, .list]
        default: return []
        }
    }
    /// What a style is called here. The weekly calendar's two are designs of its own.
    public func title(of style: HomeWidgetStyle) -> String {
        switch (self, style) {
        case (.weekly, _): return style == .grid ? "Classic" : "Day by day"
        case (.watching, .featured), (.reading, .featured): return "Picture on top"
        case (.news, .featured): return "Lead story"
        case (_, .carousel): return "Shelf"
        default: return style.title
        }
    }
    public func symbol(of style: HomeWidgetStyle) -> String {
        guard self == .weekly else { return style.symbol }
        return style == .grid ? "rectangle.split.3x1" : "calendar.day.timeline.left"
    }
    /// Whether the widget comes in Small, Medium and Large.
    public var supportsLayout: Bool {
        switch self {
        case .seasonSpotlight, .nextEpisode, .watchlistBanners, .seasonCountdown, .nextSeason, .returningSeries, .tonightPick, .hallOfFame, .news,
             .watching, .reading, .catchUp, .planned, .newChapters, .trendingAnime, .trendingAnimePlain, .featureLinks: return true
        default: return false
        }
    }
    public var defaultLayout: HomeWidgetLayout {
        switch self {
        case .watching, .reading, .catchUp, .planned, .newChapters, .featureLinks: return .poster
        default: return .banner
        }
    }
    /// How many titles it shows before anyone chooses; nil when it isn't a list.
    public var defaultCount: Int? {
        switch self {
        case .watching, .reading, .airing, .today, .catchUp, .planned, .savedNews, .seasonSpotlight, .watchlistBanners,
             .nextSeason, .returningSeries, .hallOfFame, .newChapters: return 6
        case .news: return 4
        case .community: return 3
        case .trendingAnime, .trendingAnimePlain: return 10
        default: return nil
        }
    }
    public var supportsItemLimit: Bool { defaultCount != nil }
    public var countRange: ClosedRange<Int> { self == .trendingAnime || self == .trendingAnimePlain ? 3...10 : 1...20 }
    public var category: HomeWidgetCategory {
        switch self {
        case .weekly, .watching, .airing, .today, .catchUp, .planned, .nextEpisode, .watchlistBanners: return .watching
        case .reading, .newChapters: return .reading
        case .seasonSpotlight, .seasonCountdown, .nextSeason, .returningSeries, .tonightPick, .randomPick, .hallOfFame, .trendingAnime, .trendingAnimePlain: return .discover
        case .news, .savedNews, .community: return .news
        default: return .basics
        }
    }
}

/// How the widget gallery groups what it offers.
public enum HomeWidgetCategory: String, CaseIterable, Identifiable, Sendable {
    case watching, reading, discover, news, basics
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .watching: return "Watching"
        case .reading: return "Reading"
        case .discover: return "Discover"
        case .news: return "News & community"
        case .basics: return "Shortcuts & summaries"
        }
    }
    public var sections: [HomeSection] { HomeSection.allCases.filter { $0.category == self } }
}

public enum HomeWidgetStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case featured, carousel, grid, list
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var symbol: String {
        switch self {
        case .featured: return "rectangle.inset.filled"
        case .carousel: return "rectangle.split.3x1"
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}

public enum HomeShortcut: String, CaseIterable, Identifiable, Sendable {
    case calendar, catchUp, airing, news, community, library, explore, reading, savedNews
    case sourcesPlayback, recommendations, settings, readingHistory, savedSeries, feeds
    /// The most Quick access holds.
    public static let limit = 12
    /// What "Your companion" always offered, before the two widgets became one.
    public static let companion: [HomeShortcut] = [.reading, .community, .sourcesPlayback, .recommendations, .settings]
    public static let defaults: [HomeShortcut] = [.calendar, .catchUp, .news] + companion
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .calendar: return "Calendar"
        case .catchUp: return "Catch up"
        case .airing: return "Airing Now"
        case .news: return "News"
        case .community: return "Community"
        case .library: return "My Library"
        case .explore: return "Explore"
        case .reading: return "Reading"
        case .savedNews: return "Saved stories"
        case .sourcesPlayback: return "Sources"
        case .recommendations: return "For you"
        case .settings: return "Settings"
        case .readingHistory: return "History"
        case .savedSeries: return "Local series"
        case .feeds: return "My feeds"
        }
    }
    public var symbol: String {
        switch self {
        case .calendar: return "calendar"
        case .catchUp: return "play.rectangle.on.rectangle"
        case .airing: return "play.rectangle"
        case .news: return "newspaper"
        case .community: return "bubble.left.and.bubble.right"
        case .library: return "books.vertical"
        case .explore: return "safari"
        case .reading: return "book"
        case .savedNews: return "bookmark"
        case .sourcesPlayback: return "puzzlepiece.extension"
        case .recommendations: return "sparkles"
        case .settings: return "gearshape"
        case .readingHistory: return "clock.arrow.circlepath"
        case .savedSeries: return "bookmark.square"
        case .feeds: return "rectangle.stack"
        }
    }
    public var detail: String {
        switch self {
        case .calendar: return "Your week"
        case .catchUp: return "Episodes waiting for you"
        case .airing: return "Catch up"
        case .news: return "Your briefing"
        case .community: return "Join the conversation"
        case .library: return "Your collection"
        case .explore: return "Find a new favorite"
        case .reading: return "Sources & chapters"
        case .savedNews: return "Read later"
        case .sourcesPlayback: return "Sources & playback"
        case .recommendations: return "MangaBaka recommendations"
        case .settings: return "Accounts & preferences"
        case .readingHistory: return "Chapters you opened"
        case .savedSeries: return "Series you saved"
        case .feeds: return "Your discovery feeds"
        }
    }
}

/// The three preview sizes used before widgets had an exact count. Still
/// written, so an older version of the app reads something close.
public enum HomeWidgetSize: String, CaseIterable, Codable, Identifiable, Sendable {
    case compact, standard, expanded
    public var id: String { rawValue }
    public var itemLimit: Int { switch self { case .compact: return 3; case .standard: return 6; case .expanded: return 10 } }
    init(count: Int) { self = count < 5 ? .compact : (count < 9 ? .standard : .expanded) }
}

/// Small, Medium or Large. The stored names are the ones the banners used first.
public enum HomeWidgetLayout: String, CaseIterable, Codable, Identifiable, Sendable {
    case compact, poster, banner
    public var id: String { rawValue }
    public var title: String { switch self { case .compact: return "Small"; case .poster: return "Medium"; case .banner: return "Large" } }
}

/// How much of a wide screen a widget takes. A phone is always one column.
public enum HomeWidgetWidth: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic, half, full
    public var id: String { rawValue }
    public var title: String { switch self { case .automatic: return "Automatic"; case .half: return "Half"; case .full: return "Full" } }
}

/// Whether Home may place widgets side by side where there is room.
public enum HomeColumns: String, CaseIterable, Identifiable, Sendable {
    case automatic, single
    public static let storageKey = "home.columns.v1"
    public var id: String { rawValue }
    public var title: String { self == .automatic ? "Side by side" : "Single column" }
    /// Two columns need room for two phone-sized widgets.
    public static let minimumWidth = 700.0
    public func count(width: Double) -> Int { self == .automatic && width >= Self.minimumWidth ? 2 : 1 }
}

/// Widgets on one line: one, or two halves.
public struct HomeRow: Equatable, Identifiable, Sendable {
    public let slots: [HomeSlot]
    public var id: String { slots.first?.id ?? "" }
    /// Pairs neighbouring half-width widgets. The chosen order never changes: a
    /// half with no half after it takes the whole line.
    public static func pack(_ slots: [HomeSlot], columns: Int, isHalf: (HomeSlot) -> Bool) -> [HomeRow] {
        guard columns > 1 else { return slots.map { HomeRow(slots: [$0]) } }
        var rows: [HomeRow] = [], index = 0
        while index < slots.count {
            if index + 1 < slots.count, isHalf(slots[index]), isHalf(slots[index + 1]) {
                rows.append(HomeRow(slots: [slots[index], slots[index + 1]])); index += 2
            } else { rows.append(HomeRow(slots: [slots[index]])); index += 1 }
        }
        return rows
    }
}

/// One place on Home: a built-in widget or a pinned discovery feed.
public enum HomeSlot: Hashable, Identifiable, Sendable {
    case section(HomeSection), feed(UUID)
    public var id: String {
        switch self { case .section(let section): return section.rawValue; case .feed(let id): return "feed." + id.uuidString.lowercased() }
    }
    public init?(id: String) {
        if id.hasPrefix("feed.") { guard let value = UUID(uuidString: String(id.dropFirst(5))) else { return nil }; self = .feed(value) }
        else if let section = HomeSection(rawValue: id) { self = .section(section) }
        else { return nil }
    }
    public var section: HomeSection? { if case .section(let section) = self { return section }; return nil }
    public var feedID: UUID? { if case .feed(let id) = self { return id }; return nil }
}

/// All content is optional. Toolbar controls remain available even on an empty Home.
public struct HomePreferences: Equatable, Sendable {
    public static let storageKey = "home.sections.v1"
    /// Widgets and pinned feeds in the order Home shows them. Every widget is
    /// listed once, hidden or not; a feed is listed only while it is pinned here.
    public private(set) var slots: [HomeSlot]
    /// The widgets alone. Setting a new order keeps each pinned feed in its place.
    public var order: [HomeSection] {
        get { slots.compactMap(\.section) }
        set {
            var seen = Set<HomeSection>()
            var iterator = (newValue + HomeSection.allCases).filter { seen.insert($0).inserted }.makeIterator()
            slots = slots.map { $0.section == nil ? $0 : .section(iterator.next()!) }
        }
    }
    public private(set) var hidden: Set<HomeSection>
    /// Home before the big picture: the order it came in, and what was on it.
    private static let earlierOrder: [HomeSection] = [
        .greeting, .search, .featureLinks, .welcome, .syncStatus, .weekly, .news, .community, .watching, .reading, .airing,
        .today, .catchUp, .newChapters, .activity, .libraryStats, .planned, .randomPick, .savedNews,
        .seasonSpotlight, .nextEpisode, .watchlistBanners, .seasonCountdown, .nextSeason, .returningSeries, .tonightPick, .hallOfFame,
        .trendingAnime, .trendingAnimePlain,
    ]
    private static let earlierVisible = Array(earlierOrder.prefix(11))
    private var counts: [HomeSection: Int]
    private var layouts: [HomeSection: HomeWidgetLayout]
    private var styles: [HomeSection: HomeWidgetStyle]
    private var widths: [HomeSlot: HomeWidgetWidth]
    /// Quick access, in order.
    public private(set) var shortcuts: [HomeShortcut]
    public var shortcutLabels: Bool
    private struct Stored: Codable {
        var version: Int?
        let order: [String]
        let hidden: [String]
        var sizes: [String: String]?
        var layouts: [String: String]?
        var shortcuts: [String]?
        /// Version 6: the order with pinned feeds in place. Older apps read `order`.
        var slots: [String]?
        /// Version 7: exact counts, styles, widths, and Quick access as a list.
        /// Version 8 writes the same fields; older files open with the picture on top.
        var counts: [String: Int]?
        var styles: [String: String]?
        var widths: [String: String]?
        var actions: [String]?
        var shortcutLabels: Bool?
    }
    public init(order: [HomeSection] = HomeSection.allCases, hidden: Set<HomeSection> = HomeSection.optionalWidgets,
                counts: [HomeSection: Int] = [:], layouts: [HomeSection: HomeWidgetLayout] = [:], styles: [HomeSection: HomeWidgetStyle] = [:],
                shortcuts: [HomeShortcut] = HomeShortcut.defaults, shortcutLabels: Bool = true) {
        var seen = Set<HomeSection>()
        let known = Set(HomeSection.allCases)
        self.slots = (order + HomeSection.allCases).filter { known.contains($0) && seen.insert($0).inserted }.map(HomeSlot.section)
        self.hidden = hidden.intersection(known).union(HomeSection.optionalWidgets.subtracting(order))
        self.counts = counts.reduce(into: [:]) { if $1.key.supportsItemLimit { $0[$1.key] = min($1.key.countRange.upperBound, max($1.key.countRange.lowerBound, $1.value)) } }
        self.layouts = layouts.filter { $0.key.supportsLayout }
        self.styles = styles.filter { $0.key.styles.contains($0.value) }
        widths = [:]
        self.shortcuts = Self.unique(shortcuts)
        self.shortcutLabels = shortcutLabels
    }
    private static func unique(_ values: [HomeShortcut]) -> [HomeShortcut] {
        var used = Set<HomeShortcut>()
        return Array(values.filter { used.insert($0).inserted }.prefix(HomeShortcut.limit))
    }
    /// `mergesCompanion` is off for Explore, where the two shortcut widgets were
    /// separate rows and stay as they were placed.
    public init(saved: String?, mergesCompanion: Bool = true) {
        guard let data = saved?.data(using: .utf8), let value = try? JSONDecoder().decode(Stored.self, from: data) else {
            self.init(); return
        }
        var order = value.order.compactMap(HomeSection.init(rawValue:))
        if value.version == nil {
            // Preserve the old editable order and visibility. Previously fixed
            // content becomes editable in its original position on this upgrade.
            if !order.contains(.weekly) { order.insert(.weekly, at: 0) }
            if !order.contains(.news) { order.insert(.news, at: (order.firstIndex(of: .weekly) ?? 0) + 1) }
            if !order.contains(.community) { order.insert(.community, at: (order.firstIndex(of: .news) ?? 0) + 1) }
            order = [.greeting, .search, .featureLinks, .welcome, .syncStatus] + order
        }
        var hidden = Set(value.hidden.compactMap(HomeSection.init(rawValue:)))
        let version = value.version ?? 0
        var counts = [HomeSection: Int]()
        for (key, raw) in value.sizes ?? [:] {
            if let section = HomeSection(rawValue: key), let size = HomeWidgetSize(rawValue: raw) { counts[section] = size.itemLimit }
        }
        for (key, count) in value.counts ?? [:] { if let section = HomeSection(rawValue: key) { counts[section] = count } }
        func choices<Value: RawRepresentable>(_ stored: [String: String]?) -> [HomeSection: Value] where Value.RawValue == String {
            (stored ?? [:]).reduce(into: [:]) { result, pair in
                if let section = HomeSection(rawValue: pair.key), let choice = Value(rawValue: pair.value) { result[section] = choice }
            }
        }
        var shortcuts: [HomeShortcut]
        if let actions = value.actions {
            shortcuts = actions.compactMap(HomeShortcut.init(rawValue:))
        } else {
            shortcuts = value.shortcuts?.compactMap(HomeShortcut.init(rawValue:)) ?? [.calendar, .catchUp, .news]
            if version < 5, shortcuts == [.calendar, .airing, .news] { shortcuts = [.calendar, .catchUp, .news] }
            if mergesCompanion {
                // "Your companion" and Quick access are one widget now. It holds what
                // was on screen, and stands where a visible one stood.
                let quick = !hidden.contains(.featureLinks), companion = !hidden.contains(.shortcuts)
                if companion && !quick {
                    shortcuts = HomeShortcut.companion
                    order.removeAll { $0 == .featureLinks }
                    if let index = order.firstIndex(of: .shortcuts) { order[index] = .featureLinks }
                    hidden.remove(.featureLinks)
                } else if companion || !quick { shortcuts += HomeShortcut.companion }
            }
        }
        if version < 8 {
            // Widgets the file doesn't know follow in the order Home had then, and
            // those nobody asked for stay off.
            hidden.formUnion(Self.earlierOrder.dropFirst(11).filter { !order.contains($0) })
            order += Self.earlierOrder
        }
        self.init(order: order, hidden: hidden, counts: counts, layouts: choices(value.layouts), styles: choices(value.styles),
                  shortcuts: shortcuts, shortcutLabels: value.shortcutLabels ?? true)
        for (key, raw) in value.widths ?? [:] {
            if let slot = HomeSlot(id: key), let width = HomeWidgetWidth(rawValue: raw), width != .automatic { widths[slot] = width }
        }
        if let stored = value.slots {
            // Widgets keep the normalized order; feeds go back between them.
            var seenFeeds = Set<UUID>()
            let placed = stored.compactMap(HomeSlot.init(id:)).filter { slot in
                slot.feedID.map { seenFeeds.insert($0).inserted } ?? (slot.section != .shortcuts)
            }
            var iterator = self.order.makeIterator()
            var rebuilt = placed.compactMap { slot -> HomeSlot? in
                guard slot.section != nil else { return slot }
                return iterator.next().map(HomeSlot.section)
            }
            while let section = iterator.next() { rebuilt.append(.section(section)) }
            slots = rebuilt
        }
        if version < 8, mergesCompanion { openWithThePicture() }
    }
    /// Home's look from version 8. Someone who never changed Home gets the new
    /// one, keeping shortcuts and pinned feeds. A Home that was arranged keeps
    /// its widgets, order and choices: what to go on with moves into the picture
    /// on top, and the search bar into the button beside it.
    private mutating func openWithThePicture() {
        if visible == Self.earlierVisible, styles.isEmpty, layouts.isEmpty, counts.isEmpty, widths.isEmpty {
            let pinned = feeds
            self = HomePreferences(shortcuts: shortcuts, shortcutLabels: shortcutLabels)
            pinned.forEach { pinFeed($0) }
            return
        }
        for section in HomeSection.pictures { styles[section] = nil }
        hidden.insert(.search)
    }
    public var visible: [HomeSection] { order.filter { !hidden.contains($0) } }
    /// The widgets sharing the big picture on top, in their order.
    public var pictures: [HomeSection] { visible.filter(isPicture) }
    public func isPicture(_ section: HomeSection) -> Bool { HomeSection.pictures.contains(section) && style(for: section) == .featured }
    /// What Edit Home lists: the picture's widgets first, wherever they stand in
    /// the order, then the page. The greeting is part of the header, not a row.
    public func arrangement(feeds existing: Set<UUID>) -> [HomeSlot] {
        pictures.map(HomeSlot.section) + pageSlots(feeds: existing)
    }
    /// What the page shows under the picture.
    public func pageSlots(feeds existing: Set<UUID>) -> [HomeSlot] {
        visibleSlots(feeds: existing).filter { slot in slot.section.map { $0 != .greeting && !isPicture($0) } ?? true }
    }
    /// Reorders the page as Edit Home shows it. Hidden widgets, and those in the
    /// picture, keep their places between the ones that move.
    public mutating func movePage(feeds existing: Set<UUID>, fromOffsets offsets: IndexSet, toOffset destination: Int) {
        let page = pageSlots(feeds: existing)
        guard !offsets.isEmpty, offsets.allSatisfy(page.indices.contains), (0...page.count).contains(destination) else { return }
        let moving = offsets.map { page[$0] }
        var arranged = page.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        arranged.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
        let moved = Set(page)
        var iterator = arranged.makeIterator()
        slots = slots.map { moved.contains($0) ? iterator.next()! : $0 }
    }
    /// What Home shows, feeds included, given which feeds still exist.
    public func visibleSlots(feeds existing: Set<UUID>) -> [HomeSlot] {
        slots.filter { slot in
            switch slot { case .section(let section): return !hidden.contains(section); case .feed(let id): return existing.contains(id) }
        }
    }
    public var feeds: [UUID] { slots.compactMap(\.feedID) }
    public mutating func setVisible(_ section: HomeSection, _ shown: Bool) {
        if shown { hidden.remove(section) } else { hidden.insert(section) }
    }
    /// Hiding everything also unpins feeds; showing everything brings back only widgets.
    public mutating func setAllVisible(_ shown: Bool) {
        hidden = shown ? [] : Set(HomeSection.allCases)
        if !shown { slots.removeAll { $0.feedID != nil } }
    }
    /// Pin a feed after the feeds already on Home, or at its end.
    public mutating func pinFeed(_ id: UUID) {
        guard !slots.contains(.feed(id)) else { return }
        let last = slots.lastIndex { $0.feedID != nil } ?? slots.lastIndex { slot in slot.section.map { !hidden.contains($0) } ?? false }
        slots.insert(.feed(id), at: last.map { $0 + 1 } ?? slots.count)
    }
    public mutating func unpinFeed(_ id: UUID) { slots.removeAll { $0 == .feed(id) }; widths[.feed(id)] = nil }
    public mutating func move(_ slot: HomeSlot, before target: HomeSlot) {
        guard slot != target, slots.contains(slot), slots.contains(target) else { return }
        slots.removeAll { $0 == slot }
        slots.insert(slot, at: slots.firstIndex(of: target)!)
    }
    public mutating func move(_ slot: HomeSlot, after target: HomeSlot) {
        guard slot != target, slots.contains(slot), slots.contains(target) else { return }
        slots.removeAll { $0 == slot }
        slots.insert(slot, at: slots.firstIndex(of: target)! + 1)
    }
    /// Reorder as the full list of widgets and feeds is shown in Customize Home.
    public mutating func moveSlots(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard !offsets.isEmpty, offsets.allSatisfy(slots.indices.contains), (0...slots.count).contains(destination) else { return }
        let moving = offsets.map { slots[$0] }
        var remaining = slots.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        remaining.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
        slots = remaining
    }
    public mutating func setShortcuts(_ values: [HomeShortcut]) { shortcuts = Self.unique(values) }
    public mutating func setShortcut(_ shortcut: HomeShortcut, _ shown: Bool) {
        if shown { setShortcuts(shortcuts + [shortcut]) } else { shortcuts.removeAll { $0 == shortcut } }
    }
    public mutating func moveShortcuts(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard offsets.allSatisfy(shortcuts.indices.contains), (0...shortcuts.count).contains(destination) else { return }
        let moving = offsets.map { shortcuts[$0] }
        var remaining = shortcuts.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        remaining.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
        shortcuts = remaining
    }
    /// How many titles a widget shows.
    public func count(for section: HomeSection) -> Int { counts[section] ?? section.defaultCount ?? 0 }
    public mutating func setCount(_ count: Int, for section: HomeSection) {
        guard section.supportsItemLimit else { return }
        counts[section] = min(section.countRange.upperBound, max(section.countRange.lowerBound, count))
    }
    public func layout(for section: HomeSection) -> HomeWidgetLayout { layouts[section] ?? section.defaultLayout }
    public mutating func setLayout(_ layout: HomeWidgetLayout, for section: HomeSection) {
        guard section.supportsLayout else { return }; layouts[section] = layout
    }
    public func style(for section: HomeSection) -> HomeWidgetStyle { styles[section] ?? section.styles.first ?? .list }
    public mutating func setStyle(_ style: HomeWidgetStyle, for section: HomeSection) {
        guard section.styles.contains(style) else { return }; styles[section] = style
    }
    public func width(for slot: HomeSlot) -> HomeWidgetWidth { widths[slot] ?? .automatic }
    public mutating func setWidth(_ width: HomeWidgetWidth, for slot: HomeSlot) { widths[slot] = width == .automatic ? nil : width }
    /// Whether a widget may share its line on a wide screen.
    public func isHalf(_ slot: HomeSlot, feedIsCompact: Bool = false) -> Bool {
        switch width(for: slot) { case .half: return true; case .full: return false; case .automatic: break }
        guard let section = slot.section else { return feedIsCompact }
        switch section {
        case .weekly, .welcome, .syncStatus: return false
        case .greeting, .search, .activity, .libraryStats, .randomPick: return true
        case .nextEpisode, .tonightPick, .seasonCountdown: return true
        case .airing, .today, .community, .savedNews: return style(for: section) == .list
        case .featureLinks: return style(for: section) != .list
        default: return style(for: section) == .list || (section.supportsLayout && layout(for: section) == .compact)
        }
    }
    /// Everything chosen for one widget back to how it came. Its place and visibility stay.
    public mutating func reset(_ slot: HomeSlot) {
        widths[slot] = nil
        guard let section = slot.section else { return }
        counts[section] = nil; layouts[section] = nil; styles[section] = nil
        if section == .featureLinks { shortcuts = HomeShortcut.defaults; shortcutLabels = true }
    }
    /// Copies how a widget looks, for adding it to Explore.
    public mutating func copyOptions(_ section: HomeSection, from other: HomePreferences) {
        counts[section] = other.counts[section]; layouts[section] = other.layouts[section]; styles[section] = other.styles[section]
        if section == .featureLinks { shortcuts = other.shortcuts; shortcutLabels = other.shortcutLabels }
    }
    /// Move relative to visible neighbors without disturbing hidden widget order.
    public mutating func move(_ section: HomeSection, before target: HomeSection) { move(HomeSlot.section(section), before: .section(target)) }
    public mutating func move(_ section: HomeSection, after target: HomeSection) { move(HomeSlot.section(section), after: .section(target)) }
    public var saved: String {
        func strings<Value: RawRepresentable>(_ values: [HomeSection: Value]) -> [String: String] where Value.RawValue == String {
            Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value.rawValue) })
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let stored = Stored(version: 8, order: order.map(\.rawValue), hidden: order.filter(hidden.contains).map(\.rawValue),
            sizes: strings(counts.mapValues(HomeWidgetSize.init(count:))), layouts: strings(layouts),
            // Older versions show three.
            shortcuts: Array((shortcuts.map(\.rawValue) + ["", "", ""]).prefix(3)),
            slots: slots.contains { $0.feedID != nil } ? slots.map(\.id) : nil,
            counts: Dictionary(uniqueKeysWithValues: counts.map { ($0.key.rawValue, $0.value) }), styles: strings(styles),
            widths: Dictionary(uniqueKeysWithValues: widths.map { ($0.key.id, $0.value.rawValue) }),
            actions: shortcuts.map(\.rawValue), shortcutLabels: shortcutLabels)
        return String(data: try! encoder.encode(stored), encoding: .utf8)!
    }
}
