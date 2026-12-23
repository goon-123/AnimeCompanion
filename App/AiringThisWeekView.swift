import SwiftUI
import UIKit
import AnimeCore

/// Home is independent of the Schedule screen's Sub/Dub and library filters.
/// It shares original broadcasts and the existing dub snapshot, then intersects
/// them with the user's visible AniList library, excluding ended broadcasts.
struct AiringThisWeekView: View {
    @Environment(\.animeSplitPresentation) private var usesSplit
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var schedule: WeeklyScheduleStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var now = ScheduleClock.now
    @State private var chosenDay: HomeDaySelection?
    @State private var pendingAnimeID: Int?
    private struct HomeDaySelection: Identifiable { let day: Date; let anime: [Anime]; var id: Date { day } }
    private var week: ScheduleWeek { ScheduleWeek(containing: now, firstWeekday: 1) }
    private var trackedIDs: Set<Int> { store.isSignedIn ? Set(store.visibleEntries.map(\.mediaId)) : [] }
    private var events: [ReleaseEvent] {
        let snapshot = schedule.snapshot(in: week.window)
        var events = snapshot.events
        let known = store.visibleEntries.compactMap(\.media).reduce(into: [Int: Anime]()) { $0[$1.id] = $1 }
        events += dubs.snapshot?.events(knownMedia: known, now: now) ?? []
        // Existing next-airing metadata supplies real upcoming dates while the
        // full week loads or is unavailable. Never infer a weekly recurrence.
        if snapshot.loadedAt == nil {
            events += known.values.compactMap { anime in
                guard let next = anime.nextAiringEpisode else { return nil }
                return ReleaseEvent(anime: anime, episode: next.episode, kind: .sub, date: next.date, certainty: .broadcast)
            }
        }
        // Dub releases may continue after the original broadcast has finished.
        // Check the source metadata too: DubSnapshot prefers the library copy,
        // which can still say RELEASING until the next library refresh.
        let metadata = Array(known.values) + (dubs.snapshot?.upcoming.compactMap { $0.media?.media } ?? [])
        return WeeklyAiring.events(from: events, metadata: metadata).filter { store.isVisible($0.anime) }
    }
    private var refreshKey: String { "\(scenePhase)-\(navigation.selectedTab)-\(week.window.start)-\(!trackedIDs.isEmpty)" }

    var body: some View {
        AppTabSelectionReader(selection: navigation.tabSelection) { selectionAwareContent }
    }
    private var selectionAwareContent: some View {
        weeklyContent
            .task(id: refreshKey) {
                guard scenePhase == .active, navigation.selectedTab == .home else { return }
                while !Task.isCancelled {
                    now = ScheduleClock.now
                    await refresh()
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
            .sheet(item: $chosenDay, onDismiss: openChosenAnime) { selection in dayPicker(selection) }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in now = ScheduleClock.now }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in now = ScheduleClock.now }
    }

    private var weeklyContent: some View {
        let weeklyEvents = events
        let ids = trackedIDs
        return VStack(alignment: .leading, spacing: 8) {
            heading
            HStack(alignment: .top, spacing: visuals.value(6, 10)) {
                ForEach(week.days, id: \.self) { day in
                    let titles = ScheduleDayReleases(on: day, events: weeklyEvents, now: now).trackedAnime(ids: ids)
                    dayControl(day, titles: titles)
                }
            }
            if let error = schedule.snapshot(in: week.window).error, !trackedIDs.isEmpty {
                Button { Task { await refresh(force: true) } } label: {
                    Text("Weekly schedule unavailable · Retry").font(.caption2).foregroundStyle(.secondary)
                }.accessibilityHint(error)
            }
        }.companionPanel(padding: visuals.value(14, 18))
            .animation(AppMotion.content(reduceMotion), value: weeklyEvents.map(\.id))
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-airing-week")
    }

    private var heading: some View {
        HStack {
            CompanionSectionHeading(title: "Airing this week")
            Button { navigation.openSchedule() } label: {
                Image(systemName: "arrow.up.right").font(visuals.actionIconFont).frame(width: 44, height: 44)
            }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                .accessibilityLabel("Open full calendar").accessibilityIdentifier("home-week-calendar")
        }
    }

    private func dayControl(_ day: Date, titles: [Anime]) -> some View {
        let isToday = Calendar.current.isDate(day, inSameDayAs: now)
        let label = day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) + (isToday ? ", Today" : "")
        let value = titles.isEmpty ? "No tracked releases" : titles.map(\.displayTitle).joined(separator: ", ")
        let hint = titles.isEmpty ? "View this day's releases" : (titles.count > 1 ? "Choose an anime airing on this day" : "Open anime details")
        return dayAction(day, titles: titles)
            .buttonStyle(.plain)
            .accessibilityIdentifier("home-week-\(Calendar.current.component(.weekday, from: day))")
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(value))
            .accessibilityHint(Text(hint))
    }

    @ViewBuilder private func dayAction(_ day: Date, titles: [Anime]) -> some View {
        if titles.count == 1, let anime = titles.first {
            AnimeLink(id: anime.id) { dayCell(day, titles: titles).frame(maxWidth: .infinity) }
        } else {
            Button { chosenDay = HomeDaySelection(day: day, anime: titles) } label: {
                dayCell(day, titles: titles).frame(maxWidth: .infinity)
            }
        }
    }

    private func dayPicker(_ selection: HomeDaySelection) -> some View {
        AppNavigationStack {
            ScrollView {
                if selection.anime.isEmpty {
                    ContentUnavailableView("No tracked anime airing", systemImage: "calendar", description: Text("Add an airing anime to your library to see it here."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .top)], alignment: .leading, spacing: 18) {
                    ForEach(selection.anime) { anime in dayChoice(anime) }
                }.padding(20)
            }.navigationTitle(selection.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { chosenDay = nil } } }
        }.presentationDetents([.medium, .large])
    }

    private func dayChoice(_ anime: Anime) -> some View {
        Button { pendingAnimeID = anime.id; chosenDay = nil } label: {
            VStack(alignment: .leading, spacing: 8) {
                AnimeCover(anime: anime, width: 140, cornerRadius: 12, identifierPrefix: "home-week-choice", badgeStyle: .none)
                Text(anime.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(3)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.plain).accessibilityIdentifier("home-week-open-\(anime.id)")
    }

    private func dayCell(_ day: Date, titles: [Anime]) -> some View {
        let isToday = Calendar.current.isDate(day, inSameDayAs: now)
        return VStack(spacing: 8) {
            Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font((visuals.enlarged ? Font.caption : .caption2).weight(isToday ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isToday ? Theme.accent : Color.secondary)
            Color.clear.aspectRatio(1 / 1.45, contentMode: .fit)
                .overlay {
                    if let anime = titles.first {
                        GeometryReader { geometry in
                            ArtworkImage(url: anime.coverURL, pointSize: geometry.size.height) { image in
                                image.resizable().scaledToFill()
                            } placeholder: { PosterAccent(hex: anime.coverImage?.color)?.backdrop.color ?? Theme.surface }
                                .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                        }.clipShape(RoundedRectangle(cornerRadius: 9))
                    } else {
                        RoundedRectangle(cornerRadius: 9).fill(Theme.background)
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(isToday ? Theme.accent : Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: isToday ? 1.5 : 1, dash: [4, 4]))
                        if isToday { Image(systemName: "plus").font(visuals.enlarged ? .title2 : .headline).foregroundStyle(Theme.accent) }
                    }
                }
                .background(alignment: .top) {
                    // A second title that day shows as a card behind the first.
                    if titles.count > 1 {
                        RoundedRectangle(cornerRadius: 7).fill(PosterAccent(hex: titles[1].coverImage?.color)?.backdrop.color ?? Color.secondary.opacity(0.5))
                            .padding(.horizontal, 4).offset(y: -3)
                    }
                }
                .overlay {
                    if isToday, !titles.isEmpty {
                        RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.accent, lineWidth: 2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if titles.count > 1 {
                        Text("+\(titles.count - 1)").font(.system(size: visuals.value(9, 12), weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 4).padding(.vertical, 3)
                            .background(Color.black.opacity(0.8), in: Capsule()).padding(3)
                    }
                }
        }.frame(maxWidth: visuals.weeklyPosterLimit).contentShape(Rectangle())
    }
    private func openChosenAnime() {
        guard let id = pendingAnimeID else { return }
        pendingAnimeID = nil
        // Open it once the day chooser has closed, respecting iPad's split presentation.
        if usesSplit { navigation.state(for: navigation.selectedTab).open(id) } else { navigator?.open(AnimeRoute(id: id)) }
    }
    private func refresh(force: Bool = false) async {
        guard !trackedIDs.isEmpty else { return }
        async let original: Void = schedule.load(in: week.window, using: store.aniList, refresh: force)
        async let dubbed: Void = dubs.load(using: store.dubs, refresh: force)
        _ = await (original, dubbed)
    }
}
