import Foundation

/// What happens when the person saves a new series: choose its categories
/// first, or save right away into the ones they set as default.
public struct SavedCategoryPreference: Codable, Equatable, Sendable {
    public static let storageKey = "savedSeries.categoryPreference"
    public var asks = true
    /// Where new series start. Ticked in advance when asking.
    public var defaults: Set<UUID> = []
    public init(asks: Bool = true, defaults: Set<UUID> = []) { self.asks = asks; self.defaults = defaults }

    /// Reads the stored text; anything unreadable asks, which is the default.
    public init(saved: String?) {
        self = saved.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
    }
    public var saved: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
}

extension SavedCategories {
    /// The categories a series starts with when it's saved: the ones it was in
    /// before (from any of its sources), or the defaults for one that had none.
    public func starting(for seriesIDs: [String], preference: SavedCategoryPreference) -> Set<UUID> {
        let earlier = seriesIDs.reduce(into: Set<UUID>()) { $0.formUnion(assignments[$1] ?? []) }
        return earlier.isEmpty ? preference.defaults.intersection(categories.map(\.id)) : earlier
    }

    /// Puts the series in exactly these categories. An empty set leaves it uncategorized.
    public mutating func assign(_ seriesIDs: [String], to chosen: Set<UUID>) {
        for category in categories { set(seriesIDs, in: category.id, included: chosen.contains(category.id)) }
    }
}
