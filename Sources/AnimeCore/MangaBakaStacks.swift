import Foundation

/// MangaBaka Stacks: public, curated lists of series made by MangaBaka's
/// members and staff. Only the public routes are used: browsing, searching and
/// reading a stack need no account. Saving a stack is kept on this device.

public enum MangaBakaStackSort: String, CaseIterable, Codable, Hashable, Sendable {
    case trending = "trending_7d"
    case trendingMonth = "trending_30d"
    case votes = "vote_count_desc"
    case saves = "save_count_desc"
    case updated = "updated_at_desc"
    case newest = "first_published_at_desc"
    case mostSeries = "entry_count_desc"
    case fewestSeries = "entry_count_asc"
    case name = "name_asc"
    public var label: String {
        switch self {
        case .trending: return "Trending this week"
        case .trendingMonth: return "Trending this month"
        case .votes: return "Most voted"
        case .saves: return "Most saved"
        case .updated: return "Recently updated"
        case .newest: return "Newest"
        case .mostSeries: return "Most series"
        case .fewestSeries: return "Fewest series"
        case .name: return "Name"
        }
    }
}

/// The stack lists Explore offers.
public enum MangaBakaStackShelf: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case featured, trending, top, new, saved
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .featured: return "Featured"
        case .trending: return "Trending"
        case .top: return "Top"
        case .new: return "New"
        case .saved: return "Saved"
        }
    }
    /// The search order for a shelf that searches; nil for Featured and Saved.
    public var sort: MangaBakaStackSort? {
        switch self {
        case .featured, .saved: return nil
        case .trending: return .trending
        case .top: return .votes
        case .new: return .newest
        }
    }
}

public struct MangaBakaStackOwner: Codable, Hashable, Sendable {
    public let username: String?
    public let name: String?
    public init(username: String?, name: String?) { self.username = username; self.name = name }
    /// The name to show: the display name, else the username.
    public var displayName: String? {
        let shown = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !shown.isEmpty { return shown }
        let user = (username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return user.isEmpty ? nil : user
    }
}

/// One of up to four covers MangaBaka sends to preview a stack.
public struct MangaBakaStackCover: Codable, Hashable, Sendable {
    public let seriesID: Int?
    public let raw: String?
    public let x150: String?
    public let x250: String?
    public let x350: String?
    public init(seriesID: Int?, raw: String? = nil, x150: String? = nil, x250: String? = nil, x350: String? = nil) {
        self.seriesID = seriesID; self.raw = raw; self.x150 = x150; self.x250 = x250; self.x350 = x350
    }
    private enum CodingKeys: String, CodingKey { case seriesID = "series_id", cover }
    private struct Sizes: Codable { let raw: String?; let x150: String?; let x250: String?; let x350: String? }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seriesID = MangaBakaStack.lenientInt(c, .seriesID)
        // A cover that isn't an object is malformed: lists drop that entry.
        let sizes = try c.decodeIfPresent(Sizes.self, forKey: .cover)
        raw = sizes?.raw; x150 = sizes?.x150; x250 = sizes?.x250; x350 = sizes?.x350
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(seriesID, forKey: .seriesID)
        try c.encode(Sizes(raw: raw, x150: x150, x250: x250, x350: x350), forKey: .cover)
    }
    /// The size cards draw: a public HTTPS address only.
    public var thumbnailURL: URL? { [x250, x350, x150, raw].compactMap { $0 }.compactMap(MangaBakaSeries.publicURL).first }
}

/// A stack as lists show it.
public struct MangaBakaStack: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    public let description: String?
    public let kind: String?
    public let contentRating: String?
    public let isSpoiler: Bool
    public let isFeatured: Bool
    public let owner: MangaBakaStackOwner?
    public let entryCount: Int
    public let voteCount: Int
    public let saveCount: Int
    public let updatedAt: String?
    public let covers: [MangaBakaStackCover]
    public let canonicalURL: String?

    public init(id: Int, title: String, description: String? = nil, kind: String? = nil, contentRating: String? = nil,
                isSpoiler: Bool = false, isFeatured: Bool = false, owner: MangaBakaStackOwner? = nil,
                entryCount: Int = 0, voteCount: Int = 0, saveCount: Int = 0, updatedAt: String? = nil,
                covers: [MangaBakaStackCover] = [], canonicalURL: String? = nil) {
        self.id = id; self.title = title; self.description = description; self.kind = kind; self.contentRating = contentRating
        self.isSpoiler = isSpoiler; self.isFeatured = isFeatured; self.owner = owner; self.entryCount = entryCount
        self.voteCount = voteCount; self.saveCount = saveCount; self.updatedAt = updatedAt; self.covers = covers
        self.canonicalURL = canonicalURL
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, description, kind, owner, covers
        case contentRating = "content_rating", isSpoiler = "is_spoiler", isFeatured = "is_featured"
        case entryCount = "entry_count", voteCount = "vote_count", saveCount = "save_count"
        case updatedAt = "updated_at", canonicalURL = "canonical_url"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = Self.lenientInt(c, .id), id > 0 else { throw MangaBakaError.invalidResponse }
        self.id = id
        title = ((try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = ((try? c.decodeIfPresent(String.self, forKey: .description)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
        description = text?.isEmpty == false ? text : nil
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil
        contentRating = (try? c.decodeIfPresent(String.self, forKey: .contentRating)) ?? nil
        isSpoiler = ((try? c.decodeIfPresent(Bool.self, forKey: .isSpoiler)) ?? nil) ?? false
        isFeatured = ((try? c.decodeIfPresent(Bool.self, forKey: .isFeatured)) ?? nil) ?? false
        owner = (try? c.decodeIfPresent(MangaBakaStackOwner.self, forKey: .owner)) ?? nil
        entryCount = max(0, Self.lenientInt(c, .entryCount) ?? 0)
        voteCount = max(0, Self.lenientInt(c, .voteCount) ?? 0)
        saveCount = max(0, Self.lenientInt(c, .saveCount) ?? 0)
        updatedAt = (try? c.decodeIfPresent(String.self, forKey: .updatedAt)) ?? nil
        // A malformed preview cover is left out rather than losing the stack.
        let rawCovers = (try? c.decodeIfPresent([LenientCover].self, forKey: .covers)) ?? nil
        covers = Array((rawCovers ?? []).compactMap(\.value).prefix(4))
        canonicalURL = (try? c.decodeIfPresent(String.self, forKey: .canonicalURL)) ?? nil
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(title, forKey: .title)
        try c.encodeIfPresent(description, forKey: .description); try c.encodeIfPresent(kind, forKey: .kind)
        try c.encodeIfPresent(contentRating, forKey: .contentRating)
        try c.encode(isSpoiler, forKey: .isSpoiler); try c.encode(isFeatured, forKey: .isFeatured)
        try c.encodeIfPresent(owner, forKey: .owner)
        try c.encode(entryCount, forKey: .entryCount); try c.encode(voteCount, forKey: .voteCount); try c.encode(saveCount, forKey: .saveCount)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt); try c.encode(covers, forKey: .covers)
        try c.encodeIfPresent(canonicalURL, forKey: .canonicalURL)
    }
    private struct LenientCover: Decodable {
        let value: MangaBakaStackCover?
        init(from decoder: Decoder) throws { value = try? MangaBakaStackCover(from: decoder) }
    }
    static func lenientInt<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> Int? {
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? c.decodeIfPresent(Double.self, forKey: key), value.isFinite, abs(value) < 1e12 { return Int(value) }
        if let value = try? c.decodeIfPresent(String.self, forKey: key) { return Int(value) }
        return nil
    }

    public var displayTitle: String { title.isEmpty ? "Untitled stack" : title }
    /// The stack's page on MangaBaka's website.
    public var webURL: URL {
        if let canonicalURL, let url = MangaBakaSeries.publicURL(canonicalURL) { return url }
        return URL(string: "https://mangabaka.org/stacks/\(id)")!
    }
    public var rating: MangaBakaContentRating? { contentRating.flatMap(MangaBakaContentRating.init(rawValue:)) }
    /// Shown under the person's content settings. An unrated stack follows "include unrated".
    public func isVisible(contentFilter: MangaBakaContentFilter) -> Bool {
        guard let rating else { return contentFilter.includeUnrated || contentRating == nil }
        return contentFilter.ratings.contains(rating)
    }
    public var kindLabel: String? {
        switch kind {
        case "official": return "Official"
        case "community": return "Community"
        case "personal": return "Personal"
        default: return nil
        }
    }
}

/// One series in a stack, in the stack's order, with the curator's note.
public struct MangaBakaStackEntry: Hashable, Identifiable, Sendable {
    public let rank: Int
    public let note: String?
    public let series: MangaBakaSeries
    public var id: Int { series.id }
    public init(rank: Int, note: String?, series: MangaBakaSeries) { self.rank = rank; self.note = note; self.series = series }
}

/// A stack with its series.
public struct MangaBakaStackDetail: Sendable {
    public let stack: MangaBakaStack
    public let entries: [MangaBakaStackEntry]
    /// Series merged into another or removed from MangaBaka since the stack was made.
    public let unavailable: Int
    public init(stack: MangaBakaStack, entries: [MangaBakaStackEntry], unavailable: Int) {
        self.stack = stack; self.entries = entries; self.unavailable = unavailable
    }
}

struct MBStackDetailResponse: Decodable {
    let detail: MangaBakaStackDetail
    private enum Keys: String, CodingKey { case data }
    private enum EntryKeys: String, CodingKey { case kind, rank, note, series }
    private struct RawEntries: Decodable {
        let entries: [RawEntry]
        private enum Keys: String, CodingKey { case entries }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            entries = (try? c.decodeIfPresent([RawEntry].self, forKey: .entries)) ?? []
        }
    }
    private struct RawEntry: Decodable {
        let kind: String?
        let rank: Int?
        let note: String?
        let series: MangaBakaSeries?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: EntryKeys.self)
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil
            rank = MangaBakaStack.lenientInt(c, .rank)
            let text = ((try? c.decodeIfPresent(String.self, forKey: .note)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
            note = text?.isEmpty == false ? text : nil
            series = (try? c.decodeIfPresent(MangaBakaSeries.self, forKey: .series)) ?? nil
        }
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let stack = try c.decode(MangaBakaStack.self, forKey: .data)
        let raw = try c.decode(RawEntries.self, forKey: .data).entries
        var seen = Set<Int>(), entries: [MangaBakaStackEntry] = [], unavailable = 0
        for (index, entry) in raw.enumerated() {
            guard entry.kind == nil || entry.kind == "series", let series = entry.series, series.id > 0 else { unavailable += 1; continue }
            guard seen.insert(series.id).inserted else { continue }
            entries.append(MangaBakaStackEntry(rank: entry.rank ?? index + 1, note: entry.note, series: series))
        }
        entries.sort { $0.rank < $1.rank }
        detail = MangaBakaStackDetail(stack: stack, entries: entries, unavailable: unavailable)
    }
}

/// Stacks saved on this device, newest first. Kept small and synced with the
/// app's other settings.
public struct MangaBakaSavedStacks: Codable, Equatable, Sendable {
    public static let storageKey = "mangabaka.stacks.saved.v1"
    public static let limit = 300
    public var schemaVersion = 1
    public private(set) var stacks: [MangaBakaStack] = []
    public init(stacks: [MangaBakaStack] = []) {
        var seen = Set<Int>()
        self.stacks = Array(stacks.filter { seen.insert($0.id).inserted }.prefix(Self.limit))
    }
    public init(data: Data?) {
        guard let data, let saved = try? JSONDecoder().decode(Self.self, from: data) else { self.init(); return }
        self.init(stacks: saved.stacks)
    }
    public var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    public func contains(_ id: Int) -> Bool { stacks.contains { $0.id == id } }
    /// Saves a stack at the top, or refreshes the copy already saved in place.
    public mutating func save(_ stack: MangaBakaStack) {
        if let index = stacks.firstIndex(where: { $0.id == stack.id }) { stacks[index] = stack; return }
        stacks.insert(stack, at: 0)
        if stacks.count > Self.limit { stacks.removeLast(stacks.count - Self.limit) }
    }
    public mutating func remove(_ id: Int) { stacks.removeAll { $0.id == id } }
    public mutating func toggle(_ stack: MangaBakaStack) { if contains(stack.id) { remove(stack.id) } else { save(stack) } }
    /// Keeps saved copies current when a list shows a newer version.
    public mutating func refresh(from fresh: [MangaBakaStack]) {
        for stack in fresh { if let index = stacks.firstIndex(where: { $0.id == stack.id }) { stacks[index] = stack } }
    }
}
