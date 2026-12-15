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
            let prefix = alias.map { $0 + "." } ?? ""
            return columns[table]?.contains(name) == true ? prefix + "\"" + name + "\"" : "NULL"
        }
        func live(_ table: Table, alias: String? = nil) -> String {
            columns[table]?.contains("is_delete") == true ? "COALESCE(\(alias.map { $0 + "." } ?? "")is_delete, 0) = 0" : "1"
        }

        // Sources
        var sources: [TachimangaBackup.Source] = []
        if columns[.source]?.contains("id") == true {
            try db.rows("SELECT id, \(column(.source, "name")), \(column(.source, "lang")) FROM Source", table: .source) { row in
                sources.append(.init(id: String(row.int64(0)), name: row.text(1) ?? "Source \(row.int64(0))", language: row.text(2)))
            }
        }

        // Categories, without deleted ones or Tachimanga's built-in default
        var categoryNames: [Int64: String] = [:]
        var categories: [TachimangaBackup.Category] = []
        if columns[.category]?.contains("id") == true {
            let notDefault = columns[.category]?.contains("is_default") == true ? "COALESCE(is_default, 0) = 0" : "1"
            try db.rows("SELECT id, \(column(.category, "name")), \(column(.category, "order")) FROM Category WHERE \(live(.category)) AND \(notDefault)",
                        table: .category) { row in
                guard let name = row.text(1), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                categoryNames[row.int64(0)] = name
                categories.append(.init(name: name, order: Int(truncatingIfNeeded: row.int64(2))))
            }
        }

        // History decides which series outside the library come along.
        var history: [Int64: (url: String?, date: Date?)] = [:]
        let historyFilter: String
        if let historyColumns = columns[.history], historyColumns.contains("manga_id") {
            let chapterJoin = columns[.chapter]?.contains("id") == true && historyColumns.contains("last_chapter_id")
            let sql = "SELECT h.manga_id, \(chapterJoin ? "c.url" : "NULL"), \(column(.history, "last_read_at", as: "h")) FROM History h "
                + (chapterJoin ? "LEFT JOIN Chapter c ON c.id = h.last_chapter_id " : "") + "WHERE \(live(.history, alias: "h"))"
            try db.rows(sql, table: .history) { row in
                let date = TachimangaBackup.date(row.int64(2))
                if let current = history[row.int64(0)], (current.date ?? .distantPast) >= (date ?? .distantPast) { return }
                history[row.int64(0)] = (row.text(1), date)
            }
            historyFilter = " OR id IN (SELECT manga_id FROM History WHERE \(live(.history)))"
        } else { historyFilter = "" }

        // Series in the library or in reading history
        var series: [Int64: TachimangaBackup.Series] = [:]
        var order: [Int64] = []
        let inLibrary = column(.manga, "in_library")
        try db.rows("""
            SELECT id, url, \(column(.manga, "title")), \(column(.manga, "author")), \(column(.manga, "artist")),
                   \(column(.manga, "description")), \(column(.manga, "genre")), \(column(.manga, "status")),
                   \(column(.manga, "thumbnail_url")), \(inLibrary), \(column(.manga, "in_library_at")), source
            FROM Manga WHERE COALESCE(\(inLibrary), 0) = 1\(historyFilter) ORDER BY id
            """, table: .manga) { row in
            guard let url = row.text(1), !url.isEmpty else { return }
            let id = row.int64(0)
            let genres = (row.text(6) ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let last = history[id]
            series[id] = .init(sourceID: String(row.int64(11)), url: url, title: row.text(2) ?? url, author: row.text(3) ?? "",
                               artist: row.text(4) ?? "", description: row.text(5) ?? "", genres: genres,
                               status: Int(truncatingIfNeeded: row.int64(7)), thumbnailURL: row.text(8) ?? "",
                               addedAt: TachimangaBackup.date(row.int64(10)), inLibrary: row.int64(9) == 1,
                               chapterURLs: [], lastReadAt: last?.date, lastChapterURL: last?.url)
            order.append(id)
        }
        let selection = "SELECT id FROM Manga WHERE COALESCE(\(inLibrary), 0) = 1\(historyFilter)"

        // Categories per series
        if columns[.categoryManga]?.isSuperset(of: ["manga", "category"]) == true {
            try db.rows("SELECT manga, category FROM CategoryManga ORDER BY id", table: .categoryManga) { row in
                guard let name = categoryNames[row.int64(1)], series[row.int64(0)] != nil else { return }
                if series[row.int64(0)]?.categories.contains(name) == false { series[row.int64(0)]?.categories.append(name) }
            }
        }

        // Chapters: every URL for unread counts, full detail for chapters with progress
        var chapterIndex: [Int64: [String: Int]] = [:]
        if let chapterColumns = columns[.chapter], chapterColumns.isSuperset(of: ["manga", "url"]) {
            // Tachimanga numbers chapters newest first; read them oldest first.
            let sort = chapterColumns.contains("source_order") ? "manga, source_order DESC, id" : "manga, id"
            try db.rows("""
                SELECT manga, url, \(column(.chapter, "name")), \(column(.chapter, "read")), \(column(.chapter, "bookmark")),
                       \(column(.chapter, "last_page_read")), \(column(.chapter, "page_count")), \(column(.chapter, "last_read_at")),
                       \(column(.chapter, "chapter_number"))
                FROM Chapter WHERE manga IN (\(selection)) ORDER BY \(sort)
                """, table: .chapter) { row in
                let manga = row.int64(0)
                guard let url = row.text(1), !url.isEmpty, series[manga] != nil else { return }
                series[manga]?.chapterURLs?.append(url)
                let chapter = TachimangaBackup.Chapter(url: url, name: row.text(2) ?? "", read: row.int64(3) == 1, bookmarked: row.int64(4) == 1,
                    lastPageRead: Int(truncatingIfNeeded: row.int64(5)), pageCount: Int(truncatingIfNeeded: row.int64(6)),
                    lastReadAt: TachimangaBackup.date(row.int64(7)), number: row.isNull(8) ? nil : row.double(8))
                if chapter.hasProgress || chapter.lastReadAt != nil {
                    chapterIndex[manga, default: [:]][url] = series[manga]?.chapters.count
                    series[manga]?.chapters.append(chapter)
                }
            }
        }
        // Read marks synced from Tachimanga's other devices add to, never replace, the chapter rows.
        if let syncColumns = columns[.chapterSync], syncColumns.isSuperset(of: ["manga_id", "url"]) {
            try db.rows("""
                SELECT manga_id, url, \(column(.chapterSync, "name")), \(column(.chapterSync, "read")), \(column(.chapterSync, "bookmark")),
                       \(column(.chapterSync, "last_page_read")), \(column(.chapterSync, "last_read_at"))
                FROM ChapterSync WHERE manga_id IN (\(selection))
                """, table: .chapterSync) { row in
                let manga = row.int64(0)
                guard let url = row.text(1), !url.isEmpty, series[manga] != nil else { return }
                let read = row.int64(3) == 1, mark = row.int64(4) == 1, page = Int(truncatingIfNeeded: row.int64(5))
                let date = TachimangaBackup.date(row.int64(6))
                if let index = chapterIndex[manga]?[url], var chapter = series[manga]?.chapters[index] {
                    chapter.read = chapter.read || read
                    chapter.bookmarked = chapter.bookmarked || mark
                    if (date ?? .distantPast) > (chapter.lastReadAt ?? .distantPast) { chapter.lastReadAt = date; if page > 0 { chapter.lastPageRead = page } }
                    series[manga]?.chapters[index] = chapter
                } else if read || mark || page > 0 {
                    let known = series[manga]?.chapterURLs?.contains(url) == true
                    chapterIndex[manga, default: [:]][url] = series[manga]?.chapters.count
                    series[manga]?.chapters.append(.init(url: url, name: row.text(2) ?? "", read: read, bookmarked: mark,
                                                         lastPageRead: page, lastReadAt: date))
                    if !known { series[manga]?.chapterURLs?.append(url) }
                }
            }
        }

        // Trackers (MangaBaka entries become series links)
        if let trackColumns = columns[.track], trackColumns.isSuperset(of: ["manga_id", "sync_id"]) {
            try db.rows("""
                SELECT manga_id, sync_id, \(column(.track, "remote_id")), \(column(.track, "remote_url")), \(column(.track, "title"))
                FROM TrackRecord WHERE \(live(.track))
                """, table: .track) { row in
                guard series[row.int64(0)] != nil else { return }
                series[row.int64(0)]?.trackers.append(.init(service: Int(truncatingIfNeeded: row.int64(1)), remoteID: row.int64(2),
                                                            url: row.text(3), title: row.text(4)))
            }
        }

        return TachimangaBackup(format: .tmb, sources: sources, categories: categories.sorted { $0.order < $1.order },
                                series: order.compactMap { series[$0] })
    }
}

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
