import SwiftUI
import AnimeCore

/// Up next: episodes that haven't aired. Never lists something ready to watch;
/// that is Catch up.
struct HomeUpNextWidget: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.dynamicTypeSize) private var textSize
    let limit: Int
    /// The countdown widget already shows the first one.
    var skipsFirst = false
    private func upcoming(at now: Date) -> [Anime] {
        let all = anime.watching.compactMap(\.media).filter { ($0.nextAiringEpisode?.date ?? .distantPast) > now }
            .sorted { ($0.nextAiringEpisode?.date ?? .distantFuture) < ($1.nextAiringEpisode?.date ?? .distantFuture) }
        return Array(all.dropFirst(skipsFirst ? 1 : 0).prefix(limit))
    }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let items = upcoming(at: timeline.date)
            VStack(alignment: .leading, spacing: 14) {
                HomeWidgetHeader(title: HomeSection.airing.title, detail: "Still to air") {
                    HomeMoreButton(label: "Up next, see all", title: "Calendar") { navigation.openSchedule() }
                }
                if items.isEmpty {
                    HomeWidgetEmpty(symbol: "calendar", title: "See what’s airing.", detail: "Upcoming original broadcasts from your watching list will appear here.")
                } else if style == .carousel && !textSize.isAccessibilitySize {
                    HomeShelf {
                        ForEach(items) { value in
                            if let next = value.nextAiringEpisode {
                                link(value) {
                                    HomePosterTile(artwork: .anime(value), title: value.displayTitle, detail: "Ep \(next.episode)", note: day(next.date, now: timeline.date),
                                                   badge: HomeCountdown.label(to: next.date, now: timeline.date), width: visuals.poster(.poster))
                                }
                            }
                        }
                    }
                } else {
                    HomeRows(items: items) { value in
                        if let next = value.nextAiringEpisode {
                            HStack(spacing: 6) {
                                link(value) {
                                    HomeCompactRow(artwork: .anime(value), title: value.displayTitle, detail: "Ep \(next.episode) · " + day(next.date, now: timeline.date)) {
                                        Text(HomeCountdown.label(to: next.date, now: timeline.date)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Spotlight.time)
                                    }
                                }
                                let event = ReleaseEvent(anime: value, episode: next.episode, kind: .sub, date: next.date, certainty: .broadcast)
                                if EpisodeReminderButton.offers(event, at: timeline.date) { EpisodeReminderButton(event: event) }
                            }
                        }
                    }
                }
            }
        }
    }
    private func link<Label: View>(_ value: Anime, @ViewBuilder label: () -> Label) -> some View {
        AnimeLink(id: value.id, label: label).buttonStyle(.plain).accessibilityIdentifier("home-up-next-\(value.id)")
    }
    private func day(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(.dateTime.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return "Today " + time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return "Tomorrow " + time }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

/// Catch up: episodes already out and not watched, with how many are waiting.
struct HomeCatchUpWidget: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.dynamicTypeSize) private var textSize
    let limit: Int
    @State private var watching: Anime?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let all = anime.isSignedIn ? HomeLibraryContent.catchUp(anime.visibleEntries, now: timeline.date) : []
            let items = Array(all.prefix(limit)), waiting = all.reduce(0) { $0 + $1.remaining }
            VStack(alignment: .leading, spacing: 14) {
                HomeWidgetHeader(title: HomeSection.catchUp.title, detail: waiting > 0 ? "\(waiting) episode\(waiting == 1 ? "" : "s") out now" : nil) {
                    HomeMoreButton(label: "Catch up, see all") { navigation.openSchedule(page: .airing) }
                }
                if items.isEmpty {
                    HomeWidgetEmpty(symbol: "checkmark.circle", title: anime.isSignedIn ? "No confirmed episodes behind." : "Connect your watching list.",
                                    detail: "Uses originally aired episodes, regardless of your dub preference.")
                } else if style == .list || textSize.isAccessibilitySize {
                    HomeRows(items: items) { item in
                        HStack(spacing: 6) {
                            link(item) {
                                HomeCompactRow(artwork: .anime(item.anime), title: item.anime.displayTitle, detail: next(item), progress: progress(item)) {
                                    HomePill(text: "\(item.remaining)", symbol: "tray.full.fill", color: .orange, onArtwork: false)
                                        .accessibilityLabel("\(item.remaining) unwatched")
                                }
                            }
                            Button { watching = item.anime } label: {
                                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel(playLabel(item)).accessibilityIdentifier("home-catch-up-watch-\(item.id)")
                        }
                    }
                } else if style == .grid {
                    LazyVGrid(columns: homeGridColumns(visuals, layout), spacing: 14) { ForEach(items) { tile($0, width: nil) } }
                } else {
                    HomeShelf { ForEach(items) { tile($0, width: visuals.poster(layout)) } }
                }
            }
        }.sheet(item: $watching) { WatchAnimeView(anime: $0) }
    }
    private func next(_ item: HomeCatchUpItem) -> String { "Next: Ep \(item.entry.progressValue + 1) · \(item.aired) aired" }
    private func progress(_ item: HomeCatchUpItem) -> Double { item.aired > 0 ? Double(item.entry.progressValue) / Double(item.aired) : 0 }
    private func playLabel(_ item: HomeCatchUpItem) -> String { "Play \(item.anime.displayTitle), episode \(item.entry.progressValue + 1)" }
    private func link<Label: View>(_ item: HomeCatchUpItem, @ViewBuilder label: () -> Label) -> some View {
        AnimeLink(id: item.id, label: label).buttonStyle(.plain).accessibilityIdentifier("home-catch-up-\(item.id)")
    }
    private func tile(_ item: HomeCatchUpItem, width: CGFloat?) -> some View {
        link(item) {
            HomePosterTile(artwork: .anime(item.anime), title: item.anime.displayTitle, detail: "Next: Ep \(item.entry.progressValue + 1)",
                           progress: progress(item), badge: "\(item.remaining) waiting", badgeColor: .orange, width: width)
        }.overlay(alignment: .topTrailing) {
            // Below the count, clear of the title and the progress bar.
            HomePlayButton(size: 28) { watching = item.anime }.padding(.top, 22).padding(.trailing, -4)
                .accessibilityLabel(playLabel(item)).accessibilityIdentifier("home-catch-up-watch-\(item.id)")
        }
    }
}
