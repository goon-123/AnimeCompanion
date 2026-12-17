import SwiftUI
import AnimeCore

@MainActor
final class MangaReadingStore: ObservableObject {
    @Published private(set) var state = MangaReadingState()
    @Published private(set) var loading = true
    @Published private(set) var unreadable = false
    @Published var error: String?
    let catalog = SavedCatalog()
    let categories = SavedCategoryStore()
    private let storage: MangaReadingStorage
    private var loadTask: Task<Void, Never>?
    init() {
        var directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangaReading", isDirectory: true)
        #if DEBUG
        if MangaReaderPreview.active {
            let args = ProcessInfo.processInfo.arguments
            let index = args.firstIndex(of: "--ui-webtoon-session").map { $0 + 1 }
            let proposed = index.flatMap { $0 < args.count ? args[$0] : nil } ?? "default"
            let session = proposed.range(of: "^[a-zA-Z0-9-]{1,80}$", options: .regularExpression) != nil ? proposed : "default"
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("WebtoonPreview-\(session)", isDirectory: true)
        }
        #endif
        storage = MangaReadingStorage(directory: directory)
    }
    func load() async {
        guard loading else { return }
        if let loadTask { await loadTask.value; return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { loading = false; loadTask = nil }
            do { state = try await storage.load() }
            catch { unreadable = true; self.error = "Saved reading data could not be opened. Your existing data has been kept." }
        }
        loadTask = task; await task.value
    }
    func record(_ id: String) -> MangaReadingRecord? { state.record(id) }
    /// Saves or unsaves a title. With `linkingTo`, it joins that saved series as another source.
    /// `confirmed` means the person already answered the duplicate prompt for it.
    func save(_ title: MangaTitleReference, saved: Bool, chapters: [SourceMangaChapter] = [],
              linkingTo existing: String? = nil, confirmed: Bool = false) async {
        let isNew = saved && record(title.id)?.saved != true
        if isNew && existing == nil && !confirmed { catalog.saved(title.id) }
        await change { state in
            state.save(title, saved: saved)
            if !chapters.isEmpty { state.setChapters(chapters, for: title.id) }
            if saved, let existing { _ = state.link([existing, title.id]) }
        }
    }
    /// Saves `title`, unless it looks like a series already in Saved: then it
    /// returns the matches so the person can link it, keep both or cancel.
    /// `cover` is the fingerprint of the cover just shown, when it's on the device.
    func saveOrAsk(_ title: MangaTitleReference, chapters: [SourceMangaChapter], cover: UInt64? = nil,
                   showMature: Bool) async -> DuplicateSaveRequest? {
        let found = Array(duplicates(of: title, cover: cover, showMature: showMature).prefix(6))
        guard found.isEmpty else {
            return DuplicateSaveRequest(title: title, chapters: chapters, matches: found.map(\.entry),
                                        details: Dictionary(found.map { ($0.entry.id, $0.match) }, uniquingKeysWith: { first, _ in first }))
        }
        await save(title, saved: true, chapters: chapters)
        return nil
    }
    /// Unsaves every source of the series `id` belongs to. Progress and links are kept.
    func unsaveSeries(_ id: String) async {
        let titles = linkedSources(of: id).filter(\.saved).map(\.title)
        guard !titles.isEmpty else { return }
        await change { state in for title in titles { state.save(title, saved: false) } }
    }
    func metadata(_ title: MangaTitleReference, chapters: [SourceMangaChapter]) async {
        guard state.record(title.id) != nil else { return }
        await change { state in
            state.updateMetadata(title)
            state.setChapters(chapters, for: title.id)
        }
    }

    // MARK: Linked sources

    func group(containing id: String) -> MangaSeriesGroup? { state.group(containing: id) }
    /// Every source linked with `id`, its preferred source first; just `id` when it isn't linked.
    func linkedSources(of id: String) -> [MangaReadingRecord] {
        guard let group = state.group(containing: id) else { return record(id).map { [$0] } ?? [] }
        let members = group.members.compactMap { state.record($0) }
        return members.filter { $0.id == group.preferred } + members.filter { $0.id != group.preferred }
    }
    /// The title a series opens with: the preferred source when `id` is linked.
    func preferredTitle(for id: String) -> MangaTitleReference? { state.preferredRecord(for: id)?.title }
    func libraryEntries(showMature: Bool) -> [MangaLibraryEntry] {
        state.libraryEntries { showMature || !$0.title.source.adult }
    }
    /// Saved series that look like `title`, for the person to confirm. Empty when
    /// it's already saved or linked, so saving it again never asks twice.
    /// Titles, authors, catalog entries and covers count; a cover alone is only a possible match.
    func duplicates(of title: MangaTitleReference, cover: UInt64? = nil, showMature: Bool) -> [(entry: MangaLibraryEntry, match: SeriesMatch)] {
        guard !loading, !unreadable, record(title.id)?.saved != true, state.group(containing: title.id) == nil else { return [] }
        return catalog.matches(for: title, cover: cover, among: libraryEntries(showMature: showMature))
    }
    /// Linked sources whose chapter numbers line up with `id`'s, so progress applies to them too.
    func sourcesSharingProgress(with id: String) -> [String] {
        guard let group = state.group(containing: id), group.syncsProgress, let source = record(id) else { return [] }
        return group.members.filter { member in
            member != id && record(member).map { MangaChapterNumbering.compatible(source, $0) } == true
        }
    }
    /// Keeps the first record of each linked series, so lists show a series once.
    func onePerSeries(_ records: [MangaReadingRecord]) -> [MangaReadingRecord] {
        var seen = Set<String>()
        return records.filter { record in seen.insert(state.group(containing: record.id)?.id ?? record.id).inserted }
    }
    @discardableResult
    func link(_ ids: [String], preferred: String? = nil) async -> Bool {
        await change { state in _ = state.link(ids, preferred: preferred) }
    }
    func unlink(_ id: String) async { await change { $0.unlink(id) } }
    func setPreferred(_ id: String) async { await change { $0.setPreferred(id) } }
    func setSyncsProgress(_ on: Bool, group: String) async { await change { $0.setSyncsProgress(on, group: group) } }
    func progress(_ title: MangaTitleReference, positions: [MangaReadingPosition]) async -> Bool {
        await change { state in
            for position in positions { state.record(title, position: position) }
        }
    }
    func mark(_ title: MangaTitleReference, chapter: SourceMangaChapter, read: Bool) async {
        await change { $0.mark(title, chapter: chapter, read: read) }
    }
    func mark(_ title: MangaTitleReference, chapters: [SourceMangaChapter], read: Bool) async {
        guard !loading, !unreadable else { return }
        let existing = Set((record(title.id)?.positions ?? []).map(\.chapterURL))
        let selected = Set(chapters.map(\.url).filter { !$0.isEmpty })
        guard existing.union(selected).count <= 10000 else {
            error = "This selection contains too many chapter records. Mark a smaller group instead."; return
        }
        await change { $0.mark(title, chapters: chapters, read: read) }
    }
    func bookmark(_ title: MangaTitleReference, chapterURL: String, on: Bool) async {
        await change { state in
            if !state.records.contains(where: { $0.id == title.id }) {
                guard on else { return }
                state.records.append(MangaReadingRecord(title: title))
            }
            guard let index = state.records.firstIndex(where: { $0.id == title.id }) else { return }
            var marks = state.records[index].bookmarks ?? []
            if on { marks.insert(chapterURL) } else { marks.remove(chapterURL) }
            state.records[index].bookmarks = marks.isEmpty ? nil : marks
        }
    }
    /// Merges a backup into reading data. Returns what changed and each touched record's
    /// previous value (`nil` for a new one) so the import can be undone right away.
    func importLibrary(_ plan: LibraryImportPlan, options: LibraryImportOptions) async -> LibraryImportUndo? {
        guard !loading, !unreadable else { return nil }
        let outcome = LibraryImportOutcome()
        let saved = await change { state in
            let before = Dictionary(state.records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let groups = state.groups
            let result = plan.apply(options, to: &state)
            var previous: [String: MangaReadingRecord?] = [:]
            for id in result.imported { previous.updateValue(before[id], forKey: id) }
            outcome.set(result, previous, groups)
        }
        guard saved else { return nil }
        let (result, previous, groups) = outcome.value
        return LibraryImportUndo(result: result, previous: previous, groups: groups)
    }
    func undoImport(_ undo: LibraryImportUndo) async -> Bool {
        let previous = undo.previous
        let groups = undo.groups, relinks = !undo.result.sourceLinks.isEmpty
        return await change { state in
            for (id, old) in previous {
                if let old, let index = state.records.firstIndex(where: { $0.id == id }) { state.records[index] = old }
                else if old == nil { state.records.removeAll { $0.id == id } }
            }
            if relinks { state.groups = groups }
        }
    }
    /// Moves a series from source `old` to `title`. Returns what carried over and
    /// the records and links as they were, to undo it; nil when nothing changed.
    func migrate(from old: String, to title: MangaTitleReference, chapters: [SourceMangaChapter],
                 mode: MangaMigrationMode, preferNew: Bool) async -> (result: MangaMigrationResult, before: MangaMigrationSnapshot)? {
        guard !loading, !unreadable else { return nil }
        let outcome = MangaMigrationOutcome()
        let saved = await change { state in
            let previous: [String: MangaReadingRecord?] = [old: state.record(old), title.id: state.record(title.id)]
            let groups = state.groups
            guard let result = state.migrate(from: old, to: title, chapters: chapters, mode: mode, preferNew: preferNew) else { return }
            outcome.set(result, MangaMigrationSnapshot(records: previous, groups: groups))
        }
        guard saved, let value = outcome.value else { return nil }
        return value
    }
    /// Puts the records and linked sources a migration changed back as they were.
    func restore(_ snapshot: MangaMigrationSnapshot) async -> Bool {
        await change { state in
            for (id, old) in snapshot.records {
                if let old {
                    if let index = state.records.firstIndex(where: { $0.id == id }) { state.records[index] = old }
                    else { state.records.append(old) }
                } else {
                    state.records.removeAll { $0.id == id }
                }
            }
            state.groups = snapshot.groups
            state.normalizeGroups()
        }
    }
    func visit(_ source: MangaSourceReference) async { await change { $0.visitSource(source.id) } }
    func pin(_ source: MangaSourceReference) async {
        await change { value in
            if value.pinnedSources.contains(source.id) { value.pinnedSources.remove(source.id) }
            else { value.pinnedSources.insert(source.id) }
        }
    }
    func preferences(_ preferences: WebtoonPreferences) async { await change { $0.preferences = preferences } }
    func clearHistory() async { await change { $0.clearHistory() } }
    func removeFromHistory(_ id: String) async { await change { $0.removeFromHistory(id) } }
    func applyDeviceSync(expected: [String: Data], desired: [String: Data]) async throws {
        guard !loading, !unreadable else { throw MangaReadingStorageError.unreadable }
        let value = try await storage.update { state in
            // The actor reads its latest state, including reader saves that
            // arrived while the external file provider was downloading.
            let current = try DeviceSyncPayload.readingValues(state)
            let payload = try DeviceSyncPayload(values: DeviceSyncPayload.patch(current: current,
                expected: expected.filter { Self.isReadingKey($0.key) }, desired: desired.filter { Self.isReadingKey($0.key) }))
            let previous = Dictionary(state.records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let revision = state.revision
            state = payload.reading
            state.revision = revision
            for index in state.records.indices {
                let old = previous[state.records[index].id]
                state.records[index].chapterURLs = old?.chapterURLs
                state.records[index].chapterNumbers = old?.chapterNumbers
                state.records[index].chapterDigest = old?.chapterDigest
                state.records[index].savedAt = old?.savedAt
                state.records[index].bookmarks = old?.bookmarks
            }
        }
        if value.revision >= state.revision { state = value }
    }
    nonisolated private static func isReadingKey(_ key: String) -> Bool { key.hasPrefix("reader.") || key.hasPrefix("book.") }
    @discardableResult
    private func change(_ mutation: @escaping @Sendable (inout MangaReadingState) -> Void) async -> Bool {
        guard !unreadable else { return false }
        do {
            let value = try await storage.update(mutation)
            if value.revision >= state.revision { state = value }
            return true
        } catch {
            self.error = "Your reading changes could not be saved. Try again."
            return false
        }
    }
}

struct LibraryImportUndo: Sendable {
    var result: LibraryImportResult
    let previous: [String: MangaReadingRecord?]
    /// Linked series before the import, restored when it linked duplicates.
    var groups: [MangaSeriesGroup]? = nil
    var categories: SavedCategories?
    var links: [MangaSourceLinkTarget] = []
}

/// Carries the import's result out of the storage actor's update.
private final class LibraryImportOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = (LibraryImportResult(), [String: MangaReadingRecord?](), [MangaSeriesGroup]?.none)
    func set(_ result: LibraryImportResult, _ previous: [String: MangaReadingRecord?], _ groups: [MangaSeriesGroup]?) {
        lock.lock(); stored = (result, previous, groups); lock.unlock()
    }
    var value: (LibraryImportResult, [String: MangaReadingRecord?], [MangaSeriesGroup]?) { lock.lock(); defer { lock.unlock() }; return stored }
}

/// The reading records and linked sources as they were before a migration.
struct MangaMigrationSnapshot: Sendable {
    /// Each record the migration touched; nil for one it created.
    let records: [String: MangaReadingRecord?]
    let groups: [MangaSeriesGroup]?
}

/// Carries a migration's result out of the storage actor's update.
private final class MangaMigrationOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: (result: MangaMigrationResult, before: MangaMigrationSnapshot)?
    func set(_ result: MangaMigrationResult, _ before: MangaMigrationSnapshot) { lock.lock(); stored = (result, before); lock.unlock() }
    var value: (result: MangaMigrationResult, before: MangaMigrationSnapshot)? { lock.lock(); defer { lock.unlock() }; return stored }
}

enum MangaStyle {
    static var accent: Color { Theme.accent }
    static var surface: Color { Theme.surface }
}
