import SwiftUI
import UIKit
import Network
import AnimeCore

/// Pull to refresh in the library tabs and Saved series.
///
/// The tab's own list reloads while the pull spinner shows. Then its linked
/// and saved reading sources are checked for new chapters, and its kept covers
/// for new pictures. That check carries on after the pull ends, shown by a
/// small status capsule, so the list stays usable and in place, and it ends
/// with a short summary such as "3 new chapters in 2 series".
@MainActor
final class LibraryRefreshCenter: ObservableObject {
    static let shared = LibraryRefreshCenter()

    enum Phase: Equatable {
        case idle
        /// `total` is the number of sources; zero when only covers are checked.
        case checking(done: Int, total: Int)
        case finished(String, success: Bool)
    }
    @Published private(set) var phase = Phase.idle
    /// Counts finished refreshes, for a light haptic.
    @Published private(set) var completions = 0
    private var work: Task<Void, Never>?
    private var dismissal: Task<Void, Never>?

    /// A source checked within this many seconds is not asked again.
    static let sourceAge: TimeInterval = 5 * 60
    /// A kept cover confirmed within this many seconds is not asked again.
    static let coverAge: TimeInterval = 3 * 86_400

    /// Check `titles`' chapters and `covers` after a tab's list reloaded.
    /// `listSummary` says what the reload itself found, such as new episodes.
    func check(sources titles: [MangaTitleReference], covers: [URL], listSummary: String? = nil, listFailed: Bool = false,
               extensions: MangaExtensionStore, reading: MangaReadingStore) {
        work?.cancel(); dismissal?.cancel()
        let now = Date()
        var seen = Set<String>()
        let due = titles.filter { title in
            guard extensions.canRead(title), seen.insert(title.id).inserted else { return false }
            guard let checked = reading.record(title.id)?.chapterDigest?.checkedAt else { return true }
            return now.timeIntervalSince(checked) > Self.sourceAge
        }
        var unique = Set<URL>()
        let covers = covers.filter { unique.insert($0).inserted }
        phase = .checking(done: 0, total: due.count)
        work = Task { [weak self] in
            async let changed = Self.checkCovers(covers)
            let sources = await self?.checkSources(due, extensions: extensions, reading: reading) ?? SourceResult()
            let updated = await changed
            guard !Task.isCancelled, let self else { return }
            ArtworkRevisions.shared.changed(updated)
            self.finish(Self.summary(list: listSummary, listFailed: listFailed, sources: sources),
                        success: !listFailed && sources.failed == 0)
        }
    }

    struct SourceResult: Equatable {
        var checked = 0
        var failed = 0
        var verification = 0
        /// New chapters per series: linked sources that gained the same chapter count once.
        var newChapters: [String: Int] = [:]
    }

    private func checkSources(_ titles: [MangaTitleReference], extensions: MangaExtensionStore, reading: MangaReadingStore) async -> SourceResult {
        var result = SourceResult()
        guard !titles.isEmpty else { return result }
        // Only lists loaded before count: a first load is not "new".
        let before = Dictionary(titles.compactMap { title in reading.record(title.id)?.chapterURLs.map { (title.id, Set($0)) } },
                                uniquingKeysWith: { first, _ in first })
        var done = 0
        await withTaskGroup(of: (MangaTitleReference, Error?).self) { group in
            var queue = titles.makeIterator()
            for _ in 0..<3 {
                guard let title = queue.next() else { break }
                group.addTask { await Self.load(title, extensions: extensions, reading: reading) }
            }
            while let (title, error) = await group.next() {
                done += 1
                // A newer pull replaced this one; leave the status to it.
                if !Task.isCancelled { phase = .checking(done: done, total: titles.count) }
                if let error {
                    if !(error is CancellationError) {
                        result.failed += 1
                        if MangaExtensionError.needsWebsiteVerification(error) { result.verification += 1 }
                    }
                } else {
                    result.checked += 1
                    if let old = before[title.id], let now = reading.record(title.id)?.chapterURLs {
                        let added = Set(now).subtracting(old).count
                        let series = reading.group(containing: title.id)?.id ?? title.id
                        if added > 0 { result.newChapters[series] = max(result.newChapters[series] ?? 0, added) }
                    }
                }
                guard !Task.isCancelled, let next = queue.next() else { continue }
                group.addTask { await Self.load(next, extensions: extensions, reading: reading) }
            }
        }
        return result
    }

    /// Quietly: a source that needs website verification is reported, never opened.
    private static func load(_ title: MangaTitleReference, extensions: MangaExtensionStore, reading: MangaReadingStore) async -> (MangaTitleReference, Error?) {
        do {
            try await MangaRuntime.$quietSourceLoad.withValue(true) {
                try await LinkedSourcesLoader.fetch(title, extensions: extensions, reading: reading)
            }
            return (title, nil)
        } catch { return (title, error) }
    }

    private static func checkCovers(_ urls: [URL]) async -> [URL] {
        guard !urls.isEmpty, await LibraryNetwork.allowsCoverChecks() else { return [] }
        return await ArtworkPipeline.shared.revalidate(urls, olderThan: coverAge)
    }

    private func finish(_ text: String, success: Bool) {
        phase = .finished(text, success: success)
        completions += 1
        UIAccessibility.post(notification: .announcement, argument: text)
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, case .finished = self.phase else { return }
            self.phase = .idle
        }
    }

    static func summary(list: String?, listFailed: Bool, sources: SourceResult) -> String {
        var parts: [String] = []
        if listFailed { parts.append("Couldn't refresh the list") }
        else if let list { parts.append(list) }
        let chapters = sources.newChapters.values.reduce(0, +), series = sources.newChapters.count
        if chapters > 0 {
            parts.append(chapters == 1 ? "1 new chapter" : "\(chapters) new chapters"
                         + (series > 1 ? " in \(series) series" : ""))
        } else if sources.checked > 0, list == nil {
            parts.append("No new chapters")
        }
        if sources.verification > 0 {
            parts.append(sources.verification == 1 ? "1 source needs website verification" : "\(sources.verification) sources need website verification")
        }
        let unreachable = sources.failed - sources.verification
        if unreachable > 0 { parts.append(unreachable == 1 ? "1 source couldn't be checked" : "\(unreachable) sources couldn't be checked") }
        return parts.isEmpty ? "Library is up to date" : parts.joined(separator: " · ")
    }

    /// New episodes the list reload found: aired episodes that grew, per anime.
    static func newEpisodes(before: [LibraryEntry], after: [LibraryEntry]) -> String? {
        func aired(_ entries: [LibraryEntry]) -> [Int: Int] {
            Dictionary(entries.compactMap { entry in
                guard let media = entry.media else { return nil }
                let count = media.nextAiringEpisode.map { $0.episode - 1 } ?? media.episodes
                return count.map { (media.id, $0) }
            }, uniquingKeysWith: { first, _ in first })
        }
        let old = aired(before)
        let added = aired(after).reduce(0) { total, item in total + max(0, item.value - (old[item.key] ?? item.value)) }
        guard added > 0 else { return nil }
        return added == 1 ? "1 new episode" : "\(added) new episodes"
    }

    /// The reading sources behind MangaBaka entries: each linked source, with
    /// the other sources linked with it.
    static func sources(for series: [MangaBakaSeries], account: MangaBakaStore, links: MangaSourceLinkStore,
                        reading: MangaReadingStore) -> [MangaTitleReference] {
        series.compactMap { account.sourceLinkTarget(for: $0).flatMap { links.link(for: $0)?.title } }.flatMap { title in
            let linked = reading.linkedSources(of: title.id).map(\.title)
            return linked.isEmpty ? [title] : linked
        }
    }
}

/// The pull's status: a progress capsule while sources are checked, then the summary.
struct LibraryRefreshStatus: View {
    @ObservedObject private var center = LibraryRefreshCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            if center.phase != .idle {
                capsule.transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.15), value: center.phase)
        .sensoryFeedback(.success, trigger: center.completions)
        .allowsHitTesting(false)
    }
    private var capsule: some View {
        HStack(spacing: 8) {
            switch center.phase {
            case .checking(let done, let total):
                ProgressView().controlSize(.small)
                Text(total > 0 ? "Checking sources · \(done) of \(total)" : "Refreshing…").monospacedDigit()
            case .finished(let text, let success):
                Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(success ? Color.mint : Color.orange)
                Text(text)
            case .idle:
                EmptyView()
            }
        }
        .font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.border, lineWidth: 1) }
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library-refresh-status")
    }
}

extension View {
    /// Shows the library refresh status over the bottom of a library screen.
    func libraryRefreshStatus() -> some View {
        overlay(alignment: .bottom) { LibraryRefreshStatus().padding(.bottom, 10) }
    }
}

/// The current network, for background and refresh work that should respect Low Data Mode.
enum LibraryNetwork {
    /// Wi-Fi or wired, not in Low Data Mode.
    static func unmetered() async -> Bool { await current { $0.status == .satisfied && !$0.isExpensive && !$0.isConstrained } }
    /// Any connection outside Low Data Mode. A refresh the person asked for may use cellular.
    static func allowsCoverChecks() async -> Bool { await current { $0.status == .satisfied && !$0.isConstrained } }

    private static func current(_ test: @escaping @Sendable (NWPath) -> Bool) async -> Bool {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let once = NetworkOnce()
            monitor.pathUpdateHandler = { path in
                guard once.claim() else { return }
                monitor.cancel()
                continuation.resume(returning: test(path))
            }
            monitor.start(queue: DispatchQueue(label: "com.animecompanion.library-network"))
        }
    }
}

private final class NetworkOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}
