import Foundation

public enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public static let storageKey = "appearance.scheme.v1"
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

/// Rotation and fractional grid widths share decoded posters instead of
/// retaining a different bitmap for every one-pixel layout variation.
public enum ArtworkDecodeSize {
    /// Every size a picture is decoded at, smallest first.
    public static let sizes = [128, 192, 256, 384, 512, 768, 1024, 1536, 2048, 2560, 3200]
    public static func pixels(for requested: Int) -> Int {
        let bounded = min(3200, max(128, requested))
        return sizes.first { $0 >= bounded } ?? 3200
    }
}

public enum StorySearchScope: String, CaseIterable, Identifiable, Sendable {
    /// `reading` is everything to read: manga and novels, from MangaBaka and the installed sources.
    case catalogs, all, anime, reading, manga, novels, sources
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .catalogs: return "All catalogs"
        case .all: return "All + sources"
        case .reading: return "Manga & novels"
        default: return rawValue.capitalized
        }
    }
    public var needsAnime: Bool { self == .catalogs || self == .all || self == .anime }
    public var needsReading: Bool { self == .catalogs || self == .all || self == .reading || self == .manga || self == .novels }
    public var needsInstalledSources: Bool { self == .all || self == .reading || self == .manga || self == .sources }
    public func includes(_ story: ExploreStory) -> Bool {
        switch story {
        case .anime: return needsAnime
        case .reading(let value):
            if self == .catalogs || self == .all || self == .reading { return true }
            return needsReading && (self == .novels ? value.type == "novel" : value.type != "novel")
        }
    }
}

public struct LibraryViewPreset: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public let query: String
    public let status: String
    public let sort: String
    public let ascending: Bool
    public let layout: String
    public init(id: UUID = UUID(), name: String, query: String, status: String, sort: String, ascending: Bool, layout: String) {
        self.id = id; self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        self.query = String(query.prefix(300))
        self.status = CombinedLibraryStatus(rawValue: status)?.rawValue ?? CombinedLibraryStatus.active.rawValue
        self.sort = ReadingLibrarySort(rawValue: sort)?.rawValue ?? ReadingLibrarySort.title.rawValue
        self.ascending = ascending; self.layout = layout == "list" ? "list" : "grid"
    }
}

public struct LibraryViewPresets: Equatable, Sendable {
    public static let storageKey = "library.savedViews.v1"
    public static let limit = 12
    public private(set) var items: [LibraryViewPreset]
    public init(saved: String? = nil) {
        let values: [LibraryViewPreset]
        if let data = saved?.data(using: .utf8), let decoded = try? JSONDecoder().decode([LibraryViewPreset].self, from: data) { values = decoded }
        else { values = [] }
        var seen = Set<UUID>()
        items = Array(values.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert($0.id).inserted }.prefix(Self.limit)).map {
            LibraryViewPreset(id: $0.id, name: $0.name, query: $0.query, status: $0.status, sort: $0.sort, ascending: $0.ascending, layout: $0.layout)
        }
    }
    @discardableResult public mutating func add(_ preset: LibraryViewPreset) -> Bool {
        guard !preset.name.isEmpty, items.count < Self.limit else { return false }
        items.append(preset); return true
    }
    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    public var saved: String { String(data: try! JSONEncoder().encode(items), encoding: .utf8)! }
}
