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
    func save(_ title: MangaTitleReference, saved: Bool, chapters: [SourceMangaChapter] = []) async {
        let isNew = saved && record(title.id)?.saved != true
        if isNew { catalog.saved(title.id) }
        await change { state in
            state.save(title, saved: saved)
            if !chapters.isEmpty, let index = state.records.firstIndex(where: { $0.id == title.id }) {
                state.records[index].chapterURLs = chapters.map(\.url)
            }
        }
    }
    func metadata(_ title: MangaTitleReference, chapters: [SourceMangaChapter]) async {
        guard state.record(title.id) != nil else { return }
        await change { state in
            state.updateMetadata(title)
            if let index = state.records.firstIndex(where: { $0.id == title.id }) {
                state.records[index].chapterURLs = chapters.map(\.url)
            }
        }
    }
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
            let result = plan.apply(options, to: &state)
            var previous: [String: MangaReadingRecord?] = [:]
            for id in result.imported { previous.updateValue(before[id], forKey: id) }
            outcome.set(result, previous)
        }
        guard saved else { return nil }
        let (result, previous) = outcome.value
        return LibraryImportUndo(result: result, previous: previous)
    }
    func undoImport(_ undo: LibraryImportUndo) async -> Bool {
        let previous = undo.previous
        return await change { state in
            for (id, old) in previous {
                if let old, let index = state.records.firstIndex(where: { $0.id == id }) { state.records[index] = old }
                else if old == nil { state.records.removeAll { $0.id == id } }
            }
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
    var categories: SavedCategories?
    var links: [MangaSourceLinkTarget] = []
}

/// Carries the import's result out of the storage actor's update.
private final class LibraryImportOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = (LibraryImportResult(), [String: MangaReadingRecord?]())
    func set(_ result: LibraryImportResult, _ previous: [String: MangaReadingRecord?]) { lock.lock(); stored = (result, previous); lock.unlock() }
    var value: (LibraryImportResult, [String: MangaReadingRecord?]) { lock.lock(); defer { lock.unlock() }; return stored }
}

enum MangaStyle {
    static var accent: Color { Theme.accent }
    static var surface: Color { Theme.surface }
}
