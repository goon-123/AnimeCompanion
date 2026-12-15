import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

/// Reads library tables from a Tachimanga `tachimanga.db`.
///
/// The database also stores the person's Tachimanga account (`Setting`) and
/// cloud-sync state (`SyncState`). Queries can only name the tables in
/// `Table`, so neither is ever read.
enum TachimangaDatabase {
    enum Table: String, CaseIterable {
        case source = "Source", manga = "Manga", chapter = "Chapter", chapterSync = "ChapterSync"
        case category = "Category", categoryManga = "CategoryManga", history = "History", track = "TrackRecord"
    }

    static func read(_ url: URL) throws -> TachimangaBackup {
        let db = try SQLiteReadOnly(url)
        var columns: [Table: Set<String>] = [:]
        for table in Table.allCases { columns[table] = try db.columns(table.rawValue) }
        guard let mangaColumns = columns[.manga], mangaColumns.contains("url"), mangaColumns.contains("source") else {
            throw LibraryBackupError.damaged("no library table")
        }
        /// A column when the table has it, else NULL, so older and newer Tachimanga versions both read.
        func column(_ table: Table, _ name: String, as alias: String? = nil) -> String {
            guard columns[table]?.contains(name) == true else { return "NULL" }
            let prefix: String = alias.map { $0 + "." } ?? ""
            return prefix + "\"" + name + "\""
        }
        func live(_ table: Table, alias: String? = nil) -> String {
            guard columns[table]?.contains("is_delete") == true else { return "1" }
            let prefix: String = alias.map { $0 + "." } ?? ""
            return "COALESCE(" + prefix + "is_delete, 0) = 0"
        }

        // Sources
        var sources: [TachimangaBackup.Source] = []
        if columns[.source]?.contains("id") == true {
            let sql: String = "SELECT id, " + column(.source, "name") + ", " + column(.source, "lang") + " FROM Source"
            try db.rows(sql, table: .source) { (row: SQLRow) in
                let id: String = String(row.int64(0))
                let name: String = row.text(1) ?? ("Source " + id)
                sources.append(TachimangaBackup.Source(id: id, name: name, language: row.text(2)))
            }
        }

        // Categories, without deleted ones or Tachimanga's built-in default
        var categoryNames: [Int64: String] = [:]
        var categories: [TachimangaBackup.Category] = []
        if columns[.category]?.contains("id") == true {
            let notDefault = columns[.category]?.contains("is_default") == true ? "COALESCE(is_default, 0) = 0" : "1"
            let sql: String = "SELECT id, " + column(.category, "name") + ", " + column(.category, "order")
                + " FROM Category WHERE " + live(.category) + " AND " + notDefault
            try db.rows(sql, table: .category) { (row: SQLRow) in
                guard let name = row.text(1), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                categoryNames[row.int64(0)] = name
                let order: Int = Int(truncatingIfNeeded: row.int64(2))
                categories.append(TachimangaBackup.Category(name: name, order: order))
            }
        }

        // History decides which series outside the library come along.
        var history: [Int64: (url: String?, date: Date?)] = [:]
        let historyFilter: String
        if let historyColumns = columns[.history], historyColumns.contains("manga_id") {
            let chapterJoin = columns[.chapter]?.contains("id") == true && historyColumns.contains("last_chapter_id")
            let urlColumn: String = chapterJoin ? "c.url" : "NULL"
            let join: String = chapterJoin ? "LEFT JOIN Chapter c ON c.id = h.last_chapter_id " : ""
            let sql: String = "SELECT h.manga_id, " + urlColumn + ", " + column(.history, "last_read_at", as: "h") + " FROM History h "
                + join + "WHERE " + live(.history, alias: "h")
            try db.rows(sql, table: .history) { (row: SQLRow) in
                let manga: Int64 = row.int64(0)
                let date: Date? = TachimangaBackup.date(row.int64(2))
                if let current = history[manga], (current.date ?? .distantPast) >= (date ?? .distantPast) { return }
                history[manga] = (url: row.text(1), date: date)
            }
            historyFilter = " OR id IN (SELECT manga_id FROM History WHERE " + live(.history) + ")"
        } else { historyFilter = "" }

        // Series in the library or in reading history
        var series: [Int64: TachimangaBackup.Series] = [:]
        var order: [Int64] = []
        let inLibrary = column(.manga, "in_library")
        let selection: String = "SELECT id FROM Manga WHERE COALESCE(" + inLibrary + ", 0) = 1" + historyFilter
        let mangaFields: [String] = ["id", "url", column(.manga, "title"), column(.manga, "author"), column(.manga, "artist"),
                                     column(.manga, "description"), column(.manga, "genre"), column(.manga, "status"),
                                     column(.manga, "thumbnail_url"), inLibrary, column(.manga, "in_library_at"), "source"]
        let mangaSQL: String = "SELECT " + mangaFields.joined(separator: ", ") + " FROM Manga WHERE COALESCE(" + inLibrary
            + ", 0) = 1" + historyFilter + " ORDER BY id"
        try db.rows(mangaSQL, table: .manga) { (row: SQLRow) in
            guard let url = row.text(1), !url.isEmpty else { return }
            let id: Int64 = row.int64(0)
            let genres: [String] = (row.text(6) ?? "").split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            var value = TachimangaBackup.Series(sourceID: String(row.int64(11)), url: url, title: row.text(2) ?? url)
            value.author = row.text(3) ?? ""
            value.artist = row.text(4) ?? ""
            value.description = row.text(5) ?? ""
            value.genres = genres
            value.status = Int(truncatingIfNeeded: row.int64(7))
            value.thumbnailURL = row.text(8) ?? ""
            value.addedAt = TachimangaBackup.date(row.int64(10))
            value.inLibrary = row.int64(9) == 1
            value.chapterURLs = []
            value.lastReadAt = history[id]?.date ?? nil
            value.lastChapterURL = history[id]?.url ?? nil
            series[id] = value
            order.append(id)
        }

        // Categories per series
        if columns[.categoryManga]?.isSuperset(of: ["manga", "category"]) == true {
            try db.rows("SELECT manga, category FROM CategoryManga ORDER BY id", table: .categoryManga) { (row: SQLRow) in
                let manga: Int64 = row.int64(0)
                guard let name = categoryNames[row.int64(1)], var value = series[manga], !value.categories.contains(name) else { return }
                value.categories.append(name)
                series[manga] = value
            }
        }

        // Chapters: every URL for unread counts, full detail for chapters with progress
        var chapterIndex: [Int64: [String: Int]] = [:]
        if let chapterColumns = columns[.chapter], chapterColumns.isSuperset(of: ["manga", "url"]) {
            // Tachimanga numbers chapters newest first; read them oldest first.
            let sort = chapterColumns.contains("source_order") ? "manga, source_order DESC, id" : "manga, id"
            let fields: [String] = ["manga", "url", column(.chapter, "name"), column(.chapter, "read"), column(.chapter, "bookmark"),
                                    column(.chapter, "last_page_read"), column(.chapter, "page_count"), column(.chapter, "last_read_at"),
                                    column(.chapter, "chapter_number")]
            let sql: String = "SELECT " + fields.joined(separator: ", ") + " FROM Chapter WHERE manga IN (" + selection + ") ORDER BY " + sort
            try db.rows(sql, table: .chapter) { (row: SQLRow) in
                let manga: Int64 = row.int64(0)
                guard let url = row.text(1), !url.isEmpty, var value = series[manga] else { return }
                value.chapterURLs?.append(url)
                var chapter = TachimangaBackup.Chapter(url: url, name: row.text(2) ?? "")
                chapter.read = row.int64(3) == 1
                chapter.bookmarked = row.int64(4) == 1
                chapter.lastPageRead = max(0, Int(truncatingIfNeeded: row.int64(5)))
                let pages: Int = Int(truncatingIfNeeded: row.int64(6))
                chapter.pageCount = pages > 0 ? pages : nil
                chapter.lastReadAt = TachimangaBackup.date(row.int64(7))
                chapter.number = row.isNull(8) ? nil : row.double(8)
                if chapter.hasProgress || chapter.lastReadAt != nil {
                    chapterIndex[manga, default: [:]][url] = value.chapters.count
                    value.chapters.append(chapter)
                }
                series[manga] = value
            }
        }
        // Read marks synced from Tachimanga's other devices add to, never replace, the chapter rows.
        if let syncColumns = columns[.chapterSync], syncColumns.isSuperset(of: ["manga_id", "url"]) {
            let fields: [String] = ["manga_id", "url", column(.chapterSync, "name"), column(.chapterSync, "read"),
                                    column(.chapterSync, "bookmark"), column(.chapterSync, "last_page_read"), column(.chapterSync, "last_read_at")]
            let sql: String = "SELECT " + fields.joined(separator: ", ") + " FROM ChapterSync WHERE manga_id IN (" + selection + ")"
            try db.rows(sql, table: .chapterSync) { (row: SQLRow) in
                let manga: Int64 = row.int64(0)
                guard let url = row.text(1), !url.isEmpty, var value = series[manga] else { return }
                let read: Bool = row.int64(3) == 1
                let mark: Bool = row.int64(4) == 1
                let page: Int = max(0, Int(truncatingIfNeeded: row.int64(5)))
                let date: Date? = TachimangaBackup.date(row.int64(6))
                if let index = chapterIndex[manga]?[url] {
                    var chapter = value.chapters[index]
                    chapter.read = chapter.read || read
                    chapter.bookmarked = chapter.bookmarked || mark
                    if (date ?? .distantPast) > (chapter.lastReadAt ?? .distantPast) {
                        chapter.lastReadAt = date
                        if page > 0 { chapter.lastPageRead = page }
                    }
                    value.chapters[index] = chapter
                } else if read || mark || page > 0 {
                    var chapter = TachimangaBackup.Chapter(url: url, name: row.text(2) ?? "")
                    chapter.read = read
                    chapter.bookmarked = mark
                    chapter.lastPageRead = page
                    chapter.lastReadAt = date
                    chapterIndex[manga, default: [:]][url] = value.chapters.count
                    value.chapters.append(chapter)
                    if value.chapterURLs?.contains(url) == false { value.chapterURLs?.append(url) }
                }
                series[manga] = value
            }
        }

        // Trackers (MangaBaka entries become series links)
        if let trackColumns = columns[.track], trackColumns.isSuperset(of: ["manga_id", "sync_id"]) {
            let fields: [String] = ["manga_id", "sync_id", column(.track, "remote_id"), column(.track, "remote_url"), column(.track, "title")]
            let sql: String = "SELECT " + fields.joined(separator: ", ") + " FROM TrackRecord WHERE " + live(.track)
            try db.rows(sql, table: .track) { (row: SQLRow) in
                let manga: Int64 = row.int64(0)
                guard var value = series[manga] else { return }
                let service: Int = Int(truncatingIfNeeded: row.int64(1))
                value.trackers.append(TachimangaBackup.Tracker(service: service, remoteID: row.int64(2), url: row.text(3), title: row.text(4)))
                series[manga] = value
            }
        }

        return TachimangaBackup(format: .tmb, sources: sources, categories: categories.sorted { $0.order < $1.order },
                                series: order.compactMap { series[$0] })
    }
}

private typealias SQLRow = SQLiteReadOnly.Row

/// A read-only, immutable SQLite connection: nothing is written next to the file.
private final class SQLiteReadOnly {
    private var handle: OpaquePointer?

    init(_ url: URL) throws {
        let path = url.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? url.path
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2("file:" + path + "?immutable=1", &handle, flags, nil) == SQLITE_OK else {
            sqlite3_close(handle); handle = nil
            throw LibraryBackupError.damaged("library database")
        }
    }

    deinit { sqlite3_close(handle) }

    struct Row {
        let statement: OpaquePointer
        func int64(_ index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }
        func double(_ index: Int32) -> Double { sqlite3_column_double(statement, index) }
        func isNull(_ index: Int32) -> Bool { sqlite3_column_type(statement, index) == SQLITE_NULL }
        func text(_ index: Int32) -> String? {
            guard let pointer = sqlite3_column_text(statement, index) else { return nil }
            return String(cString: pointer)
        }
    }

    func columns(_ table: String) throws -> Set<String> {
        var names = Set<String>()
        try query("PRAGMA table_info(\"\(table)\")") { row in if let name = row.text(1) { names.insert(name) } }
        return names
    }

    /// `table` names the one table a query is about; it must be a library table.
    func rows(_ sql: String, table: TachimangaDatabase.Table, _ body: (Row) throws -> Void) throws {
        guard !columnsEmpty(table) else { return }
        try query(sql, body)
    }

    private var known: [String: Bool] = [:]
    private func columnsEmpty(_ table: TachimangaDatabase.Table) -> Bool {
        if let value = known[table.rawValue] { return value }
        let empty = ((try? columns(table.rawValue)) ?? []).isEmpty
        known[table.rawValue] = empty
        return empty
    }

    private func query(_ sql: String, _ body: (Row) throws -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            sqlite3_finalize(statement)
            throw LibraryBackupError.damaged("library database")
        }
        defer { sqlite3_finalize(statement) }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try body(Row(statement: statement))
            case SQLITE_DONE: return
            default: throw LibraryBackupError.damaged("library database")
            }
        }
    }
}
