import Foundation

public enum ChapterSortKey: String, Codable, CaseIterable, Identifiable, Sendable {
    case number, source, uploaded, name
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .number: return "Chapter number"
        case .source: return "Source order"
        case .uploaded: return "Upload date"
        case .name: return "Chapter name"
        }
    }
    public var symbol: String {
        switch self {
        case .number: return "number"
        case .source: return "list.bullet"
        case .uploaded: return "calendar"
        case .name: return "textformat"
        }
    }
    /// What each direction means, for the arrow's label: "Oldest first".
    public func label(descending: Bool) -> String {
        switch self {
        case .number: return descending ? "Highest number first" : "Lowest number first"
        case .source: return descending ? "Newest first" : "Oldest first"
        case .uploaded: return descending ? "Newest uploads first" : "Oldest uploads first"
        case .name: return descending ? "Z to A" : "A to Z"
        }
    }
}

/// A three-way filter: off, only these, or hide these.
public enum ChapterTriState: String, Codable, CaseIterable, Identifiable, Sendable {
    case any, only, hide
    public var id: String { rawValue }
    public var title: String { switch self { case .any: return "Any"; case .only: return "Only"; case .hide: return "Hide" } }
    func keeps(_ matches: Bool) -> Bool {
        switch self { case .any: return true; case .only: return matches; case .hide: return !matches }
    }
}

public enum ChapterReadFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all, unread, read
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

/// Show every group's chapters except hidden ones, or rank groups and show one
/// version of each chapter from the best group that has it.
public enum ChapterGroupMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case filter, priority
    public var id: String { rawValue }
    public var title: String { self == .filter ? "Filter" : "Priority" }
}

/// How one series' chapter list is sorted and filtered.
public struct ChapterListOptions: Codable, Hashable, Sendable {
    public var sort: ChapterSortKey
    public var descending: Bool
    public var read: ChapterReadFilter
    public var bookmarked: ChapterTriState
    public var downloaded: ChapterTriState
    public var groupMode: ChapterGroupMode
    /// Groups left out in filter mode. Stored as hidden, so a new group shows up.
    public var hiddenGroups: [String]
    /// Preferred groups, best first, in priority mode. Unlisted groups come after.
    public var groupPriority: [String]

    public init(sort: ChapterSortKey = .source, descending: Bool = false, read: ChapterReadFilter = .all,
                bookmarked: ChapterTriState = .any, downloaded: ChapterTriState = .any, groupMode: ChapterGroupMode = .filter,
                hiddenGroups: [String] = [], groupPriority: [String] = []) {
        self.sort = sort; self.descending = descending; self.read = read; self.bookmarked = bookmarked
        self.downloaded = downloaded; self.groupMode = groupMode
        self.hiddenGroups = Array(Self.unique(hiddenGroups).prefix(200)); self.groupPriority = Array(Self.unique(groupPriority).prefix(200))
    }
    private enum CodingKeys: String, CodingKey { case sort, descending, read, bookmarked, downloaded, groupMode, hiddenGroups, groupPriority }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(sort: (try? c.decode(ChapterSortKey.self, forKey: .sort)) ?? .source,
                  descending: (try? c.decode(Bool.self, forKey: .descending)) ?? false,
                  read: (try? c.decode(ChapterReadFilter.self, forKey: .read)) ?? .all,
                  bookmarked: (try? c.decode(ChapterTriState.self, forKey: .bookmarked)) ?? .any,
                  downloaded: (try? c.decode(ChapterTriState.self, forKey: .downloaded)) ?? .any,
                  groupMode: (try? c.decode(ChapterGroupMode.self, forKey: .groupMode)) ?? .filter,
                  hiddenGroups: (try? c.decode([String].self, forKey: .hiddenGroups)) ?? [],
                  groupPriority: (try? c.decode([String].self, forKey: .groupPriority)) ?? [])
    }
    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Filters that hide chapters (sorting and priority order don't count).
    public var activeFilterCount: Int {
        (read == .all ? 0 : 1) + (bookmarked == .any ? 0 : 1) + (downloaded == .any ? 0 : 1)
            + (groupMode == .filter && !hiddenGroups.isEmpty ? 1 : 0) + (groupMode == .priority ? 1 : 0)
    }
    public var isFiltering: Bool { activeFilterCount > 0 }
    /// The parts that make sense for every series: sorting and status filters, not groups.
    public var general: ChapterListOptions {
        ChapterListOptions(sort: sort, descending: descending, read: read, bookmarked: bookmarked, downloaded: downloaded)
    }
    /// The filters cleared, keeping how the list is sorted.
    public var withoutFilters: ChapterListOptions { ChapterListOptions(sort: sort, descending: descending, groupPriority: groupPriority) }
}

/// A scanlation group and how many chapters it has, for the group list.
public struct ChapterGroupCount: Hashable, Identifiable, Sendable {
    public let name: String
    public let count: Int
    public var id: String { name }
}

/// The list as shown: chapters in order, plus versions folded away by group priority.
public struct ChapterListResult: Sendable {
    public let chapters: [SourceMangaChapter]
    /// Other groups' versions of a shown chapter, by the shown chapter's URL.
    public let alternates: [String: [SourceMangaChapter]]
    public let total: Int
    public init(chapters: [SourceMangaChapter], alternates: [String: [SourceMangaChapter]], total: Int) {
        self.chapters = chapters; self.alternates = alternates; self.total = total
    }
}

public enum ChapterList {
    /// The label for chapters without a group.
    public static let noGroup = "No group"

    public static func group(of chapter: SourceMangaChapter) -> String {
        MangaChapterBrowsing.scanlator(chapter.scanlator) ?? noGroup
    }
    /// Groups in the order they first appear, with chapter counts.
    public static func groups(_ chapters: [SourceMangaChapter]) -> [ChapterGroupCount] {
        var counts: [String: Int] = [:], order: [String] = []
        for chapter in chapters {
            let name = group(of: chapter)
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        return order.map { ChapterGroupCount(name: $0, count: counts[$0]!) }
    }
    /// Groups in priority order: ranked ones first, then the rest as they appear.
    public static func ranked(_ groups: [ChapterGroupCount], priority: [String]) -> [ChapterGroupCount] {
        let byName = Dictionary(uniqueKeysWithValues: groups.map { ($0.name, $0) })
        let ranked = priority.compactMap { byName[$0] }
        let rankedNames = Set(ranked.map(\.name))
        return ranked + groups.filter { !rankedNames.contains($0.name) }
    }

    /// Filter, fold by group priority, then sort. `chapters` is in source order.
    public static func arrange(_ chapters: [SourceMangaChapter], options: ChapterListOptions, record: MangaReadingRecord?,
                               query: String = "", downloaded: Set<String> = []) -> ChapterListResult {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let completed = Set((record?.positions ?? []).filter(\.completed).map(\.chapterURL))
        let bookmarks = Set(record?.bookmarks ?? [])
        let hidden = options.groupMode == .filter ? Set(options.hiddenGroups) : []
        let index = Dictionary(chapters.enumerated().map { ($0.element.url, $0.offset) }, uniquingKeysWith: { first, _ in first })

        var kept = chapters.filter { chapter in
            guard !hidden.contains(group(of: chapter)) else { return false }
            switch options.read {
            case .all: break
            case .unread: if completed.contains(chapter.url) { return false }
            case .read: if !completed.contains(chapter.url) { return false }
            }
            guard options.bookmarked.keeps(bookmarks.contains(chapter.url)),
                  options.downloaded.keeps(downloaded.contains(chapter.url)) else { return false }
            return query.isEmpty || chapter.name.localizedCaseInsensitiveContains(query) ||
                chapter.chapterNumber.map { String(format: "%g", $0).localizedCaseInsensitiveContains(query) } == true
        }

        var alternates: [String: [SourceMangaChapter]] = [:]
        if options.groupMode == .priority {
            let ranking = ranked(groups(chapters), priority: options.groupPriority).map(\.name)
            let rank = Dictionary(uniqueKeysWithValues: ranking.enumerated().map { ($0.element, $0.offset) })
            var best: [Double: SourceMangaChapter] = [:]
            for chapter in kept {
                // Only numbered chapters can be matched across groups; the rest are all kept.
                guard let number = chapter.chapterNumber, number >= 0 else { continue }
                if let current = best[number] {
                    let better = (rank[group(of: chapter)] ?? .max) < (rank[group(of: current)] ?? .max)
                    if better { best[number] = chapter }
                } else { best[number] = chapter }
            }
            kept = kept.filter { chapter in
                guard let number = chapter.chapterNumber, number >= 0, let chosen = best[number] else { return true }
                if chosen.url != chapter.url { alternates[chosen.url, default: []].append(chapter); return false }
                return true
            }
        }

        func compare<T: Comparable>(_ x: T?, _ y: T?) -> ComparisonResult? {
            switch (x, y) {
            case let (x?, y?): return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame
            default: return nil
            }
        }
        let sorted = kept.sorted { a, b in
            let ia = index[a.url] ?? 0, ib = index[b.url] ?? 0
            let known: (Bool, Bool)
            let order: ComparisonResult?
            switch options.sort {
            case .source: known = (true, true); order = compare(ia, ib)
            case .number:
                let x = a.chapterNumber.flatMap { $0 >= 0 ? $0 : nil }, y = b.chapterNumber.flatMap { $0 >= 0 ? $0 : nil }
                known = (x != nil, y != nil); order = compare(x, y)
            case .uploaded:
                let x = a.uploadedAt > 0 ? a.uploadedAt : nil, y = b.uploadedAt > 0 ? b.uploadedAt : nil
                known = (x != nil, y != nil); order = compare(x, y)
            case .name: known = (true, true); order = a.name.localizedStandardCompare(b.name)
            }
            // Chapters without a number or date go last either way.
            if known.0 != known.1 { return known.0 }
            // Ties keep source order, so the list never jumps between refreshes.
            guard let order, order != .orderedSame else { return options.descending ? ia > ib : ia < ib }
            return options.descending ? order == .orderedDescending : order == .orderedAscending
        }
        return ChapterListResult(chapters: sorted, alternates: alternates, total: chapters.count)
    }
}

/// Chapter list settings for every series, plus the defaults series start with.
public struct ChapterListPreferences: Equatable, Sendable {
    public static let storageKey = "chapters.preferences.v1"
    /// The older single "Newest first" switch becomes the default direction.
    public static let legacyNewestFirstKey = "manga.chaptersNewestFirst"
    public static let seriesLimit = 600
    public private(set) var defaults: ChapterListOptions
    private var series: [String: Entry]
    private struct Entry: Codable, Equatable, Sendable { var options: ChapterListOptions; var used: Date }
    private struct Stored: Codable { var defaults: ChapterListOptions; var series: [String: Entry] }

    public init(defaults: ChapterListOptions = .init()) { self.defaults = defaults.general; series = [:] }
    public init(saved: String?, legacyNewestFirst: Bool = false) {
        guard let data = saved?.data(using: .utf8), data.count <= 2_000_000,
              let value = try? JSONDecoder().decode(Stored.self, from: data) else {
            self.init(defaults: ChapterListOptions(descending: legacyNewestFirst)); return
        }
        defaults = value.defaults.general
        series = value.series.filter { !$0.key.isEmpty }
        trim()
    }
    public var saved: String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let decoderSafe = Stored(defaults: defaults, series: series)
        return String(decoding: (try? encoder.encode(decoderSafe)) ?? Data(), as: UTF8.self)
    }
    public func options(for key: String) -> ChapterListOptions { series[key]?.options ?? defaults }
    public func hasOwnSettings(_ key: String) -> Bool { series[key] != nil }
    public mutating func set(_ options: ChapterListOptions, for key: String, now: Date = Date()) {
        guard !key.isEmpty else { return }
        series[key] = Entry(options: options, used: now); trim()
    }
    /// Back to the defaults for this series.
    public mutating func reset(_ key: String) { series[key] = nil }
    public mutating func setDefaults(_ options: ChapterListOptions) { defaults = options.general }
    /// Make these the defaults and use them everywhere. Each series keeps its own
    /// group choices, since groups differ from series to series.
    public mutating func applyEverywhere(_ options: ChapterListOptions) {
        defaults = options.general
        series = series.compactMapValues { entry in
            let mine = entry.options
            guard !mine.hiddenGroups.isEmpty || mine.groupMode == .priority || !mine.groupPriority.isEmpty else { return nil }
            var merged = options.general
            merged.groupMode = mine.groupMode; merged.hiddenGroups = mine.hiddenGroups; merged.groupPriority = mine.groupPriority
            return Entry(options: merged, used: entry.used)
        }
    }
    public var customizedCount: Int { series.count }
    private mutating func trim() {
        guard series.count > Self.seriesLimit else { return }
        let keep = series.sorted { $0.value.used > $1.value.used }.prefix(Self.seriesLimit)
        series = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }
}
