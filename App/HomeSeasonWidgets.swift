import SwiftUI
import AnimeCore

struct HomeSeasonWidget: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.homeWidgetStyle) private var style
    let section: HomeSection
    let limit: Int
    let refreshID: Int
    var activationID = 0
    @State private var lineup: [Anime] = []
    @State private var loading = false
    @State private var failed = false
    @State private var attempt = UUID()
    @State private var appliedRefreshID = 0
    @State private var retry = 0
    @State private var pickOffset = 0
    @State private var watching: Anime?
    private var needsLineup: Bool { [.seasonCountdown, .nextSeason, .returningSeries].contains(section) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let countdown = HomeSeasonCountdown(now: timeline.date)
            VStack(alignment: .leading, spacing: 14) {
                if section == .seasonCountdown {
                    NavigationLink(value: DiscoveryRoute(category: .seasonal, selection: countdown.next)) {
                        HomeSeasonCountdownCard(countdown: countdown, artwork: visibleLineup)
                    }.buttonStyle(.plain).accessibilityIdentifier("home-season-countdown")
                } else {
                    heading(countdown)
                    let values = items(at: timeline.date)
                    if section == .tonightPick, let anime = values.first {
                        HomeTonightCard(anime: anime, reason: reason(anime)) { watching = anime }
                    } else if !values.isEmpty {
                        HomeBannerShelf(items: values) { anime in
                            AnimeLink(id: anime.id) {
                                HomeAnimeBanner(anime: anime, caption: caption(anime))
                                    .overlay(alignment: .topLeading) { if layout == .banner && style != .list { badge(anime) } }
                            }.buttonStyle(.plain).accessibilityIdentifier("home-\(section.rawValue)-\(anime.id)")
                        }
                    } else if loading {
                        HomeWidgetEmpty(symbol: section.symbol, title: "Your next favorites await.", detail: "The seasonal lineup is loading.")
                    } else { emptyState(countdown) }
                }
                if failed {
                    HStack {
                        Text(lineup.isEmpty ? "Lineup unavailable. The countdown still works offline." : "Showing the saved lineup.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Button("Retry") { retry += 1 }.font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
            }
                .task(id: "\(countdown.next.label)-\(store.includeAdult)-\(refreshID)-\(activationID)-\(retry)") {
                    guard needsLineup else { return }
                    await load(countdown.next)
                }
        }.sheet(item: $watching) { WatchAnimeView(anime: $0) }
    }
    private var visibleLineup: [Anime] { lineup.filter { store.isVisible($0) } }
    private func items(at date: Date) -> [Anime] {
        switch section {
        case .nextSeason: return Array(visibleLineup.prefix(limit))
        case .returningSeries: return Array(HomeSeasonContent.returning(visibleLineup, library: store.visibleEntries).prefix(limit))
        case .hallOfFame: return Array(HomeSeasonContent.favorites(store.visibleEntries).prefix(limit).compactMap(\.media))
        case .tonightPick:
            let candidates = HomeSeasonContent.tonightCandidates(store.visibleEntries, now: date)
            guard !candidates.isEmpty else { return [] }
            let day = Int(Calendar.current.startOfDay(for: date).timeIntervalSince1970 / 86400)
            return [candidates[((day + pickOffset) % candidates.count + candidates.count) % candidates.count]]
        default: return []
        }
    }
    private func heading(_ countdown: HomeSeasonCountdown) -> some View {
        HomeWidgetHeader(title: section.title, detail: subtitle(countdown)) {
            if section == .tonightPick {
                HomeMoreButton(label: "Choose another anime for tonight", symbol: "shuffle") { pickOffset += 1 }
            } else if needsLineup {
                NavigationLink(value: DiscoveryRoute(category: .seasonal, selection: countdown.next)) { SpotlightLink(title: "See all") }
                    .buttonStyle(.plain).accessibilityLabel("Browse " + countdown.next.label)
            }
        }
    }
    private func subtitle(_ countdown: HomeSeasonCountdown) -> String {
        switch section {
        case .nextSeason: return countdown.next.label + ", a first look"
        case .returningSeries: return "Sequels and saved premieres in " + countdown.next.label
        case .hallOfFame: return "What you finished, by your own scores"
        default: return "From your lists, new every day"
        }
    }
    /// Why this one, on tonight's card.
    private func reason(_ anime: Anime) -> String {
        let watched = store.entry(for: anime.id)?.progressValue ?? 0
        guard watched > 0 else {
            if anime.format == "MOVIE" { return "A movie from your plan-to-watch list" }
            return "On your plan-to-watch list" + (anime.episodes.map { $0 == 1 ? "" : ", \($0) episodes" } ?? "")
        }
        guard let total = anime.episodes, total > watched else { return "Continue with episode \(watched + 1)" }
        return total - watched == 1 ? "Only the last episode is left" : "\(total - watched) episodes left, next is \(watched + 1)"
    }
    private func caption(_ anime: Anime) -> String {
        if section == .hallOfFame {
            if let score = store.entry(for: anime.id)?.score, score > 0 { return "You gave it \(Int(score.rounded())) out of 100" }
            return "Finished"
        }
        if let date = anime.startDate, date.year != nil { return "Premieres " + date.label }
        return "Premiere date to be announced"
    }
    @ViewBuilder private func badge(_ anime: Anime) -> some View {
        if section == .hallOfFame, let score = store.entry(for: anime.id)?.score, score > 0 {
            Label("\(Int(score.rounded()))", systemImage: "star.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(Spotlight.star)
                .padding(.horizontal, 11).padding(.vertical, 6).background(.black.opacity(0.6), in: Capsule()).padding(12)
                .accessibilityLabel("Your rating \(Int(score.rounded())) out of 100")
        }
    }
    private func emptyState(_ countdown: HomeSeasonCountdown) -> some View {
        HomeWidgetEmpty(symbol: section.symbol, title: emptyTitle, detail: emptyDetail(countdown))
    }
    private var emptyTitle: String {
        switch section {
        case .returningSeries: return "The next chapter is still taking shape."
        case .hallOfFame: return "Your favorites deserve a spotlight."
        case .tonightPick: return "A new story is waiting."
        default: return "The next lineup is on its way."
        }
    }
    private func emptyDetail(_ countdown: HomeSeasonCountdown) -> String {
        switch section {
        case .returningSeries: return "No matches in the loaded popular lineup yet. Add next-season anime to your library, or check back as sequels are announced."
        case .hallOfFame: return "Complete anime in AniList to build your hall of fame. Your own scores decide the order."
        case .tonightPick: return "Add a released anime to Watching or Plan to Watch. Only confirmed available episodes become a pick."
        default: return countdown.next.label + " premieres appear here as they are announced."
        }
    }
    @MainActor private func load(_ selection: SeasonSelection) async {
        let current = UUID(); attempt = current; loading = true; failed = false
        defer { if attempt == current { loading = false } }
        if let saved = await store.homeCatalog.cached(selection, includeAdult: store.includeAdult), attempt == current, !Task.isCancelled {
            lineup = saved.value
        }
        do {
            let saved = try await store.homeCatalog.season(selection, includeAdult: store.includeAdult,
                refresh: refreshID != appliedRefreshID || retry > 0)
            try Task.checkCancellation(); guard attempt == current else { return }
            lineup = saved.value; appliedRefreshID = refreshID
        } catch is CancellationError {} catch { if attempt == current { failed = true } }
    }
}

/// Tonight's pick: its picture, why it was picked, and a button that starts it.
private struct HomeTonightCard: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    let anime: Anime
    let reason: String
    let play: () -> Void
    var body: some View {
        AnimeLink(id: anime.id) {
            HomePictureCard(height: (visuals.card(layout) + 14) * (textSize.isAccessibilitySize ? 1.4 : 1)) { HomeWideArtwork(anime: anime, size: $0) } content: {
                VStack(alignment: .leading, spacing: 5) {
                    Spacer(minLength: 0)
                    Text(anime.displayTitle).wideText(layout == .compact ? 20 : 24).lineLimit(textSize.isAccessibilitySize ? 4 : 2)
                    Text(reason).font(.subheadline).foregroundStyle(.white.opacity(0.88)).lineLimit(2)
                }.padding(.leading, 18).padding(.trailing, 84).padding(.bottom, 18).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("home-tonightPick-\(anime.id)")
            .overlay(alignment: .bottomTrailing) {
                HomePlayButton(size: 52, action: play).padding(16).accessibilityLabel("Watch \(anime.displayTitle)")
                    .accessibilityHint("Choose a stream and open it in your video player").accessibilityIdentifier("home-tonightPick-watch")
            }
    }
}

/// How long until the next anime season: one line when Small, otherwise a card
/// like the next episode's.
struct HomeSeasonCountdownCard: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    let countdown: HomeSeasonCountdown
    let artwork: [Anime]
    private var left: String { "\(countdown.days)d \(countdown.hours)h" + (countdown.days == 0 || layout == .banner ? " \(countdown.minutes)m" : "") }
    private var words: String {
        countdown.days > 0 ? "in \(countdown.days) day\(countdown.days == 1 ? "" : "s")" : "in \(countdown.hours) hour\(countdown.hours == 1 ? "" : "s")"
    }
    var body: some View {
        if layout == .compact {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Text(countdown.next.label + " begins").foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    Text(words).foregroundStyle(Theme.accent)
                }.font(.callout.weight(.semibold))
                HomeProgressBar(value: countdown.progress, track: .primary.opacity(0.18), height: 4).accessibilityHidden(true)
            }.padding(.vertical, 6).contentShape(Rectangle()).accessibilityElement(children: .combine)
        } else {
            HomePictureCard(height: visuals.card(layout) * (textSize.isAccessibilitySize ? 1.5 : 1), fromSide: true) { size in
                if let anime = artwork.first { HomeWideArtwork(anime: anime, size: size) } else { Color(white: 0.16) }
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Next season").font(.callout.weight(.semibold))
                    HomeCountdownText(left, size: layout == .poster ? 60 : 72).foregroundStyle(Theme.accent).environment(\.colorScheme, .dark)
                    Spacer(minLength: 2)
                    Text(countdown.next.label).wideText(20).lineLimit(1).minimumScaleFactor(0.8)
                    Text(countdown.startsAt.formatted(.dateTime.month(.wide).day().year()) + ", premieres vary").font(.subheadline).foregroundStyle(.white.opacity(0.88)).lineLimit(1).minimumScaleFactor(0.8)
                    HomeProgressBar(value: countdown.progress, height: 4).environment(\.colorScheme, .dark).padding(.top, 12)
                }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel("\(countdown.next.label) begins \(words), \(Int(countdown.progress * 100)) percent through \(countdown.current.label)")
        }
    }
}
