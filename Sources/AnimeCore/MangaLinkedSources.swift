import Foundation

// MARK: Linked sources

/// One story saved from several sources, shown as one saved series. Each
/// source keeps its own record, so linking and unlinking never rewrites or
/// removes a source's progress, bookmarks or categories.
public struct MangaSeriesGroup: Codable, Equatable, Identifiable, Sendable {
    public static let maximumMembers = 16
    public let id: String
    /// Record IDs in the order they were linked.
    public var members: [String]
    /// The source the series opens with.
    public var preferred: String
    /// Copy read chapters between sources whose chapter numbers line up.
    public var syncsProgress: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: String = UUID().uuidString, members: [String], preferred: String? = nil,
                syncsProgress: Bool = true, createdAt: Date = Date()) {
        self.id = id
        self.members = members
        self.preferred = preferred.flatMap { members.contains($0) ? $0 : nil } ?? members.first ?? ""
        self.syncsProgress = syncsProgress
        self.createdAt = createdAt
        updatedAt = createdAt
    }

    private enum CodingKeys: String, CodingKey { case id, members, preferred, syncsProgress, createdAt, updatedAt }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        members = try c.decode([String].self, forKey: .members)
        preferred = try c.decodeIfPresent(String.self, forKey: .preferred) ?? members.first ?? ""
        syncsProgress = try c.decodeIfPresent(Bool.self, forKey: .syncsProgress) ?? true
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}

/// What a source's chapter list looked like the last time it was loaded.
public struct MangaChapterDigest: Codable, Equatable, Sendable {
    public let count: Int
    /// The highest chapter number in the list.
    public let latestNumber: Double?
    public let latestName: String
    /// The newest upload date the source gives.
    public let latestUpload: Date?
    public let checkedAt: Date

    public init(chapters: [SourceMangaChapter], checkedAt: Date) {
        count = chapters.count
        var top: (name: String, number: Double)?
        for chapter in chapters {
            guard let number = MangaChapterSequence.number(chapter), number.isFinite else { continue }
            if top == nil || number > top!.number { top = (chapter.name, number) }
        }
        latestNumber = top?.number
        latestName = top?.name ?? chapters.last?.name ?? ""
        latestUpload = chapters.map(\.uploadedAt).filter { $0 > 0 }.max().map { Date(timeIntervalSince1970: Double($0) / 1000) }
        self.checkedAt = checkedAt
    }
}

extension MangaReadingRecord {
    /// Keeps the chapter list's URLs and numbers so linked sources can be
    /// compared and share read chapters without loading every source again.
    public mutating func setChapters(_ chapters: [SourceMangaChapter], checkedAt: Date = Date()) {
        chapterURLs = chapters.map(\.url)
        chapterNumbers = chapters.map { chapter in
            MangaChapterSequence.number(chapter).flatMap { $0.isFinite && $0 >= 0 && $0 < 1_000_000 ? $0 : nil } ?? -1
        }
        chapterDigest = MangaChapterDigest(chapters: chapters, checkedAt: checkedAt)
    }

    /// Chapter numbers by URL: from the last chapter list, or else from saved chapter names.
    public var chapterNumberIndex: [String: Double] {
        var index: [String: Double] = [:]
        for position in positions {
            let chapter = SourceMangaChapter(url: position.chapterURL, name: position.chapterName)
            if let number = MangaChapterSequence.number(chapter), number.isFinite, number >= 0, number < 1_000_000 {
                index[position.chapterURL] = number
            }
        }
        if let urls = chapterURLs, let numbers = chapterNumbers, urls.count == numbers.count {
            for (url, number) in zip(urls, numbers) where number >= 0 { index[url] = number }
        }
        return index
    }

    /// Whole chapter numbers in the last chapter list, when most chapters have
    /// one and the numbering runs straight through. A list that starts over
    /// more than once (numbered per volume) can't be compared with others.
    public var listedWholeNumbers: Set<Int>? {
        guard let urls = chapterURLs, let numbers = chapterNumbers, numbers.count == urls.count, !numbers.isEmpty else { return nil }
        let known = numbers.filter { $0 >= 0 && $0 < 1_000_000 }
        guard !known.isEmpty, Double(known.count) >= Double(numbers.count) * 0.8 else { return nil }
        var restarts = 0
        for (previous, next) in zip(known, known.dropFirst()) where next < previous - 1 { restarts += 1 }
        guard restarts < 2 else { return nil }
        return Set(known.map { Int($0.rounded(.down)) })
    }

    /// Read chapters that are still in the source's chapter list.
    public var readListedCount: Int {
        let read = Set(positions.filter(\.completed).map(\.chapterURL))
        guard let urls = chapterURLs else { return read.count }
        return Set(urls).intersection(read).count
    }

    /// Gives every listed chapter with one of these numbers the read state it maps to.
    mutating func applyReadMarks(_ marks: [Double: Bool], now: Date) {
        guard let urls = chapterURLs, let numbers = chapterNumbers, urls.count == numbers.count else { return }
        for (url, number) in zip(urls, numbers) where number >= 0 {
            guard let read = marks[number] else { continue }
            let current = position(for: url)
            if read == (current?.completed == true) { continue }
            if current == nil && positions.count >= 10000 { continue }
            let mark = MangaReadingPosition(chapterURL: url, chapterName: current?.chapterName ?? Self.chapterName(number),
                                            pageIndex: read ? max(0, (current?.pageCount ?? 1) - 1) : 0,
                                            pageCount: current?.pageCount ?? 0, fraction: read ? 1 : 0,
                                            completed: read, updatedAt: now)
            positions.removeAll { $0.chapterURL == url }
            positions.append(mark)
        }
    }

    static func chapterName(_ number: Double) -> String {
        let text = number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
        return "Chapter " + text
    }
}

public enum MangaChapterNumbering {
    /// Two sources number chapters the same way when their lists overlap on at
    /// least half of the shorter list and neither runs on a different scale
    /// (for example, one restarting at 1 every volume).
    public static func compatible(_ a: MangaReadingRecord, _ b: MangaReadingRecord) -> Bool {
        guard let x = a.listedWholeNumbers, let y = b.listedWholeNumbers else { return false }
        return compatible(x, y)
    }

    public static func compatible(_ x: Set<Int>, _ y: Set<Int>) -> Bool {
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x.count >= 10, y.count >= 10, let high = x.max(), let other = y.max(), high > 0, other > 0 {
            let ratio = Double(high) / Double(other)
            guard ratio >= 1.0 / 3, ratio <= 3 else { return false }
        }
        let overlap = x.intersection(y).count
        return overlap > 0 && overlap * 2 >= min(x.count, y.count)
    }

    /// Whole chapters a list skips, from `start` up to its own latest chapter.
    public static func missing(_ numbers: Set<Int>, from start: Int) -> [ClosedRange<Int>] {
        guard let top = numbers.max() else { return [] }
        let lower = max(1, start)
        guard top >= lower, top - lower <= 20000 else { return [] }
        var ranges: [ClosedRange<Int>] = []
        var gapStart: Int?
        for number in lower...top {
            if numbers.contains(number) {
                if let first = gapStart { ranges.append(first...(number - 1)); gapStart = nil }
            } else if gapStart == nil {
                gapStart = number
            }
        }
        return ranges
    }
}

extension MangaReadingState {
    public var linkedGroups: [MangaSeriesGroup] { groups ?? [] }

    public func group(containing id: String) -> MangaSeriesGroup? { groups?.first { $0.members.contains(id) } }

    /// The record a saved series opens with: its preferred source when `id` is linked.
    public func preferredRecord(for id: String) -> MangaReadingRecord? {
        guard let group = group(containing: id) else { return record(id) }
        return record(group.preferred) ?? record(id)
    }

    /// Links records as one series. Series they already belong to are joined,
    /// keeping the oldest one's preferred source unless `preferred` is given.
    @discardableResult
    public mutating func link(_ ids: [String], preferred: String? = nil, now: Date = Date()) -> MangaSeriesGroup? {
        let known = Set(records.map(\.id))
        var joined: [MangaSeriesGroup] = []
        for id in ids where known.contains(id) {
            if let existing = group(containing: id), !joined.contains(where: { $0.id == existing.id }) { joined.append(existing) }
        }
        joined.sort { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        // Sources already linked keep their order; new ones follow.
        var members: [String] = []
        for existing in joined { for member in existing.members where !members.contains(member) { members.append(member) } }
        for id in ids where known.contains(id) && !members.contains(id) { members.append(id) }
        guard members.count >= 2, members.count <= MangaSeriesGroup.maximumMembers else { return nil }
        let base = joined.first
        var group = MangaSeriesGroup(id: base?.id ?? UUID().uuidString, members: members,
                                     preferred: preferred ?? base?.preferred ?? ids.first,
                                     syncsProgress: base?.syncsProgress ?? true, createdAt: base?.createdAt ?? now)
        group.updatedAt = now
        var list = (groups ?? []).filter { existing in !joined.contains { $0.id == existing.id } }
        list.append(group)
        groups = list
        reconcileLinkedProgress(group.id, now: now)
        return group
    }

    /// Takes one source out of its series. Its record, saved state and progress stay as they are.
    public mutating func unlink(_ id: String, now: Date = Date()) {
        guard var list = groups, let index = list.firstIndex(where: { $0.members.contains(id) }) else { return }
        list[index].members.removeAll { $0 == id }
        if list[index].members.count < 2 {
            list.remove(at: index)
        } else {
            if list[index].preferred == id { list[index].preferred = list[index].members[0] }
            list[index].updatedAt = now
        }
        groups = list.isEmpty ? nil : list
    }

    public mutating func setPreferred(_ id: String, now: Date = Date()) {
        guard var list = groups, let index = list.firstIndex(where: { $0.members.contains(id) }),
              list[index].preferred != id else { return }
        list[index].preferred = id
        list[index].updatedAt = now
        groups = list
    }

    public mutating func setSyncsProgress(_ on: Bool, group id: String, now: Date = Date()) {
        guard var list = groups, let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].syncsProgress = on
        list[index].updatedAt = now
        groups = list
        if on { reconcileLinkedProgress(id, now: now) }
    }

    /// Stores a freshly loaded chapter list and shares read chapters with linked sources.
    public mutating func setChapters(_ chapters: [SourceMangaChapter], for id: String, now: Date = Date()) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].setChapters(chapters, checkedAt: now)
        if let group = group(containing: id) { reconcileLinkedProgress(group.id, now: now) }
    }

    /// After read marks change in one source, gives the same chapter numbers
    /// in its linked sources the same mark, where numbering lines up. Page
    /// progress inside a chapter is never copied. With `unread`, chapters
    /// marked unread are copied too; otherwise only read marks are.
    public mutating func syncLinkedProgress(from id: String, chapters urls: [String], unread: Bool, now: Date = Date()) {
        guard let group = group(containing: id), group.syncsProgress, let source = record(id) else { return }
        let numbers = source.chapterNumberIndex
        var marks: [Double: Bool] = [:]
        for url in Set(urls) {
            guard let number = numbers[url] else { continue }
            let read = source.position(for: url)?.completed == true
            guard read || unread else { continue }
            marks[number] = (marks[number] ?? false) || read
        }
        guard !marks.isEmpty else { return }
        for member in group.members where member != id {
            guard let index = records.firstIndex(where: { $0.id == member }),
                  MangaChapterNumbering.compatible(source, records[index]) else { continue }
            records[index].applyReadMarks(marks, now: now)
        }
    }

    /// Copies every read chapter between linked sources whose numbering lines up.
    /// It only ever adds read marks, so nothing anyone read is lost.
    public mutating func reconcileLinkedProgress(_ groupID: String, now: Date = Date()) {
        guard let group = groups?.first(where: { $0.id == groupID }), group.syncsProgress else { return }
        let members = group.members.compactMap { id in records.firstIndex { $0.id == id } }
        guard members.count >= 2 else { return }
        var read: [Int: Set<Double>] = [:]
        for index in members {
            let numbers = records[index].chapterNumberIndex
            read[index] = Set(records[index].positions.filter(\.completed).compactMap { numbers[$0.chapterURL] })
        }
        let snapshot = records
        for target in members {
            var marks: [Double: Bool] = [:]
            for source in members where source != target && MangaChapterNumbering.compatible(snapshot[source], snapshot[target]) {
                for number in read[source] ?? [] where read[target]?.contains(number) != true { marks[number] = true }
            }
            if !marks.isEmpty { records[target].applyReadMarks(marks, now: now) }
        }
    }

    /// Drops links to records that no longer exist and joins series that share a record.
    public mutating func normalizeGroups() {
        guard let list = groups, !list.isEmpty else { groups = nil; return }
        let known = Set(records.map(\.id))
        var result: [MangaSeriesGroup] = []
        for var group in list.sorted(by: { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }) {
            var seen = Set<String>()
            group.members = group.members.filter { known.contains($0) && seen.insert($0).inserted }
            if !group.members.isEmpty { result.append(group) }
        }
        var merged = true
        while merged {
            merged = false
            search: for i in result.indices {
                for j in result.indices where j > i && !Set(result[i].members).isDisjoint(with: result[j].members) {
                    for member in result[j].members where !result[i].members.contains(member) { result[i].members.append(member) }
                    result[i].updatedAt = max(result[i].updatedAt, result[j].updatedAt)
                    result.remove(at: j)
                    merged = true
                    break search
                }
            }
        }
        result = result.compactMap { group in
            var group = group
            group.members = Array(group.members.prefix(MangaSeriesGroup.maximumMembers))
            guard group.members.count >= 2 else { return nil }
            if !group.members.contains(group.preferred) { group.preferred = group.members[0] }
            return group
        }
        groups = result.isEmpty ? nil : result
    }

    /// Saved series as the library shows them, with linked sources as one entry.
    /// A linked series shows while any of its sources is saved.
    public func libraryEntries(including include: (MangaReadingRecord) -> Bool = { _ in true }) -> [MangaLibraryEntry] {
        let byID = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var grouped = Set<String>()
        var entries: [MangaLibraryEntry] = []
        for group in groups ?? [] {
            grouped.formUnion(group.members)
            let members = group.members.compactMap { byID[$0] }.filter(include)
            guard let fallback = members.first(where: \.saved) else { continue }
            let primary = members.first { $0.id == group.preferred } ?? fallback
            let sources = [primary] + members.filter { $0.id != primary.id }
            entries.append(MangaLibraryEntry(id: "group." + group.id, group: group, primary: primary, sources: sources))
        }
        for record in records where record.saved && !grouped.contains(record.id) && include(record) {
            entries.append(MangaLibraryEntry(id: record.id, group: nil, primary: record, sources: [record]))
        }
        return entries
    }
}

/// A saved series: one source, or several linked sources shown together.
public struct MangaLibraryEntry: Identifiable, Sendable {
    public let id: String
    public let group: MangaSeriesGroup?
    /// The source the series shows and opens with.
    public let primary: MangaReadingRecord
    /// Every source of the series, the primary first.
    public let sources: [MangaReadingRecord]
    public init(id: String, group: MangaSeriesGroup?, primary: MangaReadingRecord, sources: [MangaReadingRecord]) {
        self.id = id; self.group = group; self.primary = primary; self.sources = sources
    }
    public var memberIDs: [String] { sources.map(\.id) }
    public var hasSeveralSources: Bool { sources.count > 1 }
    public var lastReadAt: Date? { sources.compactMap(\.lastReadAt).max() }
    public var savedAt: Date { sources.filter(\.saved).map { $0.savedAt ?? $0.addedAt }.min() ?? primary.addedAt }
    public func contains(_ id: String) -> Bool { sources.contains { $0.id == id } }
}

// MARK: Comparing sources

/// How a series' linked sources compare, from each source's last loaded chapter list.
public struct MangaSourceComparison: Sendable {
    public struct Row: Identifiable, Sendable {
        public let id: String
        public let count: Int?
        public let latest: Double?
        public let latestName: String?
        public let updatedAt: Date?
        public let checkedAt: Date?
        /// Whole chapters this source skips that linked sources start from.
        public let missing: [ClosedRange<Int>]
        /// Chapters behind the newest source, when numbering lines up.
        public let behind: Double?
        public let isNewest: Bool
        /// Chapter numbers line up with at least one other source, so `behind` and `missing` mean something.
        public let comparable: Bool
        /// Read chapters are shared with another source of the series.
        public let shares: Bool
        public let read: Int
        /// Different chapter numbers in the list. Fewer than `count` when chapters are listed more than once.
        public let distinct: Int?
        /// Among sources whose numbering lines up, this one has the highest chapter while another doesn't.
        public let hasLatestChapter: Bool
        /// The most chapter entries, whatever they are.
        public let hasMostChapters: Bool
        /// The most different chapters, among sources whose numbering lines up.
        public let isMostComplete: Bool
        /// The most recent upload.
        public let isMostRecent: Bool
        public var unread: Int? { count.map { max(0, $0 - read) } }
        /// Entries that repeat a chapter number, such as another group's version.
        public var repeated: Int { max(0, (count ?? 0) - (distinct ?? count ?? 0)) }
        public var missingCount: Int { missing.reduce(0) { $0 + $1.count } }
        public var loaded: Bool { checkedAt != nil }
    }

    public let rows: [Row]
    /// Two or more loaded sources number their chapters differently, so their
    /// chapters can't be compared one by one.
    public let hasDifferentNumbering: Bool

    public init(sources: [MangaReadingRecord], syncsProgress: Bool = true) {
        var wholes: [String: Set<Int>] = [:]
        for source in sources { if let numbers = source.listedWholeNumbers { wholes[source.id] = numbers } }
        let numbered = sources.filter { wholes[$0.id] != nil && $0.chapterDigest?.latestNumber != nil }
        // The source with the highest chapter, newest upload breaking ties.
        let best = numbered.max { a, b in
            let x = a.chapterDigest?.latestNumber ?? 0, y = b.chapterDigest?.latestNumber ?? 0
            if x != y { return x < y }
            return (a.chapterDigest?.latestUpload ?? .distantPast) < (b.chapterDigest?.latestUpload ?? .distantPast)
        }
        let top = best?.chapterDigest?.latestNumber
        let comparable = Set(numbered.filter { record in
            guard let best else { return false }
            return record.id == best.id || MangaChapterNumbering.compatible(record, best)
        }.map(\.id))
        let start = comparable.compactMap { wholes[$0]?.min() }.min() ?? 1
        let someoneBehind = sources.contains { record in
            guard comparable.contains(record.id), let top, let latest = record.chapterDigest?.latestNumber else { return false }
            return latest < top
        }
        // Without comparable numbering, the most recent upload stands in for the newest chapter.
        let newestID: String? = {
            if someoneBehind { return best?.id }
            guard comparable.count < 2 else { return nil }
            let dated = sources.compactMap { record in record.chapterDigest?.latestUpload.map { (record.id, $0) } }
            guard dated.count >= 2, let latest = dated.max(by: { $0.1 < $1.1 }),
                  dated.filter({ $0.1 == latest.1 }).count == 1 else { return nil }
            return latest.0
        }()
        // Only a single winner is worth a label.
        func winner<Value: Comparable>(_ values: [(id: String, value: Value)]) -> String? {
            guard values.count >= 2, let top = values.map(\.value).max() else { return nil }
            let best = values.filter { $0.value == top }
            return best.count == 1 ? best[0].id : nil
        }
        let mostChapters = winner(sources.compactMap { record in record.chapterDigest.map { (record.id, $0.count) } })
        let mostRecent = winner(sources.compactMap { record in record.chapterDigest?.latestUpload.map { (record.id, $0) } })
        let mostComplete = comparable.count < 2 ? nil : winner(comparable.map { id in (id, (wholes[id] ?? []).filter { $0 >= 1 }.count) })
        let loaded = sources.filter { ($0.chapterDigest?.count ?? 0) > 0 }
        hasDifferentNumbering = loaded.count >= 2 && loaded.contains { !comparable.contains($0.id) }
        rows = sources.map { record in
            let digest = record.chapterDigest
            let behind: Double? = {
                guard comparable.contains(record.id), let top, let latest = digest?.latestNumber, latest < top else { return nil }
                return top - latest
            }()
            let shares = syncsProgress && sources.contains { $0.id != record.id && MangaChapterNumbering.compatible($0, record) }
            let missing = comparable.contains(record.id) ? MangaChapterNumbering.missing(wholes[record.id] ?? [], from: start) : []
            let distinct = record.chapterNumbers.flatMap { numbers -> Int? in
                guard digest != nil, !numbers.isEmpty else { return nil }
                let known = numbers.filter { $0 >= 0 }
                return Set(known).count + (numbers.count - known.count)
            }
            return Row(id: record.id, count: digest?.count, latest: digest?.latestNumber, latestName: digest?.latestName,
                       updatedAt: digest?.latestUpload, checkedAt: digest?.checkedAt, missing: missing, behind: behind,
                       isNewest: record.id == newestID, comparable: comparable.count > 1 && comparable.contains(record.id),
                       shares: shares, read: record.readListedCount, distinct: distinct,
                       hasLatestChapter: someoneBehind && comparable.contains(record.id) && digest?.latestNumber != nil && digest?.latestNumber == top,
                       hasMostChapters: record.id == mostChapters, isMostComplete: record.id == mostComplete,
                       isMostRecent: record.id == mostRecent)
        }
    }

    public func row(_ id: String) -> Row? { rows.first { $0.id == id } }

    /// The source with newer chapters than `id`, and how many newer, when numbering lines up.
    public func newer(than id: String) -> (source: Row, chapters: Double)? {
        guard let current = row(id), let behind = current.behind, behind > 0,
              let leader = rows.first(where: { $0.isNewest }), leader.id != id else { return nil }
        return (leader, behind)
    }

    /// One line for a series page about its other sources. Nil until two
    /// sources have been loaded, or when there is nothing worth saying.
    public enum Hint: Equatable, Sendable {
        /// Another source goes this many chapters further.
        case newer(source: String, chapters: Double)
        /// Another source lists more entries. It may just repeat chapters.
        case moreChapters(source: String, by: Int)
        case upToDate
        case differentNumbering
    }

    public func hint(for id: String) -> Hint? {
        guard let current = row(id), current.loaded, rows.filter(\.loaded).count >= 2 else { return nil }
        if let newer = newer(than: id), newer.chapters >= 1 { return .newer(source: newer.source.id, chapters: newer.chapters) }
        guard current.comparable else { return hasDifferentNumbering ? .differentNumbering : nil }
        // Repeated versions of a chapter don't make a list longer.
        if let own = current.distinct, let fuller = rows.filter({ $0.id != id && $0.comparable }).max(by: { ($0.distinct ?? 0) < ($1.distinct ?? 0) }),
           let other = fuller.distinct, other > own { return .moreChapters(source: fuller.id, by: other - own) }
        return hasDifferentNumbering ? .differentNumbering : .upToDate
    }
}

// MARK: Finding duplicates

/// Finds saved series that look like the same story, for a person to confirm.
public enum MangaDuplicateFinder {
    /// Folded forms of a title: without case, accents, punctuation or
    /// bracketed notes such as "(Official)" or "[Colored]".
    public static func keys(_ title: String) -> [String] {
        let stripped = title.replacingOccurrences(of: #"[\(\[\{【（][^\)\]\}】）]*[\)\]\}】）]"#, with: " ", options: .regularExpression)
        var seen = Set<String>()
        return [SavedIdentity.normalize(title), SavedIdentity.normalize(stripped), SavedIdentity.normalize(SeriesTitleCleaner.clean(title))].filter { $0.count >= 2 && seen.insert($0).inserted }
    }

    /// Near-identical folded titles, such as one with a leading "The".
    public static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return !a.isEmpty }
        guard a.count >= 8, b.count >= 8 else { return false }
        return dice(a, b) >= 0.9
    }

    static func dice(_ a: String, _ b: String) -> Double {
        let x = bigrams(a), y = bigrams(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var counts: [String: Int] = [:]
        for gram in x { counts[gram, default: 0] += 1 }
        var common = 0
        for gram in y where (counts[gram] ?? 0) > 0 { counts[gram]! -= 1; common += 1 }
        return 2 * Double(common) / Double(x.count + y.count)
    }

    private static func bigrams(_ text: String) -> [String] {
        let characters = Array(text)
        guard characters.count > 1 else { return [] }
        return (0..<(characters.count - 1)).map { String(characters[$0...($0 + 1)]) }
    }

    /// Saved series that look like `title`, closest first. Series that
    /// already include this source are left out.
    public static func matches(for title: MangaTitleReference, alternateTitles: [String] = [],
                               in entries: [MangaLibraryEntry], identities: [String: SavedIdentity] = [:]) -> [MangaLibraryEntry] {
        let wanted = Set(([title.manga.title] + alternateTitles + (identities[title.id]?.titles ?? [])).flatMap(keys))
        guard !wanted.isEmpty else { return [] }
        let ids = identities[title.id]
        var scored: [(entry: MangaLibraryEntry, score: Int)] = []
        for entry in entries where !entry.contains(title.id) {
            var score = 0
            for source in entry.sources {
                let identity = identities[source.id]
                if let ids, let identity, Self.sameCatalogEntry(ids, identity) { score = max(score, 3) }
                let names = Set(([source.title.manga.title] + (identity?.titles ?? [])).flatMap(keys))
                if !names.isDisjoint(with: wanted) { score = max(score, 2); continue }
                if names.contains(where: { name in wanted.contains { similar(name, $0) } }) { score = max(score, 1) }
            }
            if score > 0 { scored.append((entry, score)) }
        }
        return scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return (a.entry.lastReadAt ?? a.entry.savedAt) > (b.entry.lastReadAt ?? b.entry.savedAt)
        }.map(\.entry)
    }

    private static func sameCatalogEntry(_ a: SavedIdentity, _ b: SavedIdentity) -> Bool {
        if let x = a.mangaBaka, let y = b.mangaBaka, x > 0, x == y { return true }
        if let x = a.aniList, let y = b.aniList, x > 0, x == y { return true }
        if let x = a.mal, let y = b.mal, x > 0, x == y { return true }
        return false
    }
}
