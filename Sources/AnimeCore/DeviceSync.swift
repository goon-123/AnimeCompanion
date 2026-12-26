import Foundation

/// Explicitly scoped preferences. Credentials, callbacks, migration markers and
/// device-specific folder bookmarks must never enter a portable backup.
public enum DeviceSyncPreferences {
    public static let keys: Set<String> = Set<String>([
        "appearance.scheme.v1", "appearance.theme.v1", "home.sections.v1", "home.ipadArtworkSize.v1", "home.columns.v1", "home.headerArtwork.v1", "home.reading.showsSource.v1", "home.community.filter.v1", "navigation.tabs.v1",
        TabletLayout.preferenceKey, "explore.design", "explore.layout.anime.v1", "explore.layout.reading.v1",
        "explore.layout.discovery.v1", "explore.layout.grid.v1", "explore.layout.phoneAnime.v1", "explore.layout.phoneReading.v1",
        "library.savedViews.v1", "discovery.feeds.v1", "chapters.preferences.v1", "episodes.newestFirst.v1", "library.layout", "library.sort", "library.reversed", "library.columns",
        "library.anime.defaultStatus", "library.reading.defaultStatus", "library.combined.defaultStatus",
        "library.shared.grid.minimum.v1", "library.airingProgressSource", "library.mediaSection",
        "mangabaka.library.layout", "mangabaka.library.sort", "mangabaka.library.ascending",
        "mangabaka.browseLayout", "mangabaka.contentFilter.v1", "combined.library.sort", "combined.library.ascending", "manga.search.sources.v1", "manga.search.pinnedOnly.v1",
        "discovery.layout", "discovery.columns", "discovery.dub.preferences.v1", "app.mediaSection",
        "content.includeAdult", "tracking.automaticallyComplete", "episodes.defaultFilter.v1",
        "series.appearance.style.v1", "series.more-info.layout.v1", "series.layout.anime.v1",
        "series.layout.manga.v1", "series.layout.reader.v1", "series.artwork.anilist-logo-fallback.v1",
        "series.artwork.anilist-banner-fallback.v1", "series.artwork.anilist-poster-fallback.v1",
        "community.destination.v1", "community.episodeOffsets.v1", "manga.showMatureSources", "manga.chaptersNewestFirst",
        "schedule.releaseType", "schedule.libraryOnly", "schedule.weekly.mode", "schedule.weekly.layout", "schedule.airing.layout",
        "playback.enabled", "playback.autoMarkEpisodes", "playback.completionThreshold", "playback.player",
        "playback.audioFilter", "playback.torrentSort", "torbox.files.sort",
        "news.readingHistory", "news.reader.v1", "news.preferences.v1", "news.compact", "news.unreadOnly", "news.popularPeriod",
        "accounts.selectedProvider", "explore.poster.fillScreen", "explore.poster.balanced",
        "explore.poster.list", "explore.poster.grid", "explore.poster.shelf", "explore.poster.featured",
        "library.poster.list", "library.poster.grid", "library.poster.shelf", "library.poster.featured",
        "mangabaka.stacks.saved.v1"
    ]).union(SeriesCollection.syncedKeys).union(CoverDetails.syncedKeys)
        .union(["manga.animatedImages", "manga.sources.grouping", "manga.sources.language", "metadata.source",
                "savedSeries.categoryPreference", "savedSeries.order", "savedSeries.reversed"])

    /// Choices each device makes for itself. Sync leaves them alone, because an
    /// iPhone and an iPad would undo each other. A backup keeps them, and gives
    /// them back only to the same kind of device.
    public static let deviceKeys: Set<String> = [
        DeviceView.storageKey, LibraryLook.storageKey, ReadingPageLook.storageKey, SourcePageLook.storageKey,
        SeasonTilesLook.storageKey, SeasonTilesLook.shownKey, HomePictureLook.storageKey,
        "navigation.sidebarFolded.v1", "phone.animeBrowse.layout.v1"
    ]
}

public enum DeviceSyncPreference: Codable, Equatable, Sendable {
    case string(String), bool(Bool), integer(Int), decimal(Double), data(Data)
}

public enum DeviceSyncError: LocalizedError {
    case invalid, newerVersion, tooLarge
    public var errorDescription: String? {
        switch self {
        case .invalid: return "This sync file could not be read. Existing data has been kept."
        case .newerVersion: return "This sync file needs a newer version of the app. Update this device before syncing."
        case .tooLarge: return "This sync file exceeds the supported storage limit. Existing data has been kept."
        }
    }
}

public enum DeviceSyncCoding {
    public static let maximumBytes = 48_000_000
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    public static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        guard data.count <= maximumBytes else { throw DeviceSyncError.tooLarge }
        return try JSONDecoder().decode(type, from: data)
    }
    public static func component(_ value: String) -> String {
        Data(value.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    public static func string(_ component: String) throws -> String {
        var raw = component.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        raw += String(repeating: "=", count: (4 - raw.count % 4) % 4)
        guard let data = Data(base64Encoded: raw), let value = String(data: data, encoding: .utf8),
              !value.isEmpty, Self.component(value) == component else { throw DeviceSyncError.invalid }
        return value
    }
}

/// Each field is an independent register. A nil value is a durable deletion,
/// preventing an offline device from resurrecting a removed link or extension.
public struct DeviceSyncEntry: Codable, Equatable, Sendable {
    public let clock: Int64
    public let author: String
    public let value: Data?
    public init(clock: Int64, author: String, value: Data?) { self.clock = clock; self.author = author; self.value = value }
    fileprivate func wins(over other: Self) -> Bool {
        if clock != other.clock { return clock > other.clock }
        if author != other.author { return author > other.author }
        // Also converge when a damaged/cloned journal reuses a stamp.
        return (value?.base64EncodedString() ?? "~") > (other.value?.base64EncodedString() ?? "~")
    }
}

public struct DeviceSyncDocument: Codable, Equatable, Sendable {
    public var format = "AnimeCompanion.DeviceSync"
    public var version = 1
    public var entries: [String: DeviceSyncEntry] = [:]
    public init() {}
    public var values: [String: Data] { entries.compactMapValues(\.value) }
    public mutating func merge(_ other: Self) throws {
        try other.validate()
        for (key, entry) in other.entries {
            if entries[key].map({ entry.wins(over: $0) }) ?? true { entries[key] = entry }
        }
    }
    public func validate() throws {
        guard format == "AnimeCompanion.DeviceSync" else { throw DeviceSyncError.invalid }
        guard version == 1 else { throw DeviceSyncError.newerVersion }
        guard entries.count <= 150_000 else { throw DeviceSyncError.tooLarge }
        for (key, entry) in entries {
            guard entry.clock >= 0, entry.clock < Int64.max - 1_000_000,
                  entry.author.isEmpty || UUID(uuidString: entry.author) != nil else { throw DeviceSyncError.invalid }
            try DeviceSyncPayload.validate(key: key, value: entry.value)
        }
        _ = try DeviceSyncPayload(values: values)
    }
    /// A file from another device. Entries this version doesn't know, or can't
    /// read, are left out instead of refusing the whole file: two devices are
    /// often on different versions, and settings get new names.
    public static func read(_ data: Data) throws -> Self {
        var value = try DeviceSyncCoding.decode(Self.self, data)
        value.dropUnusable(); try value.validate(); return value
    }
    public mutating func dropUnusable() {
        entries = entries.filter { key, entry in
            entry.clock >= 0 && entry.clock < Int64.max - 1_000_000 && (entry.author.isEmpty || UUID(uuidString: entry.author) != nil)
                && DeviceSyncPayload.usable(key: key, value: entry.value)
        }
    }
}

/// The journal remembers what was actually applied, separately from desired
/// cloud values. A failed extension download remains pending instead of being
/// echoed back as a deletion on the next pass.
public struct DeviceSyncJournal: Codable, Sendable {
    public let deviceID: String
    public var document = DeviceSyncDocument()
    public private(set) var observed: [String: Data] = [:]
    public private(set) var bootstrapping = true
    public init(deviceID: String = UUID().uuidString) { self.deviceID = deviceID }
    /// The journal an earlier version left behind. A setting that has since been
    /// renamed is forgotten; it must neither stop sync nor read as a deletion.
    public static func read(_ data: Data) throws -> Self {
        var saved = try JSONDecoder().decode(Self.self, from: data)
        saved.document.dropUnusable()
        saved.observed = saved.observed.filter { DeviceSyncPayload.usable(key: $0.key, value: $0.value) }
        try saved.document.validate()
        return saved
    }
    public mutating func observe(_ current: [String: Data], now: Date = Date()) {
        let changed = Set(current.keys).union(observed.keys).filter { current[$0] != observed[$0] }
        let clock = bootstrapping ? 0 : nextClock(now)
        for key in changed { document.entries[key] = DeviceSyncEntry(clock: clock, author: deviceID, value: current[key]) }
        observed = current
    }
    public mutating func finishBootstrap(now: Date = Date()) {
        let clock = nextClock(now)
        for (key, entry) in document.entries where entry.clock == 0 {
            document.entries[key] = DeviceSyncEntry(clock: clock, author: deviceID, value: entry.value)
        }
        bootstrapping = false
    }
    public mutating func acceptApplied(_ actual: [String: Data], baseline: [String: Data], desired: [String: Data], now: Date = Date()) {
        let clock = nextClock(now)
        for key in Set(actual.keys).union(baseline.keys) where actual[key] != baseline[key] && actual[key] != desired[key] {
            document.entries[key] = DeviceSyncEntry(clock: clock, author: deviceID, value: actual[key])
        }
        observed = actual
    }
    public mutating func restore(_ values: [String: Data], now: Date = Date()) throws {
        _ = try DeviceSyncPayload(values: values)
        let clock = nextClock(now)
        for (key, value) in values { document.entries[key] = DeviceSyncEntry(clock: clock, author: deviceID, value: value) }
        bootstrapping = false
    }
    private func nextClock(_ now: Date) -> Int64 {
        let latest = document.entries.values.map(\.clock).max() ?? 0
        return max(latest + 1, Int64(max(1, min(Double(Int64.max / 2), now.timeIntervalSince1970 * 1000))))
    }
}

public struct DeviceSyncMangaTitle: Codable, Sendable {
    public let title: MangaTitleReference
    public let addedAt: Date
    /// Missing in files made before build 251.
    public var savedAt: Date?
}
/// One of the person's own Local categories and its place among them.
public struct DeviceSyncCategory: Codable, Sendable {
    public let category: SavedCategory
    public let order: Int
}
public struct DeviceSyncReadingHistory: Codable, Sendable {
    public let lastReadAt: Date?
    public let lastChapterURL: String?
}
public struct DeviceSyncMangaExtension: Codable, Sendable {
    public let descriptor: MangaExtensionDescriptor
    public let enabled: Bool
    /// The languages kept, sorted; empty keeps every one. Missing in files made before build 252.
    public let languages: [String]?
    public init(descriptor: MangaExtensionDescriptor, enabled: Bool, languages: [String]? = nil) {
        self.descriptor = descriptor; self.enabled = enabled; self.languages = languages
    }
    public init(_ installed: InstalledMangaExtension) {
        self.init(descriptor: installed.descriptor, enabled: installed.enabled, languages: (installed.languages ?? []).sorted())
    }
    public var keptLanguages: Set<String>? { languages.flatMap { $0.isEmpty ? nil : Set($0) } }
    /// What to download here. The version the other device has is often no longer
    /// published, so the repository's current one is taken unless it is older.
    /// Nothing when this device already has one as new.
    public func package(installed: MangaExtensionDescriptor?, catalog: MangaExtensionCatalog?) -> MangaExtensionDescriptor? {
        if let installed, installed.versionCode >= descriptor.versionCode { return nil }
        return catalog?.extensions.first { $0.id == descriptor.id && $0.supportsRuntime && $0.versionCode >= descriptor.versionCode } ?? descriptor
    }
}

/// Split membership, metadata, history and each chapter's progress so edits to
/// two books (or two chapters of the same book) never replace an entire library.
public struct DeviceSyncPayload: Sendable {
    public var preferences: [String: DeviceSyncPreference] = [:]
    public var reading = MangaReadingState()
    public var links = MangaSourceLinkState()
    public var extensions: [String: DeviceSyncMangaExtension] = [:]
    public var repositoryAdded = false
    public var playback: [String: PlaybackProgress] = [:]
    public var categories = SavedCategories()
    public init() {}

    public static func readingValues(_ state: MangaReadingState) throws -> [String: Data] {
        var values: [String: Data] = ["reader.preferences": try DeviceSyncCoding.encode(state.preferences),
                                     "reader.recent": try DeviceSyncCoding.encode(state.recentSources)]
        for source in state.pinnedSources { values["reader.pin." + DeviceSyncCoding.component(source)] = try DeviceSyncCoding.encode(true) }
        for record in state.records {
            let id = DeviceSyncCoding.component(record.id)
            values["book.title." + id] = try DeviceSyncCoding.encode(DeviceSyncMangaTitle(title: record.title, addedAt: record.addedAt, savedAt: record.savedAt))
            if let marks = record.bookmarks, !marks.isEmpty { values["book.marks." + id] = try DeviceSyncCoding.encode(marks.sorted()) }
            values["book.saved." + id] = try DeviceSyncCoding.encode(record.saved)
            values["book.history." + id] = try DeviceSyncCoding.encode(DeviceSyncReadingHistory(lastReadAt: record.lastReadAt, lastChapterURL: record.lastChapterURL))
            for position in record.positions {
                values["book.position." + id + "." + DeviceSyncCoding.component(position.chapterURL)] = try DeviceSyncCoding.encode(position)
            }
        }
        for group in state.groups ?? [] {
            values["book.group." + DeviceSyncCoding.component(group.id)] = try DeviceSyncCoding.encode(group)
        }
        return values
    }
    public static func linkValues(_ state: MangaSourceLinkState) throws -> [String: Data] {
        try Dictionary(uniqueKeysWithValues: state.links.map { ("link." + DeviceSyncCoding.component($0.key), try DeviceSyncCoding.encode($0.value)) })
    }
    public static func categoryValues(_ state: SavedCategories) throws -> [String: Data] {
        var values: [String: Data] = [:]
        for (order, category) in state.categories.enumerated() {
            values["category." + DeviceSyncCoding.component(category.id.uuidString)] = try DeviceSyncCoding.encode(DeviceSyncCategory(category: category, order: order))
        }
        for (series, ids) in state.assignments {
            values["shelf." + DeviceSyncCoding.component(series)] = try DeviceSyncCoding.encode(ids.map(\.uuidString).sorted())
        }
        return values
    }
    public func encodedValues() throws -> [String: Data] {
        var values = try Self.readingValues(reading)
        values.merge(try Self.categoryValues(categories)) { _, new in new }
        values.merge(try Self.linkValues(links)) { _, new in new }
        for (key, value) in preferences { values["preference." + key] = try DeviceSyncCoding.encode(value) }
        values["extensions.repository"] = try DeviceSyncCoding.encode(repositoryAdded)
        for (id, value) in extensions { values["extension." + DeviceSyncCoding.component(id)] = try DeviceSyncCoding.encode(value) }
        for (id, value) in playback { values["playback." + DeviceSyncCoding.component(id)] = try DeviceSyncCoding.encode(value) }
        return values
    }

    /// Only modify fields that have not changed since the sync read started.
    /// This is also used inside the storage actors, after acquiring their turn.
    public static func patch(current: [String: Data], expected: [String: Data], desired: [String: Data]) -> [String: Data] {
        var result = current
        for key in Set(expected.keys).union(desired.keys) where current[key] == expected[key] && expected[key] != desired[key] {
            result[key] = desired[key]
        }
        return result
    }

    public init(values: [String: Data]) throws {
        self.init()
        var titles: [String: DeviceSyncMangaTitle] = [:]
        var saved: [String: Bool] = [:], history: [String: DeviceSyncReadingHistory] = [:]
        var positions: [String: [MangaReadingPosition]] = [:]
        var groups: [MangaSeriesGroup] = [], marks: [String: [String]] = [:]
        var shelves: [DeviceSyncCategory] = [], shelved: [String: Set<UUID>] = [:]
        for (key, value) in values {
            try Self.validate(key: key, value: value)
            let parts = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            if key.hasPrefix("preference.") { preferences[String(key.dropFirst(11))] = try DeviceSyncCoding.decode(DeviceSyncPreference.self, value) }
            else if key == "reader.preferences" { reading.preferences = try DeviceSyncCoding.decode(WebtoonPreferences.self, value) }
            else if key == "reader.recent" { reading.recentSources = try DeviceSyncCoding.decode([String].self, value) }
            else if key.hasPrefix("reader.pin.") { if try DeviceSyncCoding.decode(Bool.self, value) { reading.pinnedSources.insert(try DeviceSyncCoding.string(parts[2])) } }
            else if key == "extensions.repository" { repositoryAdded = try DeviceSyncCoding.decode(Bool.self, value) }
            else if key.hasPrefix("extension.") { extensions[try DeviceSyncCoding.string(parts[1])] = try DeviceSyncCoding.decode(DeviceSyncMangaExtension.self, value) }
            else if key.hasPrefix("link.") { links.links[try DeviceSyncCoding.string(parts[1])] = try DeviceSyncCoding.decode(MangaSourceLink.self, value) }
            else if key.hasPrefix("playback.") { playback[try DeviceSyncCoding.string(parts[1])] = try DeviceSyncCoding.decode(PlaybackProgress.self, value) }
            else if key.hasPrefix("category.") { shelves.append(try DeviceSyncCoding.decode(DeviceSyncCategory.self, value)) }
            else if key.hasPrefix("shelf.") {
                shelved[try DeviceSyncCoding.string(parts[1])] = Set(try DeviceSyncCoding.decode([String].self, value).compactMap(UUID.init(uuidString:)))
            }
            else if parts[0] == "book" {
                let id = try DeviceSyncCoding.string(parts[2])
                switch parts[1] {
                case "title": titles[id] = try DeviceSyncCoding.decode(DeviceSyncMangaTitle.self, value)
                case "saved": saved[id] = try DeviceSyncCoding.decode(Bool.self, value)
                case "history": history[id] = try DeviceSyncCoding.decode(DeviceSyncReadingHistory.self, value)
                case "marks": marks[id] = try DeviceSyncCoding.decode([String].self, value)
                case "position": positions[id, default: []].append(try DeviceSyncCoding.decode(MangaReadingPosition.self, value))
                case "group":
                    let group = try DeviceSyncCoding.decode(MangaSeriesGroup.self, value)
                    guard group.id == id else { throw DeviceSyncError.invalid }
                    groups.append(group)
                default: throw DeviceSyncError.invalid
                }
            }
        }
        for (id, item) in titles.sorted(by: { $0.key < $1.key }) {
            guard item.title.id == id else { throw DeviceSyncError.invalid }
            var record = MangaReadingRecord(title: item.title, saved: saved[id] ?? false, addedAt: item.addedAt)
            record.lastReadAt = history[id]?.lastReadAt; record.lastChapterURL = history[id]?.lastChapterURL
            record.savedAt = item.savedAt; record.bookmarks = marks[id].map(Set.init)
            record.positions = (positions[id] ?? []).sorted { $0.chapterURL < $1.chapterURL }
            reading.records.append(record)
        }
        reading.groups = groups.isEmpty ? nil : groups
        reading.normalizeGroups()
        categories = Self.categories(shelves, shelved)
        guard reading.records.count <= 5000, groups.count <= 5000, links.links.count <= 5000, extensions.count <= MangaExtensionState.maximumInstallations,
              reading.recentSources.count <= 20, reading.pinnedSources.count <= 5000, categories.categories.count <= 1000, categories.assignments.count <= 5000,
              reading.records.allSatisfy({ $0.positions.count <= 10000 }) else { throw DeviceSyncError.tooLarge }
        reading.preferences.normalize()
        // Respect the existing stores' size limits before applying any section.
        guard try DeviceSyncCoding.encode(reading).count <= 16_000_000,
              try DeviceSyncCoding.encode(links).count <= 16_000_000 else { throw DeviceSyncError.tooLarge }
    }

    /// Two devices may each have made a category with the same name. They become
    /// one, and every device picks the same one to keep.
    private static func categories(_ shelves: [DeviceSyncCategory], _ shelved: [String: Set<UUID>]) -> SavedCategories {
        var kept: [String: SavedCategory] = [:], renamed: [UUID: UUID] = [:], ordered: [SavedCategory] = []
        for item in shelves.sorted(by: { $0.category.id.uuidString < $1.category.id.uuidString }) {
            let name = item.category.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            if let same = kept[name] { renamed[item.category.id] = same.id } else { kept[name] = item.category }
        }
        for item in shelves.sorted(by: { ($0.order, $0.category.name, $0.category.id.uuidString) < ($1.order, $1.category.name, $1.category.id.uuidString) })
        where renamed[item.category.id] == nil { ordered.append(item.category) }
        return SavedCategories(categories: ordered, assignments: shelved.mapValues { Set($0.map { renamed[$0] ?? $0 }) })
    }

    /// Whether this version can use the entry.
    public static func usable(key: String, value: Data?) -> Bool { (try? validate(key: key, value: value)) != nil }

    public static func validate(key: String, value: Data?) throws {
        guard key.count <= 16000 else { throw DeviceSyncError.tooLarge }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let known: Bool
        if key.hasPrefix("preference.") { known = DeviceSyncPreferences.keys.contains(String(key.dropFirst(11))) }
        else if ["reader.preferences", "reader.recent", "extensions.repository"].contains(key) { known = true }
        else if parts.count == 2, ["extension", "link", "playback", "category", "shelf"].contains(parts[0]) { _ = try DeviceSyncCoding.string(parts[1]); known = true }
        else if parts.count == 3, parts[0] == "reader", parts[1] == "pin" { _ = try DeviceSyncCoding.string(parts[2]); known = true }
        else if parts.count >= 3, parts[0] == "book" {
            _ = try DeviceSyncCoding.string(parts[2])
            if parts.count == 4, parts[1] == "position" { _ = try DeviceSyncCoding.string(parts[3]); known = true }
            else { known = parts.count == 3 && ["title", "saved", "history", "group", "marks"].contains(parts[1]) }
        } else { known = false }
        guard known else { throw DeviceSyncError.invalid }
        guard let value else { return }
        guard value.count <= 4_000_000 else { throw DeviceSyncError.tooLarge }
        if key.hasPrefix("preference.") { _ = try DeviceSyncCoding.decode(DeviceSyncPreference.self, value) }
        else if key == "reader.preferences" { _ = try DeviceSyncCoding.decode(WebtoonPreferences.self, value) }
        else if key == "reader.recent" { _ = try DeviceSyncCoding.decode([String].self, value) }
        else if key == "extensions.repository" || key.hasPrefix("reader.pin.") || key.hasPrefix("book.saved.") { _ = try DeviceSyncCoding.decode(Bool.self, value) }
        else if key.hasPrefix("book.marks.") || key.hasPrefix("shelf.") { _ = try DeviceSyncCoding.decode([String].self, value) }
        else if key.hasPrefix("category.") {
            let item = try DeviceSyncCoding.decode(DeviceSyncCategory.self, value)
            guard item.category.id.uuidString == (try DeviceSyncCoding.string(parts[1])), SavedCategories.clean(item.category.name) != nil else { throw DeviceSyncError.invalid }
        }
        else if key.hasPrefix("extension.") {
            let item = try DeviceSyncCoding.decode(DeviceSyncMangaExtension.self, value)
            guard item.descriptor.id == (try DeviceSyncCoding.string(parts[1])), item.descriptor.supportsRuntime else { throw DeviceSyncError.invalid }
        } else if key.hasPrefix("link.") {
            let item = try DeviceSyncCoding.decode(MangaSourceLink.self, value)
            guard item.id == (try DeviceSyncCoding.string(parts[1])), !item.library.accountID.isEmpty,
                  item.library.seriesID > 0, !item.title.manga.url.isEmpty,
                  !item.title.source.extensionID.isEmpty, !item.title.source.sourceID.isEmpty else { throw DeviceSyncError.invalid }
        } else if key.hasPrefix("book.title.") {
            let item = try DeviceSyncCoding.decode(DeviceSyncMangaTitle.self, value)
            guard item.title.id == (try DeviceSyncCoding.string(parts[2])), !item.title.manga.url.isEmpty,
                  !item.title.source.extensionID.isEmpty, !item.title.source.sourceID.isEmpty else { throw DeviceSyncError.invalid }
        } else if key.hasPrefix("book.history.") { _ = try DeviceSyncCoding.decode(DeviceSyncReadingHistory.self, value) }
        else if key.hasPrefix("book.group.") {
            let item = try DeviceSyncCoding.decode(MangaSeriesGroup.self, value)
            guard item.id == (try DeviceSyncCoding.string(parts[2])), item.members.count <= MangaSeriesGroup.maximumMembers * 2,
                  item.members.allSatisfy({ !$0.isEmpty }) else { throw DeviceSyncError.invalid }
        }
        else if key.hasPrefix("book.position.") {
            let item = try DeviceSyncCoding.decode(MangaReadingPosition.self, value)
            guard item.chapterURL == (try DeviceSyncCoding.string(parts[3])) else { throw DeviceSyncError.invalid }
        } else if key.hasPrefix("playback.") {
            let item = try DeviceSyncCoding.decode(PlaybackProgress.self, value)
            let id = try DeviceSyncCoding.string(parts[1])
            let components = id.split(separator: ":").compactMap { Int($0) }
            guard components.count == 2, components.allSatisfy({ $0 > 0 }),
                  item.position.isFinite, item.position >= 0, item.duration.map({ $0.isFinite && $0 >= 0 }) ?? true else { throw DeviceSyncError.invalid }
        }
    }
}

/// What a person can choose to bring back from a backup.
public enum DeviceSyncBackupPart: String, CaseIterable, Sendable {
    case library, sources, settings
    public init(key: String) {
        if key.hasPrefix("extension") || key.hasPrefix("reader.pin.") || key == "reader.recent" { self = .sources }
        else if key.hasPrefix("preference.") || key == "reader.preferences" { self = .settings }
        else { self = .library }
    }
}

public struct DeviceSyncBackup: Codable, Sendable {
    public let format: String
    public let version: Int
    public let createdAt: Date
    public private(set) var values: [String: Data]
    /// "iPhone" or "iPad", and the choices that belong to that kind of device.
    public private(set) var device: String?
    public private(set) var deviceValues: [String: DeviceSyncPreference]?
    public private(set) var appVersion: String?
    /// Entries this version could not use. The rest of the file is fine.
    public private(set) var skipped = 0
    private enum CodingKeys: String, CodingKey { case format, version, createdAt, values, device, deviceValues, appVersion }
    public init(values: [String: Data], createdAt: Date = Date(), device: String? = nil,
                deviceValues: [String: DeviceSyncPreference]? = nil, appVersion: String? = nil) {
        format = "AnimeCompanion.Backup"; version = 1; self.values = values; self.createdAt = createdAt
        self.device = device; self.deviceValues = deviceValues; self.appVersion = appVersion
    }
    public static func read(_ data: Data) throws -> Self {
        guard var result = try? DeviceSyncCoding.decode(Self.self, data), result.format == "AnimeCompanion.Backup" else {
            throw data.count > DeviceSyncCoding.maximumBytes ? DeviceSyncError.tooLarge : DeviceSyncBackupError.notABackup(DeviceSyncBackupError.isArchive(data))
        }
        guard result.version == 1 else { throw DeviceSyncError.newerVersion }
        let usable = result.values.filter { DeviceSyncPayload.usable(key: $0.key, value: $0.value) }
        guard !usable.isEmpty || result.values.isEmpty else { throw DeviceSyncError.newerVersion }
        result.skipped = result.values.count - usable.count
        result.values = usable
        result.deviceValues = result.deviceValues?.filter { DeviceSyncPreferences.deviceKeys.contains($0.key) }
        _ = try DeviceSyncPayload(values: result.values)
        return result
    }
    public func values(for parts: Set<DeviceSyncBackupPart>) -> [String: Data] {
        values.filter { parts.contains(DeviceSyncBackupPart(key: $0.key)) }
    }
}

public enum DeviceSyncBackupError: LocalizedError, Equatable {
    /// True for a compressed file, which is what another app's backup looks like.
    case notABackup(Bool)
    static func isArchive(_ data: Data) -> Bool { data.starts(with: [0x1F, 0x8B]) || data.starts(with: [0x50, 0x4B]) }
    public var errorDescription: String? {
        switch self {
        case .notABackup(true): return "This isn't an AniNext backup. A backup from Tachimanga goes in Settings, Storage & performance, Import from Tachimanga."
        case .notABackup(false): return "This isn't an AniNext backup. Choose a file whose name starts with AniNext and ends in .json."
        }
    }
}
