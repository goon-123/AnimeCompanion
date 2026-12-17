import Foundation

// MARK: Moving a series to another source

/// How a series joins the source it moves to.
public enum MangaMigrationMode: String, Codable, CaseIterable, Sendable {
    /// The new source takes the old one's place in the library. The old
    /// source's record stays on the device, unsaved and out of history, so
    /// nothing read there is ever deleted and the move can be undone.
    case replace
    /// The new source joins the series as another linked source.
    case link
}

/// What carries over from one source's record to another source's chapter
/// list. Chapters are matched by number, so it only carries when the two
/// sources number their chapters the same way.
public struct MangaMigrationTransfer: Equatable, Sendable {
    /// Chapters of the new source to mark read, in list order.
    public var read: [String] = []
    /// Chapters of the new source to bookmark.
    public var bookmarks: [String] = []
    /// The chapter of the new source to continue from.
    public var resume: String?
    public var resumeName: String?
    /// The chapter to continue from was finished on the old source.
    public var resumeCompleted = false
    /// Read chapters on the old source, and how many have a chapter with the same number on the new one.
    public var readBefore = 0
    public var readMatched = 0
    public var bookmarksBefore = 0
    public var bookmarksMatched = 0
    /// The old source had a chapter to continue from that the new one doesn't list.
    public var resumeMissing = false
    /// Chapter numbers line up between the two sources.
    public var compatible = false
    /// Chapters the new source lists.
    public var chapterCount = 0

    public init() {}
    public var readMissing: Int { readBefore - readMatched }
    public var bookmarksMissing: Int { bookmarksBefore - bookmarksMatched }
    /// The old source has progress that matters here.
    public var hasProgress: Bool { readBefore > 0 || bookmarksBefore > 0 || resume != nil || resumeMissing }
    /// Something didn't carry over: the person should look before relying on the new source.
    public var needsReview: Bool { chapterCount == 0 || readMissing > 0 || bookmarksMissing > 0 || resumeMissing }
}

public enum MangaMigration {
    /// Matches the old record's read chapters, bookmarks and place to `chapters` by chapter number.
    public static func transfer(from old: MangaReadingRecord, to chapters: [SourceMangaChapter]) -> MangaMigrationTransfer {
        var result = MangaMigrationTransfer()
        var seen = Set<String>()
        let listed = chapters.filter { !$0.url.isEmpty && seen.insert($0.url).inserted }
        result.chapterCount = listed.count
        var byNumber: [Double: [SourceMangaChapter]] = [:]
        var wholes = Set<Int>()
        for chapter in listed {
            guard let number = usable(MangaChapterSequence.number(chapter)) else { continue }
            byNumber[number, default: []].append(chapter)
            wholes.insert(Int(number.rounded(.down)))
        }
        let numbers = old.chapterNumberIndex
        let readURLs = Set(old.positions.filter(\.completed).map(\.chapterURL))
        let marked = old.bookmarks ?? []
        result.readBefore = readURLs.count
        result.bookmarksBefore = marked.count
        result.compatible = compatible(old, numbers: numbers, with: wholes)
        guard result.compatible else {
            result.resumeMissing = old.lastChapterURL != nil
            return result
        }

        var readNumbers = Set<Double>()
        for url in readURLs {
            guard let number = numbers[url], byNumber[number] != nil else { continue }
            readNumbers.insert(number)
            result.readMatched += 1
        }
        result.read = listed.filter { chapter in
            usable(MangaChapterSequence.number(chapter)).map(readNumbers.contains) == true
        }.map(\.url)

        var bookmarks: [String] = []
        for url in marked.sorted() {
            guard let number = numbers[url], let chapter = byNumber[number]?.first else { continue }
            result.bookmarksMatched += 1
            if !bookmarks.contains(chapter.url) { bookmarks.append(chapter.url) }
        }
        result.bookmarks = bookmarks

        if let url = old.lastChapterURL {
            if let number = numbers[url], let chapter = byNumber[number]?.first {
                result.resume = chapter.url
                result.resumeName = chapter.name
                result.resumeCompleted = old.position(for: url)?.completed == true
            } else {
                result.resumeMissing = true
            }
        }
        return result
    }

    /// Two sources number chapters alike: the old source's last chapter list
    /// lines up with the new one, or, when only its read chapters are known,
    /// most of them are in the new list.
    static func compatible(_ old: MangaReadingRecord, numbers: [String: Double], with wholes: Set<Int>) -> Bool {
        guard !wholes.isEmpty else { return false }
        if let listed = old.listedWholeNumbers { return MangaChapterNumbering.compatible(listed, wholes) }
        let known = Set(old.positions.compactMap { numbers[$0.chapterURL] }.map { Int($0.rounded(.down)) })
        guard !known.isEmpty else { return true }
        return known.intersection(wholes).count * 2 >= known.count
    }

    private static func usable(_ number: Double?) -> Double? {
        guard let number, number.isFinite, number >= 0, number < 1_000_000 else { return nil }
        return number
    }

    /// Candidates for `original` from a search, closest first. Only those that
    /// look like the same story are kept; the person still confirms every move.
    public static func rank(_ candidates: [MangaTitleReference], for original: SeriesFingerprint) -> [(title: MangaTitleReference, match: SeriesMatch)] {
        var seen = Set<String>()
        let scored: [(title: MangaTitleReference, match: SeriesMatch)] = candidates.compactMap { title in
            guard title.id != original.id, seen.insert(title.id).inserted,
                  let match = SeriesMatcher.compare(original, SeriesFingerprint(title: title), coversUsable: false) else { return nil }
            return (title, match)
        }
        return scored.sorted { a, b in
            if a.match.score != b.match.score { return a.match.score > b.match.score }
            return a.title.source.name.localizedStandardCompare(b.title.source.name) == .orderedAscending
        }
    }
}

/// What a migration did to the reading data, to report and to undo.
public struct MangaMigrationResult: Sendable {
    public let from: String
    public let to: String
    public let mode: MangaMigrationMode
    public let transfer: MangaMigrationTransfer
    public init(from: String, to: String, mode: MangaMigrationMode, transfer: MangaMigrationTransfer) {
        self.from = from; self.to = to; self.mode = mode; self.transfer = transfer
    }
}

extension MangaReadingState {
    /// Moves a series from source `oldID` to `title`, whose chapters are
    /// `chapters`. Read chapters, bookmarks, the chapter to continue from,
    /// saved state, history and linked sources carry over; read marks are
    /// only ever added. With `.replace` the old source leaves the library but
    /// keeps its record; with `.link` it stays as another source of the series,
    /// and the series opens with the new source when `preferNew` is true.
    /// Returns nil, changing nothing, when the move isn't possible.
    @discardableResult
    public mutating func migrate(from oldID: String, to title: MangaTitleReference, chapters: [SourceMangaChapter],
                                 mode: MangaMigrationMode, preferNew: Bool = true, now: Date = Date()) -> MangaMigrationResult? {
        var next = self
        guard let result = next.applyMigration(from: oldID, to: title, chapters: chapters, mode: mode, preferNew: preferNew, now: now) else { return nil }
        self = next
        return result
    }

    private mutating func applyMigration(from oldID: String, to title: MangaTitleReference, chapters: [SourceMangaChapter],
                                         mode: MangaMigrationMode, preferNew: Bool, now: Date) -> MangaMigrationResult? {
        guard oldID != title.id, let old = record(oldID) else { return nil }
        if mode == .link {
            // A full series can't take another source.
            let members = Set((group(containing: oldID)?.members ?? [oldID]) + (group(containing: title.id)?.members ?? [title.id]))
            guard members.count <= MangaSeriesGroup.maximumMembers else { return nil }
        }
        let transfer = MangaMigration.transfer(from: old, to: chapters)
        guard records.count < 5000 || records.contains(where: { $0.id == title.id }) else { return nil }

        // The new source's record, with its chapter list and what carries over.
        let index: Int
        if let existing = records.firstIndex(where: { $0.id == title.id }) {
            records[existing].title = title
            index = existing
        } else {
            records.append(MangaReadingRecord(title: title, addedAt: old.addedAt))
            index = records.count - 1
        }
        records[index].setChapters(chapters, checkedAt: now)
        if old.saved && !records[index].saved {
            records[index].saved = true
            records[index].savedAt = old.savedAt ?? old.addedAt
        }
        let names = Dictionary(chapters.map { ($0.url, $0.name) }, uniquingKeysWith: { first, _ in first })
        let readAt = old.positions.filter(\.completed).map(\.updatedAt).max() ?? now
        var positions = records[index].positions
        for url in transfer.read {
            if let at = positions.firstIndex(where: { $0.chapterURL == url }) {
                guard !positions[at].completed else { continue }
                let current = positions[at]
                positions[at] = MangaReadingPosition(chapterURL: url, chapterName: current.chapterName,
                    pageIndex: max(0, current.pageCount - 1), pageCount: current.pageCount, fraction: 1, completed: true, updatedAt: readAt)
            } else {
                guard positions.count < 10000 else { break }
                positions.append(MangaReadingPosition(chapterURL: url, chapterName: names[url] ?? url,
                    pageIndex: 0, pageCount: 0, fraction: 1, completed: true, updatedAt: readAt))
            }
        }
        if let url = transfer.resume, !positions.contains(where: { $0.chapterURL == url }), positions.count < 10000 {
            // Page counts differ between sources, so the chapter starts from its first page.
            positions.append(MangaReadingPosition(chapterURL: url, chapterName: names[url] ?? url, pageIndex: 0, pageCount: 0,
                fraction: transfer.resumeCompleted ? 1 : 0, completed: transfer.resumeCompleted, updatedAt: old.lastReadAt ?? now))
        }
        records[index].positions = positions
        if !transfer.bookmarks.isEmpty {
            records[index].bookmarks = (records[index].bookmarks ?? []).union(transfer.bookmarks)
        }
        if let last = old.lastReadAt, records[index].lastReadAt.map({ $0 <= last }) ?? true {
            records[index].lastReadAt = last
            if let url = transfer.resume { records[index].lastChapterURL = url }
        }

        // Where the series stands among linked sources.
        switch mode {
        case .replace:
            if var list = groups, let at = list.firstIndex(where: { $0.members.contains(oldID) }) {
                if list[at].members.contains(title.id) {
                    list[at].members.removeAll { $0 == oldID }
                } else if let slot = list[at].members.firstIndex(of: oldID) {
                    list[at].members[slot] = title.id
                }
                if list[at].preferred == oldID { list[at].preferred = title.id }
                list[at].updatedAt = now
                groups = list
                normalizeGroups()
            }
            if let at = records.firstIndex(where: { $0.id == oldID }) {
                records[at].saved = false
                records[at].lastReadAt = nil
            }
        case .link:
            let current = group(containing: oldID)?.preferred ?? oldID
            guard link([oldID, title.id], preferred: preferNew ? title.id : current, now: now) != nil else { return nil }
        }
        if let group = group(containing: title.id) { reconcileLinkedProgress(group.id, now: now) }
        return MangaMigrationResult(from: oldID, to: title.id, mode: mode, transfer: transfer)
    }
}
