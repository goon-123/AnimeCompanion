import SwiftUI
import AnimeCore

/// Continue watching: the episode to play next for each show, most recent first.
struct HomeWatchingWidget: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let limit: Int
    @State private var watching: Anime?
    private var shows: [ContinueWatchingItem] {
        Array(ContinueWatchingItem.items(entries: anime.watching, playback: playback.progress).prefix(limit))
    }
    var body: some View {
        let shows = self.shows
        VStack(alignment: .leading, spacing: 10) {
            HomeWidgetHeader(title: HomeSection.watching.title) {
                HomeMoreButton(label: "Continue watching, see all") { navigation.open(.library) }
            }
            if shows.isEmpty {
                if anime.restoring || anime.loadingLibrary { HomeRowPlaceholder(height: visuals.value(136, 180)) }
                else { HomeWidgetEmpty(symbol: "play.rectangle", title: "Your watching list starts here.", detail: "Add an anime from Explore, or connect AniList.") }
            } else if textSize.isAccessibilitySize {
                // Large text needs the whole width, whatever style is chosen.
                list(shows)
            } else {
                switch style {
                case .featured:
                    if let first = shows.first { HomeWatchingHero(item: first) { play(first) } }
                    if shows.count > 1 { shelf(Array(shows.dropFirst())) }
                case .carousel: shelf(shows)
                case .grid:
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: visuals.pageWidth >= 640 ? 4 : 2), spacing: 14) {
                        ForEach(shows) { item in HomeEpisodeTile(item: item) { play(item) } }
                    }
                case .list: list(shows)
                }
            }
        }.animation(AppMotion.content(reduceMotion), value: shows.map(\.id))
            .sheet(item: $watching) { WatchAnimeView(anime: $0) }
    }
    private func play(_ item: ContinueWatchingItem) { watching = item.entry.media }
    private func shelf(_ shows: [ContinueWatchingItem]) -> some View {
        HomeShelf {
            ForEach(shows) { item in HomeEpisodeTile(item: item, width: visuals.episode(layout)) { play(item) } }
        }
    }
    private func list(_ shows: [ContinueWatchingItem]) -> some View {
        HomeRowPanel(items: shows) { item in HomeEpisodeRow(item: item) { play(item) } }
    }
}

/// What a card says about an episode, in one place so every style agrees.
private struct EpisodeSummary {
    let anime: Anime
    let item: ContinueWatchingItem
    init?(_ item: ContinueWatchingItem) { guard let anime = item.entry.media else { return nil }; self.anime = anime; self.item = item }
    var isMovie: Bool { anime.format == "MOVIE" }
    var episode: String { isMovie ? "Movie" : "Ep \(item.episode)" + (anime.episodes.map { " of \($0)" } ?? "") }
    var timeLeft: String? { item.resume.flatMap(HomeCountdown.remaining) }
    /// Inside the episode once it was started, else through the show.
    var progress: Double? {
        if let resume = item.resume, let duration = resume.duration, duration > 0 { return resume.position / duration }
        guard let total = anime.episodes, total > 0, item.entry.progressValue > 0 else { return nil }
        return Double(item.entry.progressValue) / Double(total)
    }
    var detail: String { [episode, timeLeft].compactMap { $0 }.joined(separator: " · ") }
    var action: String { isMovie ? "Watch \(anime.displayTitle)" : "Continue \(anime.displayTitle), episode \(item.episode)" }
    var canPlay: Bool { anime.status != "NOT_YET_RELEASED" }
}

/// The episode's own title and still. What was found is kept for the session,
/// so a card that scrolls back, or moves in the order, doesn't blink.
@MainActor private enum EpisodeDetailsMemory { static var known: [String: AnimeEpisodeMetadata] = [:] }
private struct EpisodeDetailsReader<Content: View>: View {
    @EnvironmentObject private var store: AppStore
    let anime: Anime
    let episode: Int
    @ViewBuilder let content: (AnimeEpisodeMetadata?) -> Content
    @State private var loaded: (key: String, details: AnimeEpisodeMetadata)?
    private var key: String { "\(anime.id):\(episode)" }
    var body: some View {
        content(loaded?.key == key ? loaded?.details : EpisodeDetailsMemory.known[key]).task(id: key) { await load() }
    }
    private func load() async {
        let key = self.key
        guard EpisodeDetailsMemory.known[key]?.imageURL == nil, episode > 0, !AnimePremiere.defersEpisodes(for: anime) else { return }
        let page = (episode - 1) / 100 + 1
        if let saved = await store.episodeMetadata.cached(for: anime, page: page), !Task.isCancelled {
            show(saved.episodes.first { $0.number == episode }, key)
            if EpisodeDetailsMemory.known[key]?.imageURL != nil { return }
        }
        if let fresh = try? await store.episodeMetadata.page(for: anime, page: page), !Task.isCancelled {
            show(fresh.episodes.first { $0.number == episode }, key)
        }
    }
    private func show(_ details: AnimeEpisodeMetadata?, _ key: String) {
        guard let details else { return }
        EpisodeDetailsMemory.known[key] = details; loaded = (key, details)
    }
}

/// The still when there is one, else the show's banner or cover, which is on
/// screen at once and fades to the still.
private struct EpisodeArtwork: View {
    let anime: Anime
    let details: AnimeEpisodeMetadata?
    let size: CGSize
    var body: some View {
        ArtworkImage(url: details?.imageURL, pointSize: size.width, animatesCachedImages: true) { $0.resizable().scaledToFill() } placeholder: {
            ArtworkImage(url: anime.bannerImage.flatMap(URL.init(string:)) ?? anime.coverURL, pointSize: size.width) { $0.resizable().scaledToFill() } placeholder: {
                PosterAccent(hex: anime.coverImage?.color)?.backdrop.color ?? Theme.surface
            }.frame(width: size.width, height: size.height, alignment: .top).clipped()
        }.frame(width: size.width, height: size.height).clipped()
    }
}

private struct HomeWatchingHero: View {
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    let item: ContinueWatchingItem
    let play: () -> Void
    private var height: CGFloat {
        switch layout { case .compact: return visuals.value(150, 200); case .poster: return visuals.value(190, 260); case .banner: return visuals.value(228, 330) }
    }
    var body: some View {
        if let summary = EpisodeSummary(item) {
            EpisodeDetailsReader(anime: summary.anime, episode: item.episode) { details in
                AnimeLink(id: summary.anime.id) { card(summary, details) }.buttonStyle(.plain)
                    .accessibilityLabel(summary.anime.displayTitle + ", " + summary.detail).accessibilityHint("Open series details")
                    .accessibilityIdentifier("home-anime-\(summary.anime.id)")
                    .overlay(alignment: .bottomTrailing) { resume(summary).padding(.trailing, 10).padding(.bottom, 12) }
            }
        }
    }
    private func card(_ summary: EpisodeSummary, _ details: AnimeEpisodeMetadata?) -> some View {
        GeometryReader { geometry in
            EpisodeArtwork(anime: summary.anime, details: details, size: geometry.size)
        }.frame(height: height)
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.10), location: 0), .init(color: .black.opacity(0.25), location: 0.45),
                                       .init(color: .black.opacity(0.88), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(summary.detail).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.88)).lineLimit(1)
                    Text(summary.anime.displayTitle).font(layout == .compact ? .headline : .title3.weight(.bold)).foregroundStyle(.white).lineLimit(2)
                    if let title = details?.title, !title.isEmpty, layout != .compact {
                        Text(title).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    }
                }.multilineTextAlignment(.leading).shadow(color: .black.opacity(0.5), radius: 3)
                    .padding(.leading, 14).padding(.trailing, 118).padding(.bottom, 18)
            }
            .overlay(alignment: .bottom) {
                if let progress = summary.progress { HomeProgressBar(value: progress, height: 4).padding(.horizontal, 14).padding(.bottom, 7) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    private func resume(_ summary: EpisodeSummary) -> some View {
        Button(action: play) {
            Label(summary.isMovie ? "Watch" : (item.resume == nil ? "Play" : "Resume"), systemImage: "play.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(.black).padding(.horizontal, 14).frame(minHeight: 36)
                .background(.white, in: Capsule()).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!summary.canPlay)
            .accessibilityLabel(summary.action).accessibilityHint("Choose a stream and open it in your video player")
            .accessibilityIdentifier("home-watch-\(summary.anime.id)")
    }
}

private struct HomeEpisodeTile: View {
    let item: ContinueWatchingItem
    var width: CGFloat? = nil
    let play: () -> Void
    var body: some View {
        if let summary = EpisodeSummary(item) {
            EpisodeDetailsReader(anime: summary.anime, episode: item.episode) { details in
                AnimeLink(id: summary.anime.id) {
                    VStack(alignment: .leading, spacing: 7) {
                        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                            .overlay { GeometryReader { EpisodeArtwork(anime: summary.anime, details: details, size: $0.size) } }
                            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom) }
                            .overlay(alignment: .bottom) { if let progress = summary.progress { HomeProgressBar(value: progress).padding(8) } }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.anime.displayTitle).font(.footnote.weight(.semibold)).lineLimit(1)
                            Text(summary.detail).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.primary).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(summary.anime.displayTitle + ", " + summary.detail).accessibilityHint("Open series details")
                    .accessibilityIdentifier("home-anime-\(summary.anime.id)")
                    .overlay(alignment: .topTrailing) {
                        HomePlayButton(size: 30, action: play).disabled(!summary.canPlay).padding(2)
                            .accessibilityLabel(summary.action).accessibilityHint("Choose a stream and open it in your video player")
                            .accessibilityIdentifier("home-watch-\(summary.anime.id)")
                    }
            }.frame(width: width)
        }
    }
}

private struct HomeEpisodeRow: View {
    let item: ContinueWatchingItem
    let play: () -> Void
    var body: some View {
        if let summary = EpisodeSummary(item) {
            HStack(spacing: 6) {
                AnimeLink(id: summary.anime.id) {
                    HomeCompactRow(artwork: .anime(summary.anime), title: summary.anime.displayTitle, detail: summary.detail, progress: summary.progress)
                }.buttonStyle(.plain).accessibilityIdentifier("home-anime-\(summary.anime.id)").accessibilityHint("Open series details")
                Button(action: play) {
                    Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!summary.canPlay).accessibilityLabel(summary.action)
                    .accessibilityHint("Choose a stream and open it in your video player").accessibilityIdentifier("home-watch-\(summary.anime.id)")
            }
        }
    }
}
