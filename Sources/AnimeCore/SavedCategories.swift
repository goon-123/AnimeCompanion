import Foundation

/// A category the person makes in Saved series ("Weekly", "Finished", ...).
public struct SavedCategory: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public init(id: UUID = UUID(), name: String) { self.id = id; self.name = name }
}

/// The person's own categories, in their order, and which saved series are in
/// each. A series can be in several categories, or in none.
public struct SavedCategories: Codable, Equatable, Sendable {
    public static let maximumNameLength = 40
    public private(set) var categories: [SavedCategory] = []
    /// Saved series ID → the categories it is in.
    public private(set) var assignments: [String: Set<UUID>] = [:]

    public init(categories: [SavedCategory] = [], assignments: [String: Set<UUID>] = [:]) {
        self.categories = categories
        let known = Set(categories.map(\.id))
        self.assignments = assignments.compactMapValues { ids in
            let kept = ids.intersection(known)
            return kept.isEmpty ? nil : kept
        }
    }

    /// Trims spaces and limits length. Nil when nothing is left.
    public static func clean(_ name: String) -> String? {
        let collapsed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(maximumNameLength))
    }

    /// Whether another category already uses this name (ignoring case and accents).
    public func nameTaken(_ name: String, except id: UUID? = nil) -> Bool {
        guard let clean = Self.clean(name) else { return false }
        return categories.contains { $0.id != id && $0.name.compare(clean, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    @discardableResult
    public mutating func create(_ name: String) -> SavedCategory? {
        guard let clean = Self.clean(name), !nameTaken(clean) else { return nil }
        let category = SavedCategory(name: clean)
        categories.append(category)
        return category
    }

    @discardableResult
    public mutating func rename(_ id: UUID, to name: String) -> Bool {
        guard let clean = Self.clean(name), !nameTaken(clean, except: id),
              let index = categories.firstIndex(where: { $0.id == id }) else { return false }
        categories[index].name = clean
        return true
    }

    /// Same meaning as `Array.move(fromOffsets:toOffset:)`, written out so it builds without SwiftUI.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.filter { categories.indices.contains($0) }.map { categories[$0] }
        guard !moving.isEmpty else { return }
        let before = source.filter { $0 < destination }.count
        categories = categories.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertion = min(max(0, destination - before), categories.count)
        categories.insert(contentsOf: moving, at: insertion)
    }

    public mutating func delete(_ id: UUID) {
        categories.removeAll { $0.id == id }
        for key in Array(assignments.keys) {
            assignments[key]?.remove(id)
            if assignments[key]?.isEmpty == true { assignments[key] = nil }
        }
    }

    public func categories(for seriesID: String) -> [SavedCategory] {
        let ids = assignments[seriesID] ?? []
        return categories.filter { ids.contains($0.id) }
    }

    public func contains(_ seriesID: String, in category: UUID) -> Bool { assignments[seriesID]?.contains(category) == true }

    public func count(in category: UUID, among seriesIDs: Set<String>) -> Int {
        seriesIDs.filter { contains($0, in: category) }.count
    }

    /// Put the series in the category, or take them out of it.
    public mutating func set(_ seriesIDs: some Sequence<String>, in category: UUID, included: Bool) {
        guard categories.contains(where: { $0.id == category }) else { return }
        for id in seriesIDs {
            var current = assignments[id] ?? []
            if included { current.insert(category) } else { current.remove(category) }
            assignments[id] = current.isEmpty ? nil : current
        }
    }

    /// Whether all, some or none of these series are in the category.
    public enum Membership: Sendable { case all, some, none }
    public func membership(of seriesIDs: [String], in category: UUID) -> Membership {
        let inside = seriesIDs.filter { contains($0, in: category) }.count
        if inside == 0 || seriesIDs.isEmpty { return .none }
        return inside == seriesIDs.count ? .all : .some
    }
}
