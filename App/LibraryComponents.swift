import SwiftUI
import AnimeCore

/// An anime in a library list. Every row with the same cover width is the
/// same height; the genres sit in a reserved row along the bottom.
struct LibraryAnimeRow: View {
    @Environment(\.showsListStatus) private var showsStatus
    @Environment(\.dynamicTypeSize) private var textSize
    let entry: LibraryEntry
    let anime: Anime
    var dub: LibraryDubProgress? = nil
    var posterWidth: CGFloat = 128

    private var coverWidth: CGFloat { textSize.isAccessibilitySize ? min(posterWidth, 100) : posterWidth }

    var body: some View {
        SeriesListRow(posterWidth: coverWidth) {
            AnimeLink(id: anime.id) {
                SeriesRowContent(title: anime.displayTitle, posterWidth: coverWidth) {
                    AnimePoster(anime: anime, dub: dub, identifierPrefix: "library", cornerRadius: 0)
                        .overlay { SeriesCoverProgress(value: completion) }
                } details: {
                    if showsStatus { AnimeListStatusBadge(entry: entry, identifier: "library-list-status-\(anime.id)") }
                    Text("Watched \(entry.progressValue)/\(anime.episodes.map(String.init) ?? "?")")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    LibraryNextEpisodeLabel(entry: entry, anime: anime)
                }
            }.buttonStyle(.plain).accessibilityIdentifier("library-entry-\(anime.id)")
        } footer: {
            AnimeGenres(anime: anime).accessibilityIdentifier("library-genres-\(anime.id)")
        }
        .modifier(LibraryEntryActions(entry: entry, anime: anime))
    }
    private var completion: Double? {
        guard let total = anime.episodes, total > 0 else { return nil }
        return min(1, Double(entry.progressValue) / Double(total))
    }
}

/// An anime in a library grid: the shared card shell, so every card in the
/// grid is the same size whatever the title's length or the details it has.
struct LibraryAnimeTile: View {
    @Environment(\.showsListStatus) private var showsStatus
    let entry: LibraryEntry
    let anime: Anime
    let dub: LibraryDubProgress?
    var posterWidth: CGFloat = 360
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AnimeLink(id: anime.id) {
                VStack(alignment: .leading, spacing: 0) {
                    SeriesCardCover {
                        AnimePoster(anime: anime, dub: dub, identifierPrefix: "library", cornerRadius: 0, badgeStyle: .tile)
                    }.overlay { SeriesCoverProgress(value: completion) }
                    SeriesCardInfo(title: anime.displayTitle) { detail in
                        HStack(spacing: 4) {
                            if showsStatus { LibraryStatusIcon(entry: entry, identifier: "library-list-status-\(anime.id)") }
                            Text("Watched \(entry.progressValue)/\(anime.episodes.map(String.init) ?? "?")")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).layoutPriority(1)
                            // One line: the countdown follows the count and truncates.
                            if detail == .standard { LibraryNextEpisodeLabel(entry: entry, anime: anime) }
                        }
                        if detail.detailLines > 1 { LibraryNextEpisodeLabel(entry: entry, anime: anime) }
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("library-entry-\(anime.id)")
            SeriesCardChips { AnimeGenres(anime: anime).accessibilityIdentifier("library-genres-\(anime.id)") }
        }
        .seriesCardChrome()
        .frame(maxWidth: posterWidth)
        .frame(maxWidth: .infinity, alignment: .top)
        .modifier(LibraryEntryActions(entry: entry, anime: anime))
    }
    private var completion: Double? {
        guard let total = anime.episodes, total > 0 else { return nil }
        return min(1, Double(entry.progressValue) / Double(total))
    }
}

/// A list status as its coloured symbol, for cards with room for one line.
/// VoiceOver reads the status name.
struct LibraryStatusIcon: View {
    let entry: LibraryEntry
    var identifier: String? = nil
    var body: some View {
        let tone = TrackingStatusTone(entry.status)
        Image(systemName: tone.symbol())
            .font(.caption.weight(.semibold)).foregroundStyle(tone.color)
            .accessibilityLabel(entry.status?.label ?? "In library")
            .accessibilityIdentifier(ifPresent: identifier)
    }
}

struct LibraryNextEpisodeLabel: View {
    let entry: LibraryEntry
    let anime: Anime
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let broadcast = LibraryBroadcastSummary(anime: anime, watched: entry.progressValue, now: context.date)
            let countdown = broadcast.countdown(at: context.date) ?? (anime.isCurrentlyAiring ? "Next airing TBA" : nil)
            Text(LibraryWatchProgress(anime: anime, entry: entry).label + (countdown.map { " · \($0)" } ?? ""))
                .font(.caption.weight(.semibold)).foregroundStyle(broadcast.state.color)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityValue(broadcast.state == .caughtUp ? "Caught up with original broadcast" : broadcast.state == .behind ? "Behind original broadcast" : "Broadcast count unavailable")
                .accessibilityIdentifier("library-next-episode-\(anime.id)")
        }
    }
}

/// Keep artwork unobstructed. The same actions remain available on a long press
/// and through named VoiceOver actions; opening a card never changes progress.
struct LibraryEntryActions: ViewModifier {
    @EnvironmentObject private var store: AppStore
    let entry: LibraryEntry
    let anime: Anime
    @State private var editing = false
    @State private var watching = false
    @State private var error: String?
    private var updating: Bool { store.loadingLibrary || store.savingMedia.contains(anime.id) }
    private var canMarkNext: Bool {
        !updating && store.savedAt != nil && !(anime.episodes.map { $0 > 0 && entry.progressValue >= $0 } ?? false)
    }
    func body(content: Content) -> some View {
        content.contextMenu {
            Button("Watch episode \(PlaybackEpisodeSelection.initial(anime: anime, entry: entry, resumeEpisode: nil))", systemImage: "play.fill") { watching = true }
                .disabled(anime.status == "NOT_YET_RELEASED")
                .accessibilityLabel("Watch episode \(PlaybackEpisodeSelection.initial(anime: anime, entry: entry, resumeEpisode: nil)) of \(anime.displayTitle) in your video player")
                .accessibilityIdentifier("library-watch-\(anime.id)")
            Button("Mark next episode watched", systemImage: "plus") { markNext() }
                .disabled(!canMarkNext)
                .accessibilityLabel("Mark next episode of \(anime.displayTitle) watched").accessibilityIdentifier("library-next-\(anime.id)")
            Button("Edit tracking, rating and notes", systemImage: "pencil") { editing = true }.disabled(updating)
                .accessibilityIdentifier("library-edit-\(anime.id)")
            Menu("Move to list") {
                ForEach(LibraryStatus.allCases) { status in Button(status.label) { update(progress: entry.progressValue, status: status) } }
            }.disabled(updating)
        }
            .accessibilityHint("Touch and hold for playback and tracking actions")
            .accessibilityAction(named: Text("Edit tracking")) { if !updating { editing = true } }
            .accessibilityAction(named: Text("Mark next episode watched")) { markNext() }
            .sheet(isPresented: $editing) {
                TrackingEditorView(anime: anime, entry: store.entry(for: anime.id))
            }
            .sheet(isPresented: $watching) { WatchAnimeView(anime: anime) }
            .alert("Couldn’t update your library", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }
    private func markNext() {
        guard canMarkNext else { return }
        Task { do { try await store.markNextWatched(anime: anime) } catch { self.error = error.localizedDescription } }
    }
    private func update(progress: Int, status: LibraryStatus) {
        Task { do { try await store.save(anime: anime, progress: progress, status: status) } catch { self.error = error.localizedDescription } }
    }
}

struct LibraryGuestView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var showSettings: Bool
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "books.vertical").font(.system(size: 46))
            Text("Your anime, together").font(.title2.bold())
            Text("Connect AniList to see your lists and update episode progress.").multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button {
                if AppConfiguration.clientID == nil { showSettings = true } else { Task { await store.connect() } }
            } label: {
                if store.connecting { ProgressView() } else { Text("Connect AniList").frame(maxWidth: .infinity) }
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(store.connecting).tint(Theme.accent).foregroundStyle(Theme.background)
            if let error = store.accountError { NoticeView(message: error) }
            Text("Browsing and news work without an account.").font(.caption).foregroundStyle(.secondary)
        }.padding(28).frame(maxWidth: 480).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

