import SwiftUI
import Network
import AnimeCore

/// Keeps every cover in the person's AniList and MangaBaka libraries on the
/// device, not only the ones already scrolled past. Covers already kept cost
/// nothing; new ones download a few at a time, and only off cellular and Low
/// Data Mode. Saved source covers are kept as they are shown, because loading
/// them goes through the source's extension.
struct LibraryCoverKeeper: ViewModifier {
    @ObservedObject var anime: AppStore
    @ObservedObject var reading: MangaBakaStore
    let enabled: Bool

    private var urls: [URL] {
        var seen = Set<URL>(), result: [URL] = []
        let animeCovers = anime.isSignedIn ? anime.entries.compactMap { $0.media?.coverURL } : []
        let readingCovers = reading.connected ? reading.library.compactMap { $0.series?.coverURL } : []
        for url in animeCovers + readingCovers where seen.insert(url).inserted { result.append(url) }
        return result
    }

    func body(content: Content) -> some View {
        content.task(id: enabled ? urls : []) {
            let wanted = enabled ? urls : []
            guard !wanted.isEmpty else { return }
            // Let the first screen finish loading before background downloads.
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, await Self.unmeteredNetwork() else { return }
            await ArtworkPipeline.shared.keep(wanted)
        }
    }

    /// True on Wi-Fi or wired networks that are not in Low Data Mode.
    private static func unmeteredNetwork() async -> Bool {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.claim() else { return }
                monitor.cancel()
                continuation.resume(returning: path.status == .satisfied && !path.isExpensive && !path.isConstrained)
            }
            monitor.start(queue: DispatchQueue(label: "com.animecompanion.cover-keeper"))
        }
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

extension View {
    func keepsLibraryCovers(anime: AppStore, reading: MangaBakaStore, enabled: Bool) -> some View {
        modifier(LibraryCoverKeeper(anime: anime, reading: reading, enabled: enabled))
    }
}
