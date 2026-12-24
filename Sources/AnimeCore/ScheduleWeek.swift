import Foundation

/// The compact weekly widget follows the original broadcast status, even when
/// a finished series still has dub releases or stale next-episode metadata.
/// Keep this separate from the full calendar, which also shows dub history.
public enum WeeklyAiring {
    public static func events(from events: [ReleaseEvent], metadata: [Anime] = []) -> [ReleaseEvent] {
        // Any explicit terminal status wins over an older copy of the same
        // series. Missing status alone is not evidence that a show has ended.
        let endedIDs = Set((metadata + events.map(\.anime)).filter {
            $0.status == "FINISHED" || $0.status == "CANCELLED"
        }.map(\.id))
        return events.filter { !endedIDs.contains($0.anime.id) }
    }
}

/// Local calendar dates, not fixed 24-hour offsets: weeks can cross daylight-saving changes.
public struct ScheduleWeek {
    public let window: DateInterval
    public let days: [Date]
    private let calendar: Calendar

    public init(containing date: Date, calendar: Calendar = .autoupdatingCurrent, firstWeekday: Int? = nil) {
        var calendar = calendar
        if let firstWeekday, (1...7).contains(firstWeekday) { calendar.firstWeekday = firstWeekday }
        self.calendar = calendar
        let start = calendar.startOfDay(for: date)
        let window = calendar.dateInterval(of: .weekOfYear, for: date)
            ?? DateInterval(start: start, end: calendar.date(byAdding: .day, value: 7, to: start) ?? start)
        self.window = window
        days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: window.start) }
    }

    /// The end boundary belongs to the following week. Other weeks have no Today target.
    public func today(at now: Date) -> Date? {
        guard now >= window.start, now < window.end else { return nil }
        return calendar.startOfDay(for: now)
    }
}

/// Both agenda layouts and the Home week use the same local-day boundaries.
public struct ScheduleDayReleases {
    public let events: [ReleaseEvent]
    public let upcoming: [ReleaseEvent]
    public let aired: [ReleaseEvent]

    public init(on day: Date, events: [ReleaseEvent], now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        var seen = Set<String>()
        self.events = events.filter {
            guard let date = $0.date else { return false }
            return calendar.isDate(date, inSameDayAs: day) && seen.insert($0.id).inserted
        }.sorted {
            if $0.date != $1.date { return ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
            return $0.id < $1.id
        }
        upcoming = self.events.filter { $0.certainty == .delayed || ($0.date ?? .distantFuture) > now }
        aired = self.events.filter { $0.certainty != .delayed && ($0.date ?? .distantFuture) <= now }
    }

    /// A batch or a Sub/Dub pair still occupies one poster for the tracked series.
    public func trackedAnime(ids: Set<Int>) -> [Anime] {
        var seen = Set<Int>()
        return events.compactMap { event in
            guard ids.contains(event.anime.id), seen.insert(event.anime.id).inserted else { return nil }
            return event.anime
        }
    }
    /// The day's tracked titles in airing order, each with everything it releases.
    public func tracked(ids: Set<Int>) -> [ScheduleTitleReleases] {
        let grouped = Dictionary(grouping: events.filter { ids.contains($0.anime.id) }, by: \.anime.id)
        return trackedAnime(ids: ids).compactMap { anime in grouped[anime.id].map { ScheduleTitleReleases(anime: anime, events: $0) } }
    }
}

/// One title's releases on one day: an episode, a batch, or its original and dub.
public struct ScheduleTitleReleases: Identifiable, Sendable {
    public let anime: Anime
    public let events: [ReleaseEvent]
    public var id: Int { anime.id }
    /// "Ep 5", or "Ep 3–5" for a batch. A dub is named; both are when both are out.
    public var episodes: String {
        let numbers = events.map(\.episode), low = numbers.min() ?? 0, high = numbers.max() ?? 0
        let kinds = Set(events.map(\.kind))
        return "Ep \(low)" + (high > low ? "–\(high)" : "") + (kinds.count > 1 ? " · Sub & Dub" : kinds.contains(.dub) ? " · Dub" : "")
    }
    /// The next release still to come, or the last one out.
    public func current(at now: Date) -> ReleaseEvent? {
        events.first { $0.certainty == .delayed || ($0.date ?? .distantFuture) > now } ?? events.last
    }
}

public enum ScheduleCountdown {
    public static func label(for event: ReleaseEvent, at now: Date = Date(), compact: Bool = false) -> String {
        if event.certainty == .delayed { return "Delayed" }
        guard let date = event.date else { return "Unconfirmed" }
        let remaining = date.timeIntervalSince(now)
        if remaining <= 0, event.certainty != .unverified {
            if compact { return "Aired" }
            if remaining > -60 { return "Aired just now" }
        }
        let minutes = max(1, Int(remaining > 0 ? ceil(remaining / 60) : floor(-remaining / 60)))
        let duration: String
        if minutes >= 1440 {
            duration = "\(minutes / 1440)d" + (minutes % 1440 >= 60 ? " \(minutes % 1440 / 60)h" : "")
        } else if minutes >= 60 {
            duration = "\(minutes / 60)h" + (minutes % 60 > 0 ? " \(minutes % 60)m" : "")
        } else { duration = "\(minutes)m" }
        if event.certainty == .unverified { return "Est. \(duration)" + (remaining <= 0 ? " ago" : "") }
        return remaining > 0 ? (compact ? duration : "In \(duration)") : "Aired \(duration) ago"
    }
}
