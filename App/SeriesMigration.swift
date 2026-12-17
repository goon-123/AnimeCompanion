import SwiftUI
import AnimeCore

// MARK: Routes

/// Compares a series with a possible replacement source, from any stack.
struct MangaMigrationRoute: Hashable {
    let from: MangaTitleReference
    let to: MangaTitleReference
    static func == (left: Self, right: Self) -> Bool { left.from.id == right.from.id && left.to.id == right.to.id }
    func hash(into hasher: inout Hasher) { hasher.combine(from.id); hasher.combine(to.id) }
}

// MARK: Loading replacements

/// Chapter lists of possible replacements, kept for ten minutes so the search,
/// the comparison and the move share one load. Loads are quiet: a source that
/// wants a website check reports it and never opens one by itself.
@MainActor
final class MigrationBookCache {
    static let shared = MigrationBookCache()
    struct Book { let manga: SourceManga; let chapters: [SourceMangaChapter] }
    private var books: [String: (stored: Date, book: Book)] = [:]
    private var running: [String: Task<Book, Error>] = [:]
    private static let lifetime: TimeInterval = 600

    private func key(_ title: MangaTitleReference, _ extensions: MangaExtensionStore) -> String {
        title.id + "|" + extensions.searchRevision(title.source)
    }
    func cached(_ title: MangaTitleReference, extensions: MangaExtensionStore) -> Book? {
        guard let hit = books[key(title, extensions)], Date().timeIntervalSince(hit.stored) < Self.lifetime else { return nil }
        return hit.book
    }
    func load(_ title: MangaTitleReference, extensions: MangaExtensionStore, force: Bool = false) async throws -> Book {
        let key = key(title, extensions)
        if !force, let hit = cached(title, extensions: extensions) { return hit }
        if let task = running[key] { return try await task.value }
        let task = Task { @MainActor in
            let book = try await MangaRuntime.$quietSourceLoad.withValue(true) { try await extensions.book(title) }
            return Book(manga: title.manga.merging(book.manga), chapters: MangaChapterSequence.readingOrder(book.chapters))
        }
        running[key] = task
        defer { running[key] = nil }
        let book = try await task.value
        books[key] = (Date(), book)
        if books.count > 200, let oldest = books.min(by: { $0.value.stored < $1.value.stored })?.key { books[oldest] = nil }
        return book
    }
}

// MARK: Moving a series

/// One series moved to another source: what carried over, and what Undo puts back.
struct SeriesMigrationOutcome: Identifiable {
    let id = UUID()
    let from: MangaTitleReference
    let to: MangaTitleReference
    let result: MangaMigrationResult
    /// MangaBaka entries that now read from the new source.
    var movedLinks: Int { links.count }
    fileprivate let before: MangaMigrationSnapshot
    fileprivate let addedCategories: [String: Set<UUID>]
    fileprivate let links: [(link: MangaSourceLink, consent: Bool)]
}

/// Moves series between sources: reading progress through the reading store,
/// then categories and MangaBaka links. Nothing here runs unless the person
/// confirmed the move, and every move can be undone.
@MainActor
enum SeriesMigrator {
    static func apply(from: MangaTitleReference, to: MangaTitleReference, chapters: [SourceMangaChapter],
                      mode: MangaMigrationMode, preferNew: Bool = true,
                      reading: MangaReadingStore, links: MangaSourceLinkStore) async -> SeriesMigrationOutcome? {
        await reading.load()
        await links.load()
        guard let moved = await reading.migrate(from: from.id, to: to, chapters: chapters, mode: mode, preferNew: preferNew) else { return nil }

        // Categories: the new source joins every category the old one was in.
        let ids = [from.id, to.id]
        let earlier = reading.categories.value.assignments
        reading.categories.merge(ids)
        let later = reading.categories.value.assignments
        var added: [String: Set<UUID>] = [:]
        for id in ids {
            let gained = (later[id] ?? []).subtracting(earlier[id] ?? [])
            if !gained.isEmpty { added[id] = gained }
        }

        // MangaBaka: an entry that read from the old source reads from the new
        // one, keeping automatic progress updates if they were on.
        var relinked: [(link: MangaSourceLink, consent: Bool)] = []
        if mode == .replace, !links.unreadable {
            for link in Array(links.state.links.values) where link.title.id == from.id {
                let consent = UserDefaults.standard.bool(forKey: MangaProgressPolicy.consentKey(for: link))
                guard await links.setSource(to, for: link.library) else { continue }
                relinked.append((link, consent))
                if consent, let updated = links.link(for: link.library) {
                    UserDefaults.standard.set(true, forKey: MangaProgressPolicy.consentKey(for: updated))
                }
            }
        }
        return SeriesMigrationOutcome(from: from, to: to, result: moved.result, before: moved.before,
                                      addedCategories: added, links: relinked)
    }

    /// Puts a move back: records, linked sources, categories and MangaBaka links.
    @discardableResult
    static func undo(_ outcome: SeriesMigrationOutcome, reading: MangaReadingStore, links: MangaSourceLinkStore) async -> Bool {
        guard await reading.restore(outcome.before) else { return false }
        for (id, categories) in outcome.addedCategories {
            for category in categories { reading.categories.set([id], in: category, included: false) }
        }
        for moved in outcome.links {
            guard await links.setSource(moved.link.title, for: moved.link.library) else { continue }
            if moved.consent, let restored = links.link(for: moved.link.library) {
                UserDefaults.standard.set(true, forKey: MangaProgressPolicy.consentKey(for: restored))
            }
        }
        return true
    }

    /// Undoes several moves, newest first, so each one restores what came before it.
    @discardableResult
    static func undo(_ outcomes: [SeriesMigrationOutcome], reading: MangaReadingStore, links: MangaSourceLinkStore) async -> Int {
        var undone = 0
        for outcome in outcomes.reversed() {
            if await undo(outcome, reading: reading, links: links) { undone += 1 }
        }
        return undone
    }
}

// MARK: Source health

/// Why a saved series may need a new source. Only what's on the device, or a
/// check the person ran, counts; a failed load is reported, never acted on.
enum SeriesSourceHealth: Equatable {
    case ok
    case notInstalled
    case disabled
    case removed
    case failed(String)
    case verification
    case empty
    /// No new chapter for this many months, on a series the source lists as ongoing.
    case quiet(months: Int)

    var needsAttention: Bool {
        switch self {
        case .ok, .quiet: return false
        default: return true
        }
    }
    /// A problem that can pass, such as the website being down for a while.
    var mayBeTemporary: Bool {
        switch self {
        case .failed, .verification: return true
        default: return false
        }
    }
    var label: String {
        switch self {
        case .ok: return "Working"
        case .notInstalled: return "Source not installed"
        case .disabled: return "Source turned off"
        case .removed: return "Removed from its extension"
        case .failed: return "Couldn't load"
        case .verification: return "Needs a website check"
        case .empty: return "No chapters listed"
        case .quiet(let months): return "No new chapters in \(months) months"
        }
    }
    var icon: String {
        switch self {
        case .ok: return "checkmark.circle.fill"
        case .notInstalled, .removed: return "puzzlepiece.extension"
        case .disabled: return "pause.circle"
        case .failed: return "exclamationmark.triangle.fill"
        case .verification: return "checkmark.shield"
        case .empty: return "text.book.closed"
        case .quiet: return "clock"
        }
    }
    var tint: Color {
        switch self {
        case .ok: return .green
        case .failed, .verification, .quiet: return .orange
        case .notInstalled, .disabled, .removed, .empty: return .red
        }
    }

    @MainActor
    static func of(_ record: MangaReadingRecord, extensions: MangaExtensionStore, checked: [String: SeriesSourceHealth],
                   now: Date = Date()) -> SeriesSourceHealth {
        guard let package = extensions.installed(record.title.source.extensionID) else { return .notInstalled }
        guard package.enabled else { return .disabled }
        guard package.sources.contains(where: { $0.id == record.title.source.sourceID }) else { return .removed }
        if let result = checked[record.id] { return result }
        if let digest = record.chapterDigest {
            if digest.count == 0 { return .empty }
            // Only a series the source calls ongoing; one on hiatus or finished is expected to be quiet.
            if let latest = digest.latestUpload, record.title.manga.status == 1 {
                let months = Int(now.timeIntervalSince(latest) / (30 * 86_400))
                if months >= 6 { return .quiet(months: months) }
            }
        }
        return .ok
    }
}

/// A small coloured label for a source's health.
struct SourceHealthBadge: View {
    let health: SeriesSourceHealth
    var body: some View {
        Label(health.label, systemImage: health.icon)
            .font(.caption2.weight(.semibold)).lineLimit(1)
            .foregroundStyle(health.tint)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(health.tint.opacity(0.14), in: Capsule())
    }
}
