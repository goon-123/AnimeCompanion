import Foundation

public struct MangaSourceReference: Codable, Hashable, Identifiable, Sendable {
    public let extensionID: String
    public let sourceID: String
    public let name: String
    public let language: String
    public let homeURL: String
    public let adult: Bool
    public var id: String { Self.key([extensionID, sourceID]) }
    public init(extensionID: String, sourceID: String, name: String, language: String, homeURL: String, adult: Bool = false) {
        self.extensionID = extensionID; self.sourceID = sourceID; self.name = name
        self.language = language; self.homeURL = homeURL; self.adult = adult
    }
    public init(installation: InstalledMangaExtension, source: MangaRuntimeSource) {
        self.init(extensionID: installation.id, sourceID: source.id, name: source.name,
                  language: source.language, homeURL: source.homeURL, adult: installation.descriptor.adult)
    }
    static func key(_ components: [String]) -> String {
        components.map { Data($0.utf8).base64EncodedString() }.joined(separator: ".")
    }
}

public struct MangaTitleReference: Codable, Equatable, Identifiable, Sendable {
    public let source: MangaSourceReference
    public let manga: SourceManga
    public var id: String { MangaSourceReference.key([source.extensionID, source.sourceID, manga.url]) }
    public init(source: MangaSourceReference, manga: SourceManga) { self.source = source; self.manga = manga }
}

public struct MangaBook: Codable, Sendable {
    public let manga: SourceManga
    public let chapters: [SourceMangaChapter]
    public init(manga: SourceManga, chapters: [SourceMangaChapter]) { self.manga = manga; self.chapters = chapters }
}

public struct MangaReadingPosition: Codable, Equatable, Sendable {
    public let chapterURL: String
    public let chapterName: String
    public let pageIndex: Int
    public let pageCount: Int
    /// Position of the viewport's top edge within this source image, including tall strips.
    public let fraction: Double
    public let completed: Bool
    public let updatedAt: Date
    public init(chapterURL: String, chapterName: String, pageIndex: Int, pageCount: Int,
                fraction: Double, completed: Bool = false, updatedAt: Date = Date()) {
        self.chapterURL = chapterURL; self.chapterName = chapterName
        self.pageCount = min(5000, max(0, pageCount))
        self.pageIndex = min(max(0, pageIndex), max(0, self.pageCount - 1))
        self.fraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
        self.completed = completed; self.updatedAt = updatedAt
    }
    public func clamped(to count: Int) -> MangaReadingPosition {
        MangaReadingPosition(chapterURL: chapterURL, chapterName: chapterName, pageIndex: pageIndex,
                             pageCount: count, fraction: fraction, completed: completed, updatedAt: updatedAt)
    }
    private enum CodingKeys: String, CodingKey { case chapterURL, chapterName, pageIndex, pageCount, fraction, completed, updatedAt }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(chapterURL: try c.decode(String.self, forKey: .chapterURL), chapterName: try c.decode(String.self, forKey: .chapterName),
                  pageIndex: try c.decode(Int.self, forKey: .pageIndex), pageCount: try c.decode(Int.self, forKey: .pageCount),
                  fraction: try c.decode(Double.self, forKey: .fraction), completed: try c.decode(Bool.self, forKey: .completed),
                  updatedAt: try c.decode(Date.self, forKey: .updatedAt))
    }
}

public struct MangaReadingRecord: Codable, Identifiable, Sendable {
    public var title: MangaTitleReference
    public var saved: Bool
    public let addedAt: Date
    public var lastReadAt: Date?
    public var lastChapterURL: String?
    public var chapterURLs: [String]?
    public var savedAt: Date?
    /// Bookmarked chapter URLs. `nil` until the first bookmark, so older saves decode unchanged.
    public var bookmarks: Set<String>?
    /// Chapter numbers matching `chapterURLs` (-1 where a chapter has none), for linked sources.
    public var chapterNumbers: [Double]?
    /// The last loaded chapter list in brief, for comparing linked sources.
    public var chapterDigest: MangaChapterDigest?
    public var unreadCount: Int? {
        guard let chapterURLs else { return nil }
        let read = Set(positions.filter(\.completed).map(\.chapterURL))
        return chapterURLs.filter { !read.contains($0) }.count
    }
    public var positions: [MangaReadingPosition]
    public var id: String { title.id }
    public init(title: MangaTitleReference, saved: Bool = false, addedAt: Date = Date()) {
        self.title = title; self.saved = saved; self.addedAt = addedAt; positions = []
    }
    public func position(for chapter: String) -> MangaReadingPosition? { positions.first { $0.chapterURL == chapter } }
}

public struct WebtoonPreferences: Codable, Equatable, Sendable {
    public enum Background: String, Codable, CaseIterable, Sendable { case black, charcoal, paper }
    public static let scrollSpeedRange = 15.0...1200.0
    public var background = Background.black
    public var sidePadding = 0.0
    /// Points per second; shown as a multiple (`WebtoonScrollSpeed`).
    public var autoScrollSpeed = WebtoonScrollSpeed.baseline
    public var holdScrollSpeed = WebtoonScrollSpeed.baseline
    /// A tap in the hand at each speed while sliding a held finger.
    public var speedHaptics = true
    public var holdToScroll = true
    /// Off: sliding a held finger down goes faster. On: sliding it up does.
    public var holdInverted = false
    public var keepAwake = true
    public var autoLoadNextChapter = true
    public init() {}
    public mutating func normalize() {
        sidePadding = sidePadding.isFinite ? min(0.12, max(0, sidePadding)) : 0
        autoScrollSpeed = Self.allowed(autoScrollSpeed); holdScrollSpeed = Self.allowed(holdScrollSpeed)
    }
    private static func allowed(_ speed: Double) -> Double {
        speed.isFinite ? min(scrollSpeedRange.upperBound, max(scrollSpeedRange.lowerBound, speed)) : WebtoonScrollSpeed.baseline
    }
    private enum CodingKeys: String, CodingKey { case background, sidePadding, autoScrollSpeed, holdScrollSpeed, speedHaptics, holdToScroll, holdInverted, keepAwake, autoLoadNextChapter }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        background = try c.decodeIfPresent(Background.self, forKey: .background) ?? .black
        sidePadding = try c.decodeIfPresent(Double.self, forKey: .sidePadding) ?? 0
        autoScrollSpeed = try c.decodeIfPresent(Double.self, forKey: .autoScrollSpeed) ?? WebtoonScrollSpeed.baseline
        // One speed used to serve both.
        holdScrollSpeed = try c.decodeIfPresent(Double.self, forKey: .holdScrollSpeed) ?? autoScrollSpeed
        speedHaptics = try c.decodeIfPresent(Bool.self, forKey: .speedHaptics) ?? true
        holdToScroll = try c.decodeIfPresent(Bool.self, forKey: .holdToScroll) ?? true
        holdInverted = try c.decodeIfPresent(Bool.self, forKey: .holdInverted) ?? false
        keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? true
        autoLoadNextChapter = try c.decodeIfPresent(Bool.self, forKey: .autoLoadNextChapter) ?? true
        normalize()
    }
}

public struct MangaReadingState: Codable, Sendable {
    public var schemaVersion = 1
    public var revision: UInt64 = 0
    public var records: [MangaReadingRecord] = []
    public var pinnedSources: Set<String> = []
    public var recentSources: [String] = []
    public var preferences = WebtoonPreferences()
    /// Saved series linked across sources. `nil` until the first link, so older saves decode unchanged.
    public var groups: [MangaSeriesGroup]?
    public init() {}
    public func record(_ id: String) -> MangaReadingRecord? { records.first { $0.id == id } }
    public mutating func save(_ title: MangaTitleReference, saved: Bool) {
        let index = ensure(title)
        if saved && !records[index].saved { records[index].savedAt = Date() }
        records[index].saved = saved
    }
    public mutating func updateMetadata(_ title: MangaTitleReference) {
        guard let i = records.firstIndex(where: { $0.id == title.id }) else { return }
        records[i].title = title
    }
    /// Hide recent-reading entries without deleting saved titles or resume positions.
    public mutating func clearHistory() {
        for index in records.indices { records[index].lastReadAt = nil }
    }
    /// Hide one title from history; its saved state and resume positions stay.
    public mutating func removeFromHistory(_ id: String) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].lastReadAt = nil
    }
    public mutating func record(_ title: MangaTitleReference, position: MangaReadingPosition) {
        guard !position.chapterURL.isEmpty, position.pageCount > 0 else { return }
        let i = ensure(title)
        let previous = records[i].position(for: position.chapterURL)
        guard previous == nil || previous!.updatedAt <= position.updatedAt else { return }
        let normalized = MangaReadingPosition(chapterURL: position.chapterURL, chapterName: position.chapterName,
            pageIndex: position.pageIndex, pageCount: position.pageCount, fraction: position.fraction,
            completed: position.completed || previous?.completed == true, updatedAt: position.updatedAt)
        records[i].positions.removeAll { $0.chapterURL == normalized.chapterURL }
        records[i].positions.append(normalized)
        if records[i].lastReadAt == nil || records[i].lastReadAt! <= normalized.updatedAt {
            records[i].lastReadAt = normalized.updatedAt; records[i].lastChapterURL = normalized.chapterURL
        }
        if normalized.completed && previous?.completed != true {
            syncLinkedProgress(from: title.id, chapters: [normalized.chapterURL], unread: false, now: normalized.updatedAt)
        }
    }
    public mutating func mark(_ title: MangaTitleReference, chapter: SourceMangaChapter, read: Bool, now: Date = Date()) {
        let i = ensure(title)
        let previous = records[i].position(for: chapter.url)
        records[i].positions.removeAll { $0.chapterURL == chapter.url }
        records[i].positions.append(MangaReadingPosition(chapterURL: chapter.url, chapterName: chapter.name,
            pageIndex: read ? max(0, (previous?.pageCount ?? 1) - 1) : 0, pageCount: previous?.pageCount ?? 0,
            fraction: read ? 1 : 0, completed: read, updatedAt: now))
        syncLinkedProgress(from: title.id, chapters: [chapter.url], unread: true, now: now)
    }
    public mutating func visitSource(_ id: String) {
        recentSources.removeAll { $0 == id }; recentSources.insert(id, at: 0)
        recentSources = Array(recentSources.prefix(20))
    }
    /// The sources read from most come first: a series read from one on a day
    /// counts once, over the last three months and then ever. Then the ones
    /// opened lately, then the rest as they were.
    public func byUse(_ sources: [MangaSourceReference], now: Date = Date()) -> [MangaSourceReference] {
        var lately: [String: Int] = [:], ever: [String: Int] = [:]
        let start = now.addingTimeInterval(-90 * 86400)
        for record in records {
            var days = Set<Int>(), recentDays = Set<Int>()
            // Chapters marked read by hand, or by a linked source, have no pages.
            for position in record.positions where position.pageCount > 0 {
                let day = Int((position.updatedAt.timeIntervalSince1970 / 86400).rounded(.down))
                days.insert(day)
                if position.updatedAt >= start { recentDays.insert(day) }
            }
            ever[record.title.source.id, default: 0] += days.count
            lately[record.title.source.id, default: 0] += recentDays.count
        }
        let opened = Dictionary(recentSources.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        func rank(_ id: String) -> [Int] { [-(lately[id] ?? 0), -(ever[id] ?? 0), opened[id] ?? Int.max] }
        return sources.enumerated().map { (rank: rank($0.element.id) + [$0.offset], source: $0.element) }
            .sorted { $0.rank.lexicographicallyPrecedes($1.rank) }.map(\.source)
    }
    /// One storage mutation for a confirmed batch; keep history and resume selection.
    public mutating func mark(_ title: MangaTitleReference, chapters: [SourceMangaChapter], read: Bool, now: Date = Date()) {
        let existing = record(title.id)?.positions ?? []
        let previous = Dictionary(existing.map { ($0.chapterURL, $0) }, uniquingKeysWith: { _, latest in latest })
        var seen = Set<String>()
        let unique = chapters.filter { !$0.url.isEmpty && seen.insert($0.url).inserted }
        guard !unique.isEmpty else { return }
        let retained = existing.filter { !seen.contains($0.chapterURL) }
        // Keep the existing storage bound, including positions for source chapters no longer listed.
        guard retained.count + unique.count <= 10000 else { return }
        let i = ensure(title)
        records[i].positions = retained + unique.map { chapter in
            let point = previous[chapter.url]
            return MangaReadingPosition(chapterURL: chapter.url, chapterName: chapter.name,
                pageIndex: read ? max(0, (point?.pageCount ?? 1) - 1) : 0,
                pageCount: point?.pageCount ?? 0, fraction: read ? 1 : 0, completed: read, updatedAt: now)
        }
        syncLinkedProgress(from: title.id, chapters: unique.map(\.url), unread: true, now: now)
    }
    private mutating func ensure(_ title: MangaTitleReference) -> Int {
        if let index = records.firstIndex(where: { $0.id == title.id }) {
            records[index].title = title; return index
        }
        records.append(MangaReadingRecord(title: title)); return records.count - 1
    }
}

public enum MangaChapterSequence {
    /// Preserve source adjacency and specials; reverse a descending feed as a whole.
    /// Actual extension chapter numbers take precedence over name/date hints.
    public static func readingOrder(_ chapters: [SourceMangaChapter]) -> [SourceMangaChapter] {
        var seen = Set<String>()
        let unique = chapters.filter { !$0.url.isEmpty && seen.insert($0.url).inserted }
        let numbers = unique.compactMap { number($0) }
        if let first = numbers.first, let last = numbers.last, first != last {
            return first > last ? Array(unique.reversed()) : unique
        }
        let dates = unique.map(\.uploadedAt).filter { $0 > 0 }
        if let first = dates.first, let last = dates.last, first != last {
            return first > last ? Array(unique.reversed()) : unique
        }
        // The source chapter-list convention is newest first.
        return Array(unique.reversed())
    }
    public static func nextToRead(_ chapters: [SourceMangaChapter], record: MangaReadingRecord?) -> SourceMangaChapter? {
        guard !chapters.isEmpty else { return nil }
        if let url = record?.lastChapterURL, let index = chapters.firstIndex(where: { $0.url == url }) {
            if record?.position(for: url)?.completed != true { return chapters[index] }
            if let next = chapters.dropFirst(index + 1).first(where: { record?.position(for: $0.url)?.completed != true }) { return next }
        }
        return chapters.first(where: { record?.position(for: $0.url)?.completed != true }) ?? chapters.first
    }
    /// The chapter's number: the extension's own, else one read from its name.
    public static func number(_ chapter: SourceMangaChapter) -> Double? {
        if let n = chapter.chapterNumber, n.isFinite, n > 0 { return n }
        let name = chapter.name
        let patterns = [#"(?i)(?:chapter|chap|ch\.?|episode|ep\.?)\s*#?\s*(\d+(?:\.\d+)?)"#, #"^\s*(\d+(?:\.\d+)?)(?:\s|$|:)"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
                  let range = Range(match.range(at: 1), in: name), let value = Double(name[range]) else { continue }
            return value
        }
        return chapter.chapterNumber == 0 ? 0 : nil
    }
}

public enum MangaReadingStorageError: LocalizedError {
    case unreadable, tooLarge
    public var errorDescription: String? {
        switch self {
        case .unreadable: return "Saved manga reading data could not be opened. Existing data has been kept."
        case .tooLarge: return "Reading data exceeds this device’s storage limit."
        }
    }
}

public actor MangaReadingStorage {
    private let persistence = AppDataSession()
    private let directory: URL
    private var state: MangaReadingState?
    public init(directory: URL) { self.directory = directory }
    public func load() throws -> MangaReadingState {
        if let state { return state }
        let path = directory.appendingPathComponent("reading.json")
        guard FileManager.default.fileExists(atPath: path.path) else {
            let empty = MangaReadingState(); state = empty; return empty
        }
        do {
            let data = try Data(contentsOf: path)
            guard data.count <= 16_000_000 else { throw MangaReadingStorageError.tooLarge }
            var value = try JSONDecoder().decode(MangaReadingState.self, from: data)
            guard value.schemaVersion == 1, value.records.count <= 5000,
                  Set(value.records.map(\.id)).count == value.records.count,
                  value.records.allSatisfy({ $0.positions.count <= 10000 &&
                      Set($0.positions.map(\.chapterURL)).count == $0.positions.count }),
                  (value.groups?.count ?? 0) <= 5000 else { throw MangaReadingStorageError.unreadable }
            value.preferences.normalize(); value.normalizeGroups(); state = value; return value
        } catch { throw MangaReadingStorageError.unreadable }
    }
    @discardableResult
    public func update(_ mutation: @Sendable (inout MangaReadingState) throws -> Void) throws -> MangaReadingState {
        return try persistence.perform {
            var value = try load()
            try mutation(&value); value.preferences.normalize(); value.normalizeGroups()
            guard value.revision < UInt64.max, value.records.count <= 5000,
                  value.records.allSatisfy({ $0.positions.count <= 10000 }) else { throw MangaReadingStorageError.tooLarge }
            value.revision += 1
            let data = try JSONEncoder().encode(value)
            guard data.count <= 16_000_000 else { throw MangaReadingStorageError.tooLarge }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try persistence.write(data, to: directory.appendingPathComponent("reading.json"), options: .atomic)
            state = value; return value
        }
    }
}
