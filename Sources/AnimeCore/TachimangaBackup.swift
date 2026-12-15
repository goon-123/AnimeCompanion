import Foundation

/// A library read from a Tachimanga backup: either the portable `.tachibk`
/// (Mihon's gzip protobuf) or Tachimanga's own full `.tmb` archive.
///
/// Only library data is read. A `.tmb` also holds the person's Tachimanga
/// account (its `Setting` and `SyncState` tables); AniNext never queries them.
public struct TachimangaBackup: Equatable, Sendable {
    public enum Format: String, Sendable {
        case tachibk, tmb
        public var label: String { self == .tmb ? "Full backup (.tmb)" : "Library backup (.tachibk)" }
    }

    public struct Source: Equatable, Hashable, Identifiable, Sendable {
        /// The extension's signed 64-bit source ID as text, the same form AniNext's runtime uses.
        public let id: String
        public let name: String
        public let language: String?
        public init(id: String, name: String, language: String? = nil) { self.id = id; self.name = name; self.language = language }
    }

    public struct Category: Equatable, Sendable {
        public let name: String
        public let order: Int
        public init(name: String, order: Int) { self.name = name; self.order = order }
    }

    public struct Chapter: Equatable, Sendable {
        public let url: String
        public let name: String
        public var read: Bool
        public var bookmarked: Bool
        /// Zero-based index of the last page viewed.
        public var lastPageRead: Int
        public var pageCount: Int?
        public var lastReadAt: Date?
        public var number: Double?
        public init(url: String, name: String, read: Bool = false, bookmarked: Bool = false, lastPageRead: Int = 0,
                    pageCount: Int? = nil, lastReadAt: Date? = nil, number: Double? = nil) {
            self.url = url; self.name = name; self.read = read; self.bookmarked = bookmarked
            self.lastPageRead = max(0, lastPageRead); self.pageCount = pageCount.flatMap { $0 > 0 ? $0 : nil }
            self.lastReadAt = lastReadAt; self.number = number
        }
        public var hasProgress: Bool { read || bookmarked || lastPageRead > 0 }
    }

    public struct Tracker: Equatable, Sendable {
        public let service: Int
        public let remoteID: Int64
        public let url: String?
        public let title: String?
        public init(service: Int, remoteID: Int64, url: String?, title: String?) {
            self.service = service; self.remoteID = remoteID; self.url = url; self.title = title
        }
        /// MangaBaka entries, recognised by their address (Tachimanga's tracker 11).
        public var mangaBakaID: Int? {
            if let url, let parsed = URL(string: url), let host = parsed.host?.lowercased(),
               host == "mangabaka.org" || host.hasSuffix(".mangabaka.org") || host == "mangabaka.dev" || host.hasSuffix(".mangabaka.dev") {
                let digits = parsed.pathComponents.reversed().first { Int($0) != nil }
                if let digits, let value = Int(digits), value > 0 { return value }
            }
            if service == 11, remoteID > 0, remoteID <= Int64(Int32.max) { return Int(remoteID) }
            return nil
        }
    }

    public struct Series: Equatable, Identifiable, Sendable {
        public var id: String { sourceID + "\n" + url }
        public var sourceID: String
        public var url: String
        public var title: String
        public var author: String
        public var artist: String
        public var description: String
        public var genres: [String]
        public var status: Int
        public var thumbnailURL: String
        public var addedAt: Date?
        /// In the Tachimanga library, as opposed to only in reading history.
        public var inLibrary: Bool
        public var categories: [String]
        /// Chapters with reading progress or a bookmark.
        public var chapters: [Chapter]
        /// Every chapter URL the backup knows, when it lists them all (`.tmb`).
        public var chapterURLs: [String]?
        public var lastReadAt: Date?
        public var lastChapterURL: String?
        public var trackers: [Tracker]
        public init(sourceID: String, url: String, title: String, author: String = "", artist: String = "", description: String = "",
                    genres: [String] = [], status: Int = 0, thumbnailURL: String = "", addedAt: Date? = nil, inLibrary: Bool = true,
                    categories: [String] = [], chapters: [Chapter] = [], chapterURLs: [String]? = nil, lastReadAt: Date? = nil,
                    lastChapterURL: String? = nil, trackers: [Tracker] = []) {
            self.sourceID = sourceID; self.url = url; self.title = title; self.author = author; self.artist = artist
            self.description = description; self.genres = genres; self.status = status; self.thumbnailURL = thumbnailURL
            self.addedAt = addedAt; self.inLibrary = inLibrary; self.categories = categories; self.chapters = chapters
            self.chapterURLs = chapterURLs; self.lastReadAt = lastReadAt; self.lastChapterURL = lastChapterURL; self.trackers = trackers
        }
        public var readCount: Int { chapters.filter(\.read).count }
        public var bookmarkCount: Int { chapters.filter(\.bookmarked).count }
        /// The chapter to resume: the history entry, else the most recently read chapter.
        public var resumeChapterURL: String? {
            lastChapterURL ?? chapters.filter { $0.lastReadAt != nil }.max { ($0.lastReadAt ?? .distantPast) < ($1.lastReadAt ?? .distantPast) }?.url
        }
    }

    public var format: Format
    public var createdAt: Date?
    public var sources: [Source]
    public var categories: [Category]
    public var series: [Series]

    public init(format: Format, createdAt: Date? = nil, sources: [Source], categories: [Category], series: [Series]) {
        self.format = format; self.createdAt = createdAt; self.sources = sources; self.categories = categories; self.series = series
    }

    public func source(_ id: String) -> Source? { sources.first { $0.id == id } }
    public var librarySeries: [Series] { series.filter(\.inLibrary) }
    public var historySeries: [Series] { series.filter { !$0.inLibrary } }

    /// Tachimanga mixes seconds and milliseconds; anything past 1973 in milliseconds is milliseconds.
    static func date(_ value: Int64?) -> Date? {
        guard let value, value > 0 else { return nil }
        let seconds = value > 100_000_000_000 ? Double(value) / 1000 : Double(value)
        return Date(timeIntervalSince1970: seconds)
    }
}

// MARK: Reading

public enum TachimangaBackupReader {
    /// Generous ceilings: a 2,000-series library is a few MB of protobuf and well under 1 GB of SQLite.
    static let protobufLimit: UInt64 = 512 << 20
    static let databaseLimit: UInt64 = 4 << 30
    static let archiveLimit: UInt64 = 4 << 30

    /// Reads a backup file. Work happens on the caller's task; call it off the main actor.
    public static func read(_ url: URL, temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws -> TachimangaBackup {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        if data.starts(with: [0x1F, 0x8B]) { return try tachibk(data) }
        if data.starts(with: [0x50, 0x4B]) { return try tmb(data, temporaryDirectory: temporaryDirectory) }
        // An uncompressed .tachibk starts straight with protobuf field 1 or 2.
        if url.pathExtension.lowercased() == "tachibk", let first = data.first, first == 0x0A || first == 0x12 {
            return try tachibk(data)
        }
        throw LibraryBackupError.unsupported
    }

    // MARK: .tachibk

    public static func tachibk(_ file: Data) throws -> TachimangaBackup {
        let data = file.starts(with: [0x1F, 0x8B]) ? try BackupInflate.gunzip(file, limit: protobufLimit) : file
        let root = try BackupProto(data)
        let categories = try root.messages(2).compactMap { message -> TachimangaBackup.Category? in
            guard let name = message.string(1), !name.isEmpty else { return nil }
            return .init(name: name, order: message.int(2) ?? 0)
        }
        let names = Dictionary(categories.map { ($0.order, $0.name) }, uniquingKeysWith: { first, _ in first })
        let sources = try root.messages(101).compactMap { message -> TachimangaBackup.Source? in
            guard let id = message.int64(2) else { return nil }
            return .init(id: String(id), name: message.string(1) ?? "Source \(id)")
        }
        var series: [TachimangaBackup.Series] = []
        for manga in try root.messages(1) {
            guard let source = manga.int64(1), let url = manga.string(2), !url.isEmpty else { continue }
            var history: [(url: String, date: Date?)] = []
            for entry in try manga.messages(104) {
                if let url = entry.string(1) { history.append((url, TachimangaBackup.date(entry.int64(2)))) }
            }
            let readAt = Dictionary(history.map { ($0.url, $0.date) }, uniquingKeysWith: { a, b in max(a ?? .distantPast, b ?? .distantPast) })
            let chapters = try manga.messages(16).compactMap { chapter -> TachimangaBackup.Chapter? in
                guard let url = chapter.string(1), !url.isEmpty else { return nil }
                let value = TachimangaBackup.Chapter(url: url, name: chapter.string(2) ?? "", read: chapter.bool(4) ?? false,
                    bookmarked: chapter.bool(5) ?? false, lastPageRead: chapter.int(6) ?? 0, pageCount: nil,
                    lastReadAt: readAt[url] ?? nil, number: chapter.float(9).map { Double($0) }.flatMap { $0 >= 0 ? $0 : nil })
                return value.hasProgress || value.lastReadAt != nil ? value : nil
            }
            let latest = history.filter { $0.date != nil }.max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
            let trackers = try manga.messages(18).map { track in
                TachimangaBackup.Tracker(service: track.int(1) ?? 0, remoteID: track.int64(100) ?? track.int64(3) ?? 0,
                                         url: track.string(4), title: track.string(5))
            }
            series.append(.init(sourceID: String(source), url: url, title: manga.string(3) ?? url,
                author: manga.string(5) ?? "", artist: manga.string(4) ?? "", description: manga.string(6) ?? "",
                genres: manga.strings(7), status: manga.int(8) ?? 0, thumbnailURL: manga.string(9) ?? "",
                addedAt: TachimangaBackup.date(manga.int64(13)), inLibrary: manga.bool(100) ?? true,
                categories: unique(manga.int64s(17).compactMap { names[Int(truncatingIfNeeded: $0)] }),
                chapters: chapters, chapterURLs: nil, lastReadAt: latest?.date, lastChapterURL: latest?.url, trackers: trackers))
        }
        guard !series.isEmpty else { throw LibraryBackupError.empty }
        return TachimangaBackup(format: .tachibk, createdAt: nil, sources: sources, categories: categories.sorted { $0.order < $1.order }, series: series)
    }

    // MARK: .tmb

    public static func tmb(_ file: Data, temporaryDirectory: URL) throws -> TachimangaBackup {
        let outer = try BackupZip(file)
        struct Meta: Decodable { let createAt: Int64? }
        var created: Date?
        if let meta = outer.entry("meta.json"), let value = try? JSONDecoder().decode(Meta.self, from: outer.data(meta, limit: 1 << 20)) {
            created = TachimangaBackup.date(value.createAt)
        }
        let folder = temporaryDirectory.appendingPathComponent("tachimanga-import-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // The database holds the Tachimanga account too: remove every copy as soon as it has been read.
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = folder.appendingPathComponent("library.db")
        if let direct = outer.entry("tachimanga.db") {
            try outer.write(direct, to: database, limit: databaseLimit)
        } else if let contents = outer.entry("contents.zip") {
            let inner = folder.appendingPathComponent("contents.zip")
            try outer.write(contents, to: inner, limit: archiveLimit)
            let archive = try BackupZip(try Data(contentsOf: inner, options: .alwaysMapped))
            guard let entry = archive.entry("tachimanga.db") else { throw LibraryBackupError.damaged("no library database") }
            try archive.write(entry, to: database, limit: databaseLimit)
            try? FileManager.default.removeItem(at: inner)
        } else {
            throw LibraryBackupError.unsupported
        }
        var backup = try TachimangaDatabase.read(database)
        backup.createdAt = created
        guard !backup.series.isEmpty else { throw LibraryBackupError.empty }
        return backup
    }

    static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
