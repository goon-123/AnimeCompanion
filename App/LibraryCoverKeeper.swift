import SwiftUI
import AnimeCore

/// Keeps every cover in the person's AniList and MangaBaka libraries, and of
/// their saved series, on the device, not only the ones already scrolled past.
/// Covers already kept cost nothing; new ones download a few at a time, and
/// only off cellular and Low Data Mode. Once a week, on the same networks,
/// kept library covers are checked for a new picture: an unchanged cover costs
/// a short reply, and a cover that cannot be checked keeps its picture.
struct LibraryCoverKeeper: ViewModifier {
    @ObservedObject var anime: AppStore
    @ObservedObject var reading: MangaBakaStore
    @ObservedObject var saved: MangaReadingStore
    let extensions: MangaExtensionStore
    let enabled: Bool
    /// Saved source covers load through their extension; a launch keeps at most
    /// this many, so a large library catches up over a few launches.
    private static let savedPerLaunch = 60

    private var urls: [URL] {
        var seen = Set<URL>(), result: [URL] = []
        let animeCovers = anime.isSignedIn ? anime.entries.compactMap { $0.media?.coverURL } : []
        let readingCovers = reading.connected ? reading.library.compactMap { $0.series?.coverURL } : []
        for url in animeCovers + readingCovers where seen.insert(url).inserted { result.append(url) }
        return result
    }

    /// Saved series whose source is installed, grouped by source so each
    /// extension is started once.
    private var savedTitles: [MangaTitleReference] {
        guard !saved.loading else { return [] }
        return saved.state.records.filter { $0.saved && extensions.canRead($0.title) && !$0.title.manga.thumbnailURL.isEmpty }
            .map(\.title).sorted { $0.source.id == $1.source.id ? $0.id < $1.id : $0.source.id < $1.source.id }
    }

    func body(content: Content) -> some View {
        content.task(id: enabled ? urls : []) {
            let wanted = enabled ? urls : []
            guard !wanted.isEmpty else { return }
            // Let the first screen finish loading before background downloads.
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, await LibraryNetwork.unmetered() else { return }
            await ArtworkPipeline.shared.keep(wanted)
            guard !Task.isCancelled else { return }
            let changed = await ArtworkPipeline.shared.revalidate(wanted, olderThan: 7 * 86_400)
            ArtworkRevisions.shared.changed(changed)
        }
        .task(id: enabled ? savedTitles.map(\.id) : []) {
            let titles = enabled ? savedTitles : []
            guard !titles.isEmpty else { return }
            // After the library covers, and only while the app is otherwise quiet.
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled, await LibraryNetwork.unmetered() else { return }
            await Self.keepSaved(titles, extensions: extensions)
        }
    }

    /// Two covers at a time, quietly: a source that needs website verification
    /// or is offline is skipped and tried on a later launch.
    private static func keepSaved(_ titles: [MangaTitleReference], extensions: MangaExtensionStore) async {
        var missing: [(MangaTitleReference, SourceCoverStore, SourceMangaImage)] = []
        for title in titles {
            guard !Task.isCancelled, missing.count < savedPerLaunch else { break }
            let address = title.coverAddress
            guard !address.isEmpty else { continue }
            let cover = SourceCoverStore(source: title.source.id, title: title.manga.url, address: address)
            if await !cover.isKept() { missing.append((title, cover, SourceMangaImage(index: 0, imageURL: address))) }
        }
        var pending = missing[...]
        await withTaskGroup(of: Void.self) { group in
            func next() -> (@Sendable () async -> Void)? {
                guard let (title, cover, image) = pending.popFirst() else { return nil }
                let source = title.source
                return { _ = try? await cover.load(keep: true) {
                    try await MangaRuntime.$quietSourceLoad.withValue(true) { try await extensions.imageData(source, image: image) }
                } }
            }
            for _ in 0..<2 { if let work = next() { group.addTask(operation: work) } }
            while await group.next() != nil {
                guard !Task.isCancelled, let work = next() else { continue }
                group.addTask(operation: work)
            }
        }
    }
}

extension View {
    func keepsLibraryCovers(anime: AppStore, reading: MangaBakaStore, saved: MangaReadingStore, extensions: MangaExtensionStore, enabled: Bool) -> some View {
        modifier(LibraryCoverKeeper(anime: anime, reading: reading, saved: saved, extensions: extensions, enabled: enabled))
    }
}
