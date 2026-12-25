import Foundation

public enum LibraryScope: String, CaseIterable, Identifiable, Sendable {
    case anime, reading, combined
    public var id: String { rawValue }
    public var label: String {
        switch self { case .anime: return "Anime"; case .reading: return "MangaBaka"; case .combined: return "All stories" }
    }
    public var defaultStatusKey: String { "library.\(rawValue).defaultStatus" }
    public var initialStatus: String {
        switch self { case .anime: return LibraryStatus.watching.rawValue; case .reading: return "reading"; case .combined: return "active" }
    }
    public struct Status: Identifiable, Sendable { public let id: String; public let label: String }
    public var statuses: [Status] {
        switch self {
        case .anime: return [.init(id: "all", label: "All")] + LibraryStatus.allCases.map { .init(id: $0.rawValue, label: $0.label) }
        case .reading: return [.init(id: "all", label: "All")] + MangaBakaReadingStatus.allCases.map { .init(id: $0.rawValue, label: $0.label) }
        case .combined: return CombinedLibraryStatus.allCases.map { .init(id: $0.rawValue, label: $0.label) }
        }
    }
    public func openingStatus(in defaults: UserDefaults = .standard) -> String {
        let saved = defaults.string(forKey: defaultStatusKey)
        return statuses.first { $0.id == saved }?.id ?? initialStatus
    }
}

public enum ReadingLibrarySort: String, CaseIterable, Identifiable, Sendable {
    case updated = "Last updated", title = "Title", score = "Your score", rating = "Community rating"
    case progress = "Progress", volumes = "Volumes read", completion = "Completion", year = "Publication year"
    public var id: String { rawValue }
    public var defaultAscending: Bool { self == .title }
    public func directionLabel(ascending: Bool) -> String {
        switch self {
        case .title: return ascending ? "A–Z" : "Z–A"
        case .updated: return ascending ? "Oldest first" : "Newest first"
        case .year: return ascending ? "Oldest first" : "Newest first"
        default: return ascending ? "Lowest first" : "Highest first"
        }
    }
    public func sorted(_ values: [CombinedLibraryItem], ascending: Bool) -> [CombinedLibraryItem] {
        let numbers = Dictionary(values.compactMap { item in number(item).map { (item.id, $0) } }, uniquingKeysWith: { first, _ in first })
        return values.sorted { first, second in
            if self != .title {
                let a = numbers[first.id], b = numbers[second.id]
                if (a == nil) != (b == nil) { return a != nil }
                if let a, let b, a != b { return ascending ? a < b : a > b }
            }
            let order = first.title.localizedStandardCompare(second.title)
            if order == .orderedSame { return first.id < second.id }
            return self == .title && !ascending ? order == .orderedDescending : order == .orderedAscending
        }
    }
    public func sorted(_ values: [MangaBakaLibraryEntry], ascending: Bool) -> [MangaBakaLibraryEntry] {
        sorted(values.map(CombinedLibraryItem.reading), ascending: ascending).compactMap {
            if case .reading(let value) = $0 { return value }; return nil
        }
    }
    private func number(_ item: CombinedLibraryItem) -> Double? {
        switch item {
        case .anime(let entry):
            switch self {
            case .updated: return entry.updatedAt.map(Double.init)
            case .score: return entry.score.flatMap { $0 > 0 ? $0 : nil }
            case .rating: return entry.media?.averageScore.map(Double.init)
            case .progress: return Double(entry.progressValue)
            case .volumes: return nil
            case .year: return entry.media?.seasonYear.map(Double.init)
            case .completion: return entry.media?.episodes.flatMap { $0 > 0 ? min(1, Double(entry.progressValue) / Double($0)) : nil }
            case .title: return nil
            }
        case .reading(let entry):
            switch self {
            case .updated: return entry.updatedAt.flatMap(Self.timestamp)
            case .score: return entry.rating.flatMap { $0 > 0 ? Double($0) : nil }
            case .rating: return entry.series?.rating
            case .progress: return entry.chapter
            case .volumes: return entry.volume
            case .year: return entry.series?.year.map(Double.init)
            case .completion: return entry.series?.totalChapters.flatMap { $0 > 0 ? min(1, max(0, entry.chapter ?? 0) / $0) : nil }
            case .title: return nil
            }
        }
    }
    private static func timestamp(_ value: String) -> Double? {
        if let numeric = Double(value), numeric.isFinite { return numeric }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = format.date(from: value) { return date.timeIntervalSince1970 }
        format.formatOptions = [.withInternetDateTime]
        return format.date(from: value)?.timeIntervalSince1970
    }
}

// MARK: Anime

/// My Library's orders for anime. The raw values are what older versions saved.
public enum AnimeLibrarySort: String, CaseIterable, Identifiable, Sendable {
    case airing = "Airing schedule", behind = "Behind first", updated = "Last updated", title = "Title", rating = "AniList rating"
    case score = "Your score", progress = "Progress", completion = "Completion", year = "Release year"
    public static let storageKey = "library.sort", reversedKey = "library.reversed"
    public var id: String { rawValue }
    public func directionLabel(reversed: Bool) -> String {
        switch self {
        case .airing: return reversed ? "Latest first" : "Soonest first"
        case .title: return reversed ? "Z–A" : "A–Z"
        case .updated, .year: return reversed ? "Oldest first" : "Newest first"
        case .rating, .score: return reversed ? "Lowest first" : "Highest first"
        case .behind, .progress, .completion: return reversed ? "Fewest first" : "Most first"
        }
    }
    /// A title without the value sorted by stays last either way, and equal ones go by name.
    public func sorted(_ entries: [LibraryEntry], reversed: Bool = false, behind: (LibraryEntry) -> Int = { _ in 0 }) -> [LibraryEntry] {
        let numbers = Dictionary(entries.compactMap { entry in number(entry, behind: behind).map { (entry.mediaId, $0) } }, uniquingKeysWith: { first, _ in first })
        let ascending = self == .airing ? !reversed : reversed
        return entries.sorted { first, second in
            if self != .title {
                let a = numbers[first.mediaId], b = numbers[second.mediaId]
                if (a == nil) != (b == nil) { return a != nil }
                if let a, let b, a != b { return ascending ? a < b : a > b }
            }
            let order = (first.media?.displayTitle ?? "").localizedStandardCompare(second.media?.displayTitle ?? "")
            if order == .orderedSame { return first.mediaId < second.mediaId }
            return self == .title && reversed ? order == .orderedDescending : order == .orderedAscending
        }
    }
    private func number(_ entry: LibraryEntry, behind: (LibraryEntry) -> Int) -> Double? {
        switch self {
        case .airing: return entry.media?.nextAiringEpisode.map { $0.date.timeIntervalSince1970 }
        case .behind: return Double(behind(entry))
        case .updated: return entry.updatedAt.map(Double.init)
        case .title: return nil
        case .rating: return entry.media?.averageScore.map(Double.init)
        case .score: return entry.score.flatMap { $0 > 0 ? $0 : nil }
        case .progress: return Double(entry.progressValue)
        case .completion: return entry.media?.episodes.flatMap { $0 > 0 ? min(1, Double(entry.progressValue) / Double($0)) : nil }
        case .year: return entry.media?.seasonYear.map(Double.init)
        }
    }
}

// MARK: Local

/// Which saved series My Library's Local section shows. The raw values are
/// what older versions saved.
public enum SavedSeriesFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All series", several = "Several sources", linked = "Linked"
    case tracked = "In MangaBaka list", notInList = "Linked, not in list"
    case unlinked = "Not linked", duplicates = "Possible duplicates"
    public static let storageKey = "savedSeries.filter"
    public var id: String { rawValue }
}

public enum SavedSeriesOrder: String, CaseIterable, Identifiable, Sendable {
    case recent = "Last read", added = "Date added", title = "Title", unread = "Unread"
    public static let storageKey = "savedSeries.order", reversedKey = "savedSeries.reversed"
    public var id: String { rawValue }
    public func directionLabel(reversed: Bool) -> String {
        switch self {
        case .recent, .added: return reversed ? "Oldest first" : "Newest first"
        case .title: return reversed ? "Z–A" : "A–Z"
        case .unread: return reversed ? "Fewest first" : "Most first"
        }
    }
    /// Series never read, or whose chapters weren't loaded yet, stay last either
    /// way; equal ones go by when they were saved, newest first.
    public func sorted(_ entries: [MangaLibraryEntry], reversed: Bool = false) -> [MangaLibraryEntry] {
        let numbers = Dictionary(entries.compactMap { entry in number(entry).map { (entry.id, $0) } }, uniquingKeysWith: { first, _ in first })
        return entries.sorted { first, second in
            if self == .title {
                let order = first.primary.title.manga.title.localizedStandardCompare(second.primary.title.manga.title)
                if order != .orderedSame { return reversed ? order == .orderedDescending : order == .orderedAscending }
            } else {
                let a = numbers[first.id], b = numbers[second.id]
                if (a == nil) != (b == nil) { return a != nil }
                if let a, let b, a != b { return reversed ? a < b : a > b }
            }
            return first.savedAt == second.savedAt ? first.id < second.id : first.savedAt > second.savedAt
        }
    }
    private func number(_ entry: MangaLibraryEntry) -> Double? {
        switch self {
        case .recent: return entry.lastReadAt?.timeIntervalSince1970
        case .added: return entry.savedAt.timeIntervalSince1970
        case .title: return nil
        case .unread: return entry.primary.unreadCount.map(Double.init)
        }
    }
}
