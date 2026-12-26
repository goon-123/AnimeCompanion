import Foundation

// Pages that come in more than one design. Each keeps the one it had before as
// a choice. Never synced, like `DeviceView`: they suit one screen, not a person.

/// How a source's own page is laid out.
public enum SourcePageLook: String, CaseIterable, Sendable {
    /// The source's icon, name and buttons on its own color.
    case header
    /// One tidy bar, a search field and three covers across.
    case clean
    /// The latest updates in a row over the popular titles.
    case newAndPopular
    /// The page up to build 249.
    case classic
    public static let storageKey = "manga.source.look.v1"
    /// iPhone starts with the new page. iPad keeps the one it has until another is chosen.
    public init(saved: String?, in view: DeviceView) {
        self = saved.flatMap(Self.init(rawValue:)) ?? (view == .phone ? .header : .classic)
    }
    public var title: String {
        switch self {
        case .header: return "Source header"
        case .clean: return "Clean"
        case .newAndPopular: return "New and popular"
        case .classic: return "Earlier page"
        }
    }
}

/// The season tiles beside the kinds of shows on iPhone's Anime page.
public enum SeasonTilesLook: String, CaseIterable, Sendable {
    /// A color and a sign for each season.
    case colors
    /// Dark tiles with a cover, like the kinds.
    case covers
    /// This season large, the other three small.
    case currentFirst
    /// Only the kinds of shows, as up to build 249.
    case hidden
    public static let storageKey = "explore.anime.seasons.look.v1"
    /// Whether the tiles were left on the seasons.
    public static let shownKey = "explore.anime.seasons.shown.v1"
    public init(saved: String?) { self = saved.flatMap(Self.init(rawValue:)) ?? .colors }
    public var title: String {
        switch self {
        case .colors: return "Season colors"
        case .covers: return "With covers"
        case .currentFirst: return "This season first"
        case .hidden: return "No season tiles"
        }
    }
}

/// How a manga or novel stands on Home's picture, on screens too narrow for
/// text and cover side by side. Anime always fills the screen.
public enum HomePictureLook: String, CaseIterable, Sendable {
    /// The cover at its own size over the text.
    case cover
    /// A smaller cover beside the text.
    case beside
    /// The cover stretched over the whole screen, as up to build 249.
    case full
    public static let storageKey = "home.picture.look.v1"
    public init(saved: String?) { self = saved.flatMap(Self.init(rawValue:)) ?? .cover }
    public var title: String {
        switch self {
        case .cover: return "Sharp cover"
        case .beside: return "Cover beside the text"
        case .full: return "Full screen"
        }
    }
}

/// One of the four season tiles: the year each season was on last, or comes next.
public struct SeasonTile: Hashable, Identifiable, Sendable {
    public enum Place: Sendable { case past, now, next }
    public let selection: SeasonSelection
    public let place: Place
    public var id: String { selection.season.rawValue.lowercased() }
    public var detail: String {
        let year = String(selection.year)
        switch place {
        case .past: return year
        case .now: return year + " · on now"
        case .next: return year + " · soon"
        }
    }
    /// The season that is on, the one after it and the two before, from winter to fall.
    public static func around(_ current: SeasonSelection) -> [SeasonTile] {
        (-2...1).map { SeasonTile(selection: current.advanced(by: $0), place: $0 < 0 ? .past : ($0 == 0 ? .now : .next)) }
            .sorted { (AnimeSeason.allCases.firstIndex(of: $0.selection.season) ?? 0) < (AnimeSeason.allCases.firstIndex(of: $1.selection.season) ?? 0) }
    }
}
