import Foundation

/// The one line a cover on My Library's wall says under its title: what comes
/// next, how far along it is, or that nothing is left.
public struct CoverCaption: Equatable, Sendable {
    public enum Tone: Equatable, Sendable {
        case plain
        /// Something is out that wasn't watched or read yet.
        case behind
        /// Nothing left for now.
        case caughtUp
    }
    public let text: String
    /// The same in more words, for the large cover.
    public let long: String
    /// As `long`, but short enough to follow "Anime" or "Novel".
    public let afterKind: String
    public let tone: Tone
    /// The bar along the cover's lower edge, 0 to 1. Nil leaves it out.
    public let progress: Double?
    public init(_ text: String, long: String? = nil, afterKind: String? = nil, tone: Tone = .plain, progress: Double? = nil) {
        self.text = text; self.long = long ?? text; self.afterKind = afterKind ?? long ?? text; self.tone = tone
        self.progress = progress.flatMap { $0.isFinite && $0 > 0 ? min(1, $0) : nil }
    }

    // MARK: Anime

    /// `airing` compares with what is out so far, so a finished show counts
    /// episodes and one still airing says how far behind it is.
    public static func anime(_ anime: Anime, entry: LibraryEntry, airing: LibraryAiringProgress?, now: Date = Date()) -> Self {
        let watched = max(0, entry.progressValue), total = anime.episodes.flatMap { $0 > 0 ? $0 : nil }
        func share(of count: Int?) -> Double? { count.map { Double(watched) / Double(max(1, $0)) } }
        if anime.format == "MOVIE" {
            if watched > 0 || entry.status == .completed { return .init("Watched", tone: .caughtUp, progress: 1) }
            return .init(anime.status == "NOT_YET_RELEASED" ? "Not out yet" : "Movie")
        }
        if let total, watched >= total {
            return .init("All watched", long: total == 1 ? nil : "All \(total) episodes watched", tone: .caughtUp, progress: 1)
        }
        if entry.status == .completed { return .init("Completed", tone: .caughtUp, progress: 1) }
        if let airing {
            let share = share(of: total ?? airing.released)
            switch airing.state {
            case .behind:
                let count = airing.behindCount
                return .init("\(count) behind", long: "\(count) behind · Episode \(watched + 1) is next",
                             afterKind: "Episode \(watched + 1), \(count) behind", tone: .behind, progress: share)
            case .caughtUp:
                guard let episode = airing.nextEpisode, let date = airing.nextDate else { return .init("Caught up", tone: .caughtUp, progress: share) }
                let wait = Self.wait(until: date, now: now)
                return .init("Ep \(episode) \(wait)", long: "Caught up · Episode \(episode) \(wait)", afterKind: "Episode \(episode) \(wait)",
                             tone: .caughtUp, progress: share)
            case .waiting:
                guard let date = airing.nextDate else { return .init("Not out yet") }
                return .init("Ep 1 " + Self.wait(until: date, now: now), long: "Episode 1 " + Self.wait(until: date, now: now))
            case .unknown: break
            }
        }
        if anime.status == "NOT_YET_RELEASED" {
            guard let next = anime.nextAiringEpisode, next.date > now else { return .init("Not out yet") }
            return .init("Ep \(next.episode) " + Self.wait(until: next.date, now: now), long: "Episode \(next.episode) " + Self.wait(until: next.date, now: now))
        }
        if watched == 0 { return .init(total.map { $0 == 1 ? "1 episode" : "\($0) episodes" } ?? "Not started") }
        guard let total else { return .init("Episode \(watched)") }
        return .init("\(watched) of \(total)", long: "\(watched) of \(total) · Episode \(watched + 1) is next",
                     afterKind: "Episode \(watched + 1) of \(total)", progress: share(of: total))
    }

    /// "in 40 min", "in 5 h", "in 2 d".
    public static func wait(until date: Date, now: Date) -> String {
        let minutes = max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes < 60 { return "in \(minutes) min" }
        return minutes < 24 * 60 ? "in \(minutes / 60) h" : "in \(minutes / (24 * 60)) d"
    }

    // MARK: Manga and novels

    /// Within this many chapters of the newest one, what is left is new.
    static let fewNew = 9.0

    public static func reading(state: String, chapter: Double?, volume: Double?, chapters: Double?, volumes: Double?, ongoing: Bool) -> Self {
        let chapter = max(0, chapter ?? 0), volume = max(0, volume ?? 0)
        let chapters = chapters.flatMap { $0 > 0 ? $0 : nil }, volumes = volumes.flatMap { $0 > 0 ? $0 : nil }
        let done = Self(ongoing ? "Caught up" : "All read", tone: .caughtUp, progress: 1)
        if state == "completed" { return .init("All read", tone: .caughtUp, progress: 1) }
        if chapter > 0 {
            guard let chapters else { return .init("Ch. " + number(chapter), long: "Chapter " + number(chapter)) }
            let left = chapters - chapter, share = chapter / chapters
            if left <= 0 { return done }
            if ongoing, left <= fewNew {
                let count = Int(left.rounded(.up))
                return .init("\(count) new", long: "\(count) new, chapter \(number(chapter)) of \(number(chapters))", tone: .behind, progress: share)
            }
            return .init("Ch. \(number(chapter)) of \(number(chapters))", long: "Chapter \(number(chapter)) of \(number(chapters))", progress: share)
        }
        if volume > 0 {
            guard let volumes else { return .init("Vol. " + number(volume), long: "Volume " + number(volume)) }
            if volume >= volumes { return done }
            return .init("Vol. \(number(volume)) of \(number(volumes))", long: "Volume \(number(volume)) of \(number(volumes))", progress: volume / volumes)
        }
        if let chapters { return .init(chapters == 1 ? "1 chapter" : number(chapters) + " chapters") }
        if let volumes { return .init(volumes == 1 ? "1 volume" : number(volumes) + " volumes") }
        return .init("Not started")
    }
    public static func reading(_ entry: MangaBakaLibraryEntry, series: MangaBakaSeries) -> Self {
        reading(state: entry.state, chapter: entry.chapter, volume: entry.volume, chapters: series.totalChapters,
                volumes: series.finalVolume, ongoing: series.publicationStatus == .ongoing)
    }
    /// 45 and 45.5, without a trailing zero.
    static func number(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e9 ? String(Int(value)) : String((value * 10).rounded() / 10)
    }

    // MARK: Saved on this device

    /// Nil until the source's chapter list was loaded or something was read.
    public static func saved(_ record: MangaReadingRecord) -> Self? {
        if let unread = record.unreadCount, let total = record.chapterURLs?.count, total > 0 {
            guard unread > 0 else { return .init("All read", tone: .caughtUp, progress: 1) }
            return .init("\(unread) unread", progress: Double(total - unread) / Double(total))
        }
        guard let url = record.lastChapterURL, let point = record.position(for: url) else { return nil }
        return .init(point.chapterName)
    }
    /// "Chapter 45, page 12 of 30".
    public static func place(_ position: MangaReadingPosition) -> String {
        if position.completed { return position.chapterName + ", finished" }
        guard position.pageCount > 0 else { return position.chapterName }
        return position.chapterName + ", page \(min(position.pageIndex + 1, position.pageCount)) of \(position.pageCount)"
    }
}
