import Foundation

/// Grid or list, for any page that shows a collection of series.
public enum SeriesLayoutMode: String, CaseIterable, Sendable {
    case grid, list
    public var title: String { self == .grid ? "Grid" : "List" }
}

/// A page (or group of pages) that remembers its own layout: grid or list,
/// and how many titles a grid shows per row. Each is independent, so a dense
/// source catalog doesn't change how My Library looks.
public enum SeriesCollection: String, CaseIterable, Sendable {
    // My Library's tabs keep the raw values their titles-per-row keys always had.
    case libraryAll = "all", libraryAnime = "anime", libraryReading = "reading"
    case saved, animeBrowse, mangaDiscovery, feeds, sources, search, stacks

    public var title: String {
        switch self {
        case .libraryAll: return "All"
        case .libraryAnime: return "Anime"
        case .libraryReading: return "Manga & Novels"
        case .saved: return "Local series"
        case .animeBrowse: return "Anime Explore"
        case .mangaDiscovery: return "Manga Discovery"
        case .feeds: return "Discovery feeds"
        case .sources: return "Installed sources"
        case .search: return "Search results"
        case .stacks: return "Stacks"
        }
    }

    public var isLibrary: Bool { self == .libraryAll || self == .libraryAnime || self == .libraryReading || self == .saved }

    /// Where the grid-or-list choice is kept.
    public var layoutKey: String { "collections.\(rawValue).layout.v1" }
    /// The key an older version kept this page's layout under, copied once.
    public var legacyLayoutKey: String? {
        switch self {
        case .libraryAnime: return "library.layout"
        case .libraryAll, .libraryReading: return "mangabaka.library.layout"
        case .mangaDiscovery, .feeds: return "mangabaka.browseLayout"
        case .animeBrowse: return "discovery.layout"
        default: return nil
        }
    }
    public var defaultLayout: SeriesLayoutMode { self == .libraryAnime || self == .animeBrowse ? .list : .grid }

    /// Titles per row, kept separately for phone-width and iPad-width windows.
    public func columnsKey(regular: Bool) -> String {
        let width = regular ? "regular" : "compact"
        switch self {
        case .libraryAll, .libraryAnime, .libraryReading: return "library.grid.\(rawValue).columns.\(width)"
        default: return "collections.\(rawValue).columns.\(width)"
        }
    }
    /// The keys an older version kept titles per row under, copied once.
    public func legacyColumnsKey(regular: Bool) -> String? {
        switch self {
        case .saved: return regular ? "savedSeries.columns.regular" : "savedSeries.columns.compact"
        default: return nil
        }
    }

    /// Grid-or-list choices travel with device sync; titles per row stay with
    /// the device whose screen they were chosen for.
    public static var syncedKeys: [String] { allCases.map(\.layoutKey) + [SeriesTitlePlacement.storageKey] }

    /// Copies older settings into this version's keys without replacing anything
    /// already chosen. Safe to run on every launch.
    public static func migrate(_ defaults: UserDefaults) {
        for collection in allCases {
            if defaults.object(forKey: collection.layoutKey) == nil, let key = collection.legacyLayoutKey,
               let old = defaults.string(forKey: key), let mode = SeriesLayoutMode(rawValue: old) {
                defaults.set(mode.rawValue, forKey: collection.layoutKey)
            }
            for regular in [false, true] {
                let key = collection.columnsKey(regular: regular)
                guard defaults.object(forKey: key) == nil, let legacy = collection.legacyColumnsKey(regular: regular),
                      let old = defaults.object(forKey: legacy) as? Int else { continue }
                defaults.set(max(0, min(old, SeriesGridLayout.maximumCount)), forKey: key)
            }
        }
    }
}

/// Where a grid card shows its title: under the cover, or on its lower part.
/// One choice for every grid in the app.
public enum SeriesTitlePlacement: String, CaseIterable, Sendable {
    case classic, overlay
    public static let storageKey = "cards.titlePlacement.v1"
    public var title: String { self == .classic ? "Below Cover" : "On Cover" }
    public init(saved: String?) { self = saved.flatMap(Self.init(rawValue:)) ?? .classic }
}

/// How many series fit in a row, wherever a grid is shown. A preferred count
/// of 0 is Automatic: as many covers as the chosen cover size fits.
public enum SeriesGridLayout {
    public static let spacing = 14.0
    public static let maximumCount = 10
    /// The narrowest a cover may get; larger text sizes keep wider covers.
    public static func smallestCard(accessible: Bool) -> Double { accessible ? 150 : 64 }

    /// The most covers that fit `width` at the smallest card size, 1 to 10.
    public static func fitting(width: Double, accessible: Bool = false) -> Int {
        guard width.isFinite, width > 0 else { return 2 }
        let fits = Int(((width + spacing) / (smallestCard(accessible: accessible) + spacing)).rounded(.down))
        return min(maximumCount, max(1, fits))
    }

    /// The counts worth offering for this width: from 2 (1 when only one fits)
    /// up to what fits. A wider window or landscape offers more.
    public static func choices(width: Double, accessible: Bool = false) -> ClosedRange<Int> {
        let most = fitting(width: width, accessible: accessible)
        return min(2, most)...most
    }

    public static func automatic(width: Double, minimum: Double = 140, accessible: Bool = false) -> Int {
        guard width.isFinite, width > 0 else { return 2 }
        let target = LibraryArtworkSizing.gridMinimum(preferred: minimum, accessible: accessible)
        return min(maximumCount, max(1, Int(((width + spacing) / (target + spacing)).rounded(.down))))
    }

    /// The count to draw: the chosen one, or fewer when the window can't fit it.
    public static func columns(width: Double, preferred: Int, minimum: Double = 140, accessible: Bool = false) -> Int {
        guard preferred > 0 else { return automatic(width: width, minimum: minimum, accessible: accessible) }
        guard width.isFinite, width > 0 else { return max(1, min(preferred, maximumCount)) }
        return max(1, min(preferred, fitting(width: width, accessible: accessible)))
    }

    public static func cardWidth(width: Double, columns: Int) -> Double {
        let count = Double(max(1, columns))
        return max(1, (width - spacing * (count - 1)) / count)
    }

    /// One step per pinch: spreading fingers shows fewer, larger covers.
    public static func pinched(from columns: Int, magnification: Double, width: Double, accessible: Bool = false) -> Int? {
        let next = magnification > 1.15 ? columns - 1 : magnification < 0.87 ? columns + 1 : columns
        guard next != columns, choices(width: width, accessible: accessible).contains(next) else { return nil }
        return next
    }
}

/// How much a series card shows at a given width. Every card in a grid has
/// the same width, so they all show the same amount and line up.
public enum SeriesCardDetail: Int, Comparable, CaseIterable, Sendable {
    /// Cover and title.
    case compact
    /// Cover, title and one line of details.
    case standard
    /// Cover, title, two lines of details and a row of genres or tags.
    case full
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public static func forWidth(_ width: Double?, accessible: Bool = false) -> Self {
        guard let width, width.isFinite else { return .full }
        // Larger text needs more room for the same lines.
        let scale = accessible ? 1.6 : 1
        if width < 96 * scale { return .compact }
        if width < 140 * scale { return .standard }
        return .full
    }

    public var detailLines: Int {
        switch self { case .compact: return 0; case .standard: return 1; case .full: return 2 }
    }
    public var showsChips: Bool { self == .full }
}

/// The fixed proportions every series card and row shares.
public enum SeriesCardMetrics {
    /// Cover height over width: the portrait shape AniList, MangaBaka and most sources use.
    public static let coverAspect = 1.45
    public static func titleLines(accessible: Bool) -> Int { accessible ? 3 : 2 }

    /// The details area under a grid cover, from the heights of one title line,
    /// one detail line and the chip row, so it never depends on what a series has.
    public static func infoHeight(_ detail: SeriesCardDetail, titleLine: Double, detailLine: Double,
                                  chipRow: Double, accessible: Bool = false) -> Double {
        let padding = detail == .compact ? 14.0 : 20.0, gap = 4.0
        var height = padding + titleLine * Double(titleLines(accessible: accessible))
        height += Double(detail.detailLines) * (detailLine + gap)
        if detail.showsChips { height += chipRow + gap }
        return height.rounded(.up)
    }

    /// A list row is as tall as its cover, or as its text needs if that is taller.
    public static func rowHeight(posterWidth: Double, titleLine: Double, detailLine: Double, chipRow: Double,
                                 detailLines: Int = 3, accessible: Bool = false) -> Double {
        let cover = (posterWidth.isFinite ? max(40, posterWidth) : 100) * coverAspect
        let text = 24 + titleLine * Double(titleLines(accessible: accessible)) + Double(detailLines) * (detailLine + 4) + chipRow + 6
        return max(cover, text).rounded(.up)
    }
}
