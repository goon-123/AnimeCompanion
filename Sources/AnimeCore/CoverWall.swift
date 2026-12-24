import Foundation

/// My Library's cover wall: covers edge to edge with a hairline between them.
/// The first title is twice as wide and as tall as the rest; others fill the
/// space beside it, then the wall runs on in even rows.
public struct CoverWallLayout: Equatable, Sendable {
    public static let gap = 2.0
    /// Cover height over width.
    public static let aspect = 1.5
    public let width: Double
    public let columns: Int
    /// Off where something else opens the wall, such as Local's Continue row.
    public let leads: Bool
    public init(width: Double, columns: Int, leads: Bool = true) {
        self.width = width.isFinite ? max(0, width) : 0
        self.columns = max(1, columns)
        self.leads = leads
    }
    public var tileWidth: Double { max(1, (width - Self.gap * Double(columns - 1)) / Double(columns)) }
    public var tileHeight: Double { (tileWidth * Self.aspect).rounded() }
    /// One column has no room beside a large cover, so it stays a plain column.
    public var leadWidth: Double { columns > 1 ? tileWidth * 2 + Self.gap : tileWidth }
    public var leadHeight: Double { columns > 1 ? tileHeight * 2 + Self.gap : tileHeight }
    public var hasLead: Bool { leads && columns > 1 }

    /// The titles in the two short rows beside the large one, top row first.
    public func beside(count: Int) -> [Range<Int>] {
        let across = columns - 2
        guard hasLead, across > 0, count > 1 else { return [] }
        return split(1..<min(count, 1 + across * 2), by: across)
    }
    /// The even rows after the large cover and the titles beside it.
    public func rows(count: Int) -> [Range<Int>] {
        let first = hasLead ? 1 + (columns - 2) * 2 : 0
        return count > first ? split(first..<count, by: columns) : []
    }
    private func split(_ range: Range<Int>, by size: Int) -> [Range<Int>] {
        stride(from: range.lowerBound, to: range.upperBound, by: size).map { $0..<min($0 + size, range.upperBound) }
    }

    /// The usual number of covers in a row: three on a phone, more on a wide
    /// screen. `minimum` is the Grid cover size chosen in Display options.
    public static func automatic(width: Double, minimum: Double = 140, accessible: Bool = false) -> Int {
        guard width.isFinite, width > 0 else { return 3 }
        let target = LibraryArtworkSizing.gridMinimum(preferred: minimum, accessible: accessible) * (width >= 700 ? 1.1 : 0.9)
        return min(SeriesGridLayout.maximumCount, max(accessible ? 1 : 2, Int(((width + gap) / (target + gap)).rounded(.down))))
    }
    /// The count to draw: the chosen one, or fewer when the window can't fit it.
    public static func columns(width: Double, preferred: Int, minimum: Double = 140, accessible: Bool = false) -> Int {
        guard preferred > 0 else { return automatic(width: width, minimum: minimum, accessible: accessible) }
        return SeriesGridLayout.columns(width: width, preferred: preferred, minimum: minimum, accessible: accessible)
    }
}

/// What a cover on the wall can say about its title. Each part of My Library
/// offers its own, and remembers which are on.
public enum CoverDetail: String, CaseIterable, Identifiable, Sendable {
    case title, status, progress, kind, dub, score, genres, source
    public var id: String { rawValue }
}

public struct CoverDetails: Equatable, Sendable {
    public let collection: SeriesCollection
    public private(set) var shown: Set<CoverDetail>
    public init(_ collection: SeriesCollection, saved: String? = nil) {
        self.collection = collection
        let offered = Self.offered(collection)
        guard let saved, !saved.isEmpty else { shown = Self.usual(collection); return }
        // "none" is every one turned off, which an empty setting can't say.
        shown = Set(saved.split(separator: ",").compactMap { CoverDetail(rawValue: String($0)) }).intersection(offered)
    }
    public static func key(_ collection: SeriesCollection) -> String { "library.wall.\(collection.rawValue).details.v1" }
    public static func offered(_ collection: SeriesCollection) -> [CoverDetail] {
        switch collection {
        case .libraryAll: return [.title, .status, .progress, .kind, .dub, .score]
        case .libraryAnime: return [.title, .status, .progress, .dub, .score, .genres]
        case .libraryReading: return [.title, .status, .progress, .kind, .score]
        case .saved: return [.title, .status, .progress, .source]
        default: return []
        }
    }
    public static func usual(_ collection: SeriesCollection) -> Set<CoverDetail> {
        Set(offered(collection)).subtracting([.score, .genres, .source])
    }
    public static func title(_ detail: CoverDetail, in collection: SeriesCollection) -> String {
        switch detail {
        case .title: return "Title"
        case .status:
            switch collection {
            case .libraryAnime: return "Next episode"
            case .libraryReading: return "Chapter"
            case .saved: return "Unread"
            default: return "What's next"
            }
        case .progress: return "Progress"
        case .kind: return collection == .libraryAll ? "Anime or manga" : "Format"
        case .dub: return "Dub"
        case .score: return "Score"
        case .genres: return "Genres"
        case .source: return "Source"
        }
    }
    public func shows(_ detail: CoverDetail) -> Bool { shown.contains(detail) }
    public mutating func set(_ detail: CoverDetail, _ on: Bool) {
        guard Self.offered(collection).contains(detail) else { return }
        if on { shown.insert(detail) } else { shown.remove(detail) }
    }
    public var saved: String {
        shown.isEmpty ? "none" : Self.offered(collection).filter(shown.contains).map(\.rawValue).joined(separator: ",")
    }
    /// Travels with device sync, like the grid-or-list choices.
    public static var syncedKeys: [String] { SeriesCollection.allCases.filter(\.isLibrary).map(key) }
}
