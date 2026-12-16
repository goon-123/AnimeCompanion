import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// A link between a saved series and a MangaBaka series is only metadata: it
// says which MangaBaka page the series belongs to. Whether the person tracks
// it is a separate fact, known only from their MangaBaka reading list.

/// The person's MangaBaka reading list as last checked: which series are in
/// it, with their status and chapter.
public struct MangaBakaReadingList: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var state: String
        public var chapter: Double?
        public init(state: String, chapter: Double?) { self.state = state; self.chapter = chapter }
        public init(_ entry: MangaBakaLibraryEntry) { state = entry.state; chapter = entry.chapter }
        public var status: MangaBakaReadingStatus? { MangaBakaReadingStatus(rawValue: state) }
        public var label: String { status?.label ?? state.replacingOccurrences(of: "_", with: " ").capitalized }
    }
    public var accountID: String
    public var checkedAt: Date
    public var entries: [Int: Entry]
    public init(accountID: String, checkedAt: Date = Date(), entries: [Int: Entry] = [:]) {
        self.accountID = accountID; self.checkedAt = checkedAt; self.entries = entries
    }
    /// The whole list, every page of it.
    public init(accountID: String, checkedAt: Date = Date(), library: [MangaBakaLibraryEntry]) {
        self.init(accountID: accountID, checkedAt: checkedAt,
                  entries: Dictionary(library.filter { $0.id > 0 }.map { ($0.id, Entry($0)) }, uniquingKeysWith: { first, _ in first }))
    }
    public func entry(_ seriesID: Int) -> Entry? { entries[seriesID] }
    public mutating func record(_ entry: MangaBakaLibraryEntry) {
        guard entry.id > 0 else { return }
        entries[entry.id] = Entry(entry)
    }
    public mutating func remove(_ seriesID: Int) { entries[seriesID] = nil }
}

/// Where a saved series stands with the connected MangaBaka account.
public enum MangaBakaTrackingState: Equatable, Sendable {
    /// Saved on this device only.
    case local
    /// Linked through a MangaBaka account that isn't the connected one.
    case otherAccount
    /// Linked; the reading list hasn't been checked yet.
    case unchecked
    /// Linked to a MangaBaka series that isn't in the reading list.
    case notInList
    /// In the reading list.
    case tracked(MangaBakaReadingList.Entry)

    /// `links` are the series' links (any source, any account). Only the
    /// connected account's list can say a series is tracked.
    public init(links: [MangaSourceLink], accountID: String?, list: MangaBakaReadingList?) {
        guard !links.isEmpty else { self = .local; return }
        guard let accountID, let link = links.filter({ $0.library.accountID == accountID }).max(by: { $0.updatedAt < $1.updatedAt }) else {
            self = .otherAccount; return
        }
        guard let list, list.accountID == accountID else { self = .unchecked; return }
        if let entry = list.entry(link.library.seriesID) { self = .tracked(entry) } else { self = .notInList }
    }

    public var isLinked: Bool {
        switch self { case .local, .otherAccount: return false; default: return true }
    }
    public var isTracked: Bool { if case .tracked = self { return true }; return false }
    public var entry: MangaBakaReadingList.Entry? { if case .tracked(let entry) = self { return entry }; return nil }
}

/// The last chapter update sent to MangaBaka for a linked series on this device.
public struct MangaBakaSyncRecord: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable { case pending, synced, failed }
    public var outcome: Outcome
    public var chapter: Double?
    public var message: String?
    public var at: Date
    public init(outcome: Outcome, chapter: Double?, message: String? = nil, at: Date = Date()) {
        self.outcome = outcome; self.chapter = chapter; self.message = message; self.at = at
    }
}

/// Sync results by link (`MangaSourceLink.id`), newest kept when trimmed.
public struct MangaBakaSyncLog: Codable, Equatable, Sendable {
    public static let limit = 2000
    public var records: [String: MangaBakaSyncRecord] = [:]
    public init() {}
    public func record(for linkID: String) -> MangaBakaSyncRecord? { records[linkID] }
    public mutating func set(_ record: MangaBakaSyncRecord, for linkID: String) {
        records[linkID] = record
        if records.count > Self.limit {
            let keep = records.sorted { $0.value.at > $1.value.at }.prefix(Self.limit)
            records = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }
    public mutating func clear(_ linkID: String) { records[linkID] = nil }
}

/// Saved series checked against the reading list: which linked series are
/// tracked and which are only linked, and what adding the latter would send.
public struct MangaBakaTrackingCheck: Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        /// The saved series (library entry id).
        public let seriesKey: String
        public let link: MangaSourceLink
        /// The source the series opens with, for its cover and name.
        public let title: MangaTitleReference
        public let state: MangaBakaTrackingState
        /// The highest whole chapter finished on this device, across the series' sources.
        public let localChapter: Double?
        public init(seriesKey: String, link: MangaSourceLink, title: MangaTitleReference,
                    state: MangaBakaTrackingState, localChapter: Double?) {
            self.seriesKey = seriesKey; self.link = link; self.title = title
            self.state = state; self.localChapter = localChapter
        }
        public var id: String { link.id }
        public var seriesID: Int { link.library.seriesID }
        public var name: String { link.library.title.isEmpty ? title.manga.title : link.library.title }
    }
    public let accountID: String
    public let checkedAt: Date
    public let tracked: [Item]
    public let notInList: [Item]
    /// Saved series with no MangaBaka link.
    public let unlinked: Int
    /// Saved series linked through another MangaBaka account.
    public let otherAccount: Int

    public init(entries: [MangaLibraryEntry], links: [MangaSourceLink], list: MangaBakaReadingList) {
        accountID = list.accountID; checkedAt = list.checkedAt
        var byTitle: [String: [MangaSourceLink]] = [:]
        for link in links { byTitle[link.title.id, default: []].append(link) }
        var tracked: [Item] = [], missing: [Item] = [], seen = Set<String>()
        var unlinked = 0, other = 0
        for entry in entries {
            let all = entry.memberIDs.flatMap { byTitle[$0] ?? [] }
            let state = MangaBakaTrackingState(links: all, accountID: list.accountID, list: list)
            switch state {
            case .local: unlinked += 1; continue
            case .otherAccount: other += 1; continue
            default: break
            }
            guard let link = all.filter({ $0.library.accountID == list.accountID }).max(by: { $0.updatedAt < $1.updatedAt }),
                  seen.insert(link.id).inserted else { continue }
            let item = Item(seriesKey: entry.id, link: link, title: entry.primary.title, state: state,
                            localChapter: Self.localChapter(entry.sources))
            if state.isTracked { tracked.append(item) } else { missing.append(item) }
        }
        let order: (Item, Item) -> Bool = { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        self.tracked = tracked.sorted(by: order); notInList = missing.sorted(by: order)
        self.unlinked = unlinked; otherAccount = other
    }

    /// The highest clearly numbered whole chapter finished in `records`.
    public static func localChapter(_ records: [MangaReadingRecord]) -> Double? {
        var best: Double?
        for record in records {
            var numbers: [String: Double] = [:]
            if let urls = record.chapterURLs, let values = record.chapterNumbers, urls.count == values.count {
                for (url, value) in zip(urls, values) where value > 0 { numbers[url] = value }
            }
            for position in record.positions where position.completed {
                let chapter = SourceMangaChapter(url: position.chapterURL, name: position.chapterName, chapterNumber: numbers[position.chapterURL])
                guard let value = MangaProgressPolicy.automaticChapter(chapter) else { continue }
                best = max(best ?? 0, value)
            }
        }
        return best
    }

    /// The status a new list entry gets. With no choice: Reading when chapters
    /// were read on this device, otherwise Plan to read.
    public static func status(for item: Item, choice: MangaBakaReadingStatus?) -> MangaBakaReadingStatus {
        choice ?? ((item.localChapter ?? 0) > 0 ? .reading : .planToRead)
    }

    /// The entry sent when adding `item` to the list. Only the status and the
    /// chapter read here; no rating or note. Plan to read sends no chapter.
    public static func update(for item: Item, choice: MangaBakaReadingStatus?, isPrivate: Bool) throws -> MangaBakaLibraryUpdate {
        let status = status(for: item, choice: choice)
        let chapter = status == .planToRead || status == .considering ? nil : item.localChapter
        return try MangaBakaLibraryUpdate(state: status.rawValue, chapter: chapter, volume: nil, rating: nil, note: nil, isPrivate: isPrivate)
    }
}

/// What happened to one series in an "add to reading list" run.
public enum MangaBakaAddOutcome: Equatable, Sendable {
    /// Added with this entry.
    case added(MangaBakaReadingList.Entry)
    /// Already in the list (added elsewhere since the check); left unchanged.
    case alreadyInList(MangaBakaReadingList.Entry)
    case failed(String)
    /// Not tried because the run stopped (connection or account problem).
    case skipped
}

/// A problem that stops a run of list updates, because every later request
/// would fail the same way. Other errors belong to one series.
public enum MangaBakaRunProblem: Equatable, Sendable {
    /// The sign-in expired or lacks permission: reconnect the account.
    case signIn
    /// The device can't reach MangaBaka.
    case offline
    /// MangaBaka asked to slow down.
    case busy(Int)

    public init?(_ error: Error) {
        switch error {
        case MangaBakaError.unauthorized, MangaBakaError.http(401), MangaBakaError.http(403): self = .signIn
        case MangaBakaError.rateLimited(let seconds): self = .busy(seconds)
        case let error as URLError where Self.offlineCodes.contains(error.code): self = .offline
        default: return nil
        }
    }
    private static let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut,
        .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed,
        .secureConnectionFailed]

    public var message: String {
        switch self {
        case .signIn: return "Your MangaBaka sign-in needs attention. Reconnect your account, then try again."
        case .offline: return "MangaBaka can't be reached. Check your connection, then try again."
        case .busy(let seconds): return "MangaBaka is busy. Try again in \(max(1, seconds)) seconds."
        }
    }
}
