#if DEBUG
import Foundation
import AnimeCore

/// Owned fixtures for MangaBaka tracking tests (`--ui-tracking-preview`, with
/// `--ui-customization-preview` and `--ui-webtoon-preview`). Three Glass House
/// titles are saved and linked: one Reading and one Completed in the preview
/// reading list, and one linked but not in it. Adding goes to an in-memory
/// list for this launch only. Never calls MangaBaka.
enum MangaTrackingPreview {
    static var active: Bool { ProcessInfo.processInfo.arguments.contains("--ui-tracking-preview") }
    static let accountID = "owned-reader"
    /// Series 76 is linked but left out of the reading list.
    static let notInList = 76
    static let linked: [(title: Int, series: Int)] = [(0, 73), (1, 75), (2, notInList)]

    @MainActor static func title(_ index: Int) -> MangaTitleReference {
        let source = MangaSourceReference(installation: MangaReaderPreview.extensionState.installations[0],
                                          source: MangaReaderPreview.runtimeSource)
        return MangaTitleReference(source: source, manga: MangaReaderPreview.titles[index])
    }

    /// Saves and links the fixtures once per preview session.
    @MainActor static func seed(reading: MangaReadingStore, links: MangaSourceLinkStore) async {
        guard active, MangaReaderPreview.active else { return }
        await reading.load(); await links.load()
        for (index, series) in linked {
            let reference = Self.title(index)
            if reading.record(reference.id)?.saved != true {
                await reading.save(reference, saved: true, chapters: MangaReaderPreview.book(reference.manga).chapters, confirmed: true)
            }
            let target = MangaSourceLinkTarget(accountID: accountID, seriesID: series,
                                               title: LibraryCustomizationPreview.series(series)["title"] as? String ?? reference.manga.title,
                                               searchTitles: [reference.manga.title])
            if links.link(for: target) == nil { await links.setSource(reference, for: target) }
        }
        await DesignTourPreview.seed(reading: reading)
    }

    /// The entries added to the preview list in this launch.
    static let added = AddedEntries()
    final class AddedEntries: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Int: [String: Any]] = [:]
        func add(_ id: Int, body: Data?) {
            let fields = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            lock.lock(); defer { lock.unlock() }
            values[id] = ["series_id": id, "series": LibraryCustomizationPreview.series(id),
                          "state": fields["state"] as? String ?? "plan_to_read",
                          "progress_chapter": fields["progress_chapter"] ?? NSNull()]
        }
        func entry(_ id: Int) -> [String: Any]? { lock.lock(); defer { lock.unlock() }; return values[id] }
        var all: [[String: Any]] { lock.lock(); defer { lock.unlock() }; return values.keys.sorted().compactMap { values[$0] } }
    }
}
#endif
