import Foundation

/// A saved series with chapters after the last one read here.
public struct HomeNewChapters: Identifiable, Sendable {
    public let record: MangaReadingRecord
    public let count: Int
    /// When the newest chapter went up, or when the list was last checked.
    public let date: Date?
    public var id: String { record.id }
}

public enum HomeReadingContent {
    /// Works only from chapter lists already saved on the device. A series nobody
    /// started has no "new" chapters: everything in it is unread.
    public static func newChapters(_ records: [MangaReadingRecord]) -> [HomeNewChapters] {
        records.compactMap { record -> HomeNewChapters? in
            guard record.saved, let count = newCount(record), count > 0 else { return nil }
            return HomeNewChapters(record: record, count: count, date: record.chapterDigest?.latestUpload ?? record.chapterDigest?.checkedAt)
        }.sorted {
            let first = $0.date ?? .distantPast, second = $1.date ?? .distantPast
            return first == second ? $0.id < $1.id : first > second
        }
    }
    /// Chapters past the furthest one read; nil when that can't be known.
    public static func newCount(_ record: MangaReadingRecord) -> Int? {
        let read = Set(record.positions.filter(\.completed).map(\.chapterURL))
        guard !read.isEmpty, let urls = record.chapterURLs else { return nil }
        let numbers = record.chapterNumberIndex
        // Past the furthest chapter read, so skipped early chapters don't count.
        // Two uploads of one chapter are one new chapter.
        if let furthest = read.compactMap({ numbers[$0] }).max() {
            return Set(urls.compactMap { numbers[$0] }.filter { $0 > furthest }).count
        }
        return record.unreadCount
    }
}

/// Chapters and episodes finished on each of the last seven days.
public struct HomeActivity: Equatable, Sendable {
    public struct Day: Equatable, Identifiable, Sendable {
        public let date: Date
        public let chapters: Int
        public let episodes: Int
        public var total: Int { chapters + episodes }
        public var id: Date { date }
    }
    public let days: [Day]
    public var chapters: Int { days.reduce(0) { $0 + $1.chapters } }
    public var episodes: Int { days.reduce(0) { $0 + $1.episodes } }
    public var isEmpty: Bool { days.allSatisfy { $0.total == 0 } }
    public var busiest: Int { days.map(\.total).max() ?? 0 }

    public init(records: [MangaReadingRecord], playback: [String: PlaybackProgress], now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let starts = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        var chapters = [Date: Int](), episodes = [Date: Int]()
        guard let first = starts.first else { days = []; return }
        for record in records {
            for position in record.positions where position.completed && position.updatedAt >= first && position.updatedAt <= now {
                chapters[calendar.startOfDay(for: position.updatedAt), default: 0] += 1
            }
        }
        for value in playback.values where value.finished && value.updatedAt >= first && value.updatedAt <= now {
            episodes[calendar.startOfDay(for: value.updatedAt), default: 0] += 1
        }
        days = starts.map { Day(date: $0, chapters: chapters[$0] ?? 0, episodes: episodes[$0] ?? 0) }
    }
}

public enum HomeCountdown {
    /// "3d 4h", "5h 12m", "9m", or "Now" once it is due.
    public static func label(to date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        guard seconds.isFinite, seconds > 0 else { return "Now" }
        let minutes = Int((seconds / 60).rounded(.up))
        let days = minutes / 1440, hours = minutes % 1440 / 60, rest = minutes % 60
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return rest > 0 ? "\(hours)h \(rest)m" : "\(hours)h" }
        return "\(rest)m"
    }
    /// "12 min left", from where playback stopped.
    public static func remaining(_ resume: PlaybackProgress) -> String? {
        guard let duration = resume.duration, duration.isFinite, duration > 0, resume.position.isFinite, resume.position < duration else { return nil }
        let minutes = Int(((duration - max(0, resume.position)) / 60).rounded(.up))
        return minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min left" : "\(minutes) min left"
    }
}
