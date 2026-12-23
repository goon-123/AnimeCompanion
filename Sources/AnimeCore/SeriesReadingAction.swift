import Foundation

/// What a series page's main button does: start, continue or read again. The
/// chapter it opens is secondary, so a prologue numbered 0 never reads "Read Chapter 0".
public struct SeriesReadingAction: Equatable, Sendable {
    public enum Kind: String, Sendable { case start, resume, reread }
    public let kind: Kind
    public let chapter: SourceMangaChapter
    public var title: String {
        switch kind {
        case .start: return "Start Reading"
        case .resume: return "Continue Reading"
        case .reread: return "Re-read"
        }
    }

    /// `chapters` are in reading order. Nil when there is nothing to read.
    public init?(chapters: [SourceMangaChapter], record: MangaReadingRecord?) {
        guard let first = chapters.first else { return nil }
        let points = Dictionary((record?.positions ?? []).map { ($0.chapterURL, $0) }, uniquingKeysWith: { _, latest in latest })
        if chapters.allSatisfy({ points[$0.url]?.completed == true }) { kind = .reread; chapter = first; return }
        chapter = MangaChapterSequence.nextToRead(chapters, record: record) ?? first
        // A chapter opened and marked unread again leaves an empty position, which isn't progress.
        let begun = chapters.contains { item in points[item.url].map { $0.completed || $0.pageIndex > 0 || $0.fraction > 0 } == true }
            || record?.lastChapterURL.map { points[$0] != nil } == true
        kind = begun ? .resume : .start
    }
}

extension ChapterList {
    /// The one group every chapter comes from, which rows then needn't repeat.
    public static func sharedGroup(_ groups: [ChapterGroupCount]) -> String? {
        groups.count == 1 && groups[0].name != noGroup ? groups[0].name : nil
    }
    /// The chapters before this one in reading order.
    public static func before(_ chapter: SourceMangaChapter, in chapters: [SourceMangaChapter]) -> [SourceMangaChapter] {
        chapters.firstIndex(of: chapter).map { Array(chapters.prefix($0)) } ?? []
    }
    public static func latestUpload(_ chapters: [SourceMangaChapter]) -> Date? {
        chapters.map(\.uploadedAt).filter { $0 > 0 }.max().map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }
    /// Uploaded in the last few days and not read yet.
    public static func isNew(_ chapter: SourceMangaChapter, read: Bool, now: Date = Date()) -> Bool {
        guard !read, chapter.uploadedAt > 0 else { return false }
        let age = now.timeIntervalSince(Date(timeIntervalSince1970: Double(chapter.uploadedAt) / 1000))
        return age >= 0 && age < 3 * 24 * 60 * 60
    }
}
