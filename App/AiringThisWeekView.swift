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
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var now = ScheduleClock.now
    @State private var chosenDay: HomeDaySelection?
    @State private var pendingAnimeID: Int?
    /// The day whose releases are listed. Nil follows today.
    @State private var focusedDay: Date?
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

    /// Classic is the first design, a cover per day, kept as a style of the widget.
    @ViewBuilder private var weeklyContent: some View {
        if style == .grid { classic } else { dayByDay }
    }

    // MARK: Day by day

    private struct DayReleases: Identifiable { let day: Date; let titles: [ScheduleTitleReleases]; var id: Date { day } }

    private var dayByDay: some View {
        let week = self.week, events = self.events, ids = trackedIDs, now = self.now
        let days = week.days.map { DayReleases(day: $0, titles: ScheduleDayReleases(on: $0, events: events, now: now).tracked(ids: ids)) }
        let shown = days.first { $0.day == focusedDay } ?? days.first { Calendar.current.isDate($0.day, inSameDayAs: now) } ?? days.first
        let total = days.reduce(0) { $0 + $1.titles.count }
        let tint = shown?.titles.first.flatMap { PosterAccent(hex: $0.anime.coverImage?.color)?.color }
        return VStack(alignment: .leading, spacing: 10) {
            HomeWidgetHeader(title: "Airing this week", detail: total > 0 ? "\(total) release\(total == 1 ? "" : "s") from your library" : nil) {
                HomeMoreButton(label: "Open full calendar", symbol: "calendar") { navigation.openSchedule() }.accessibilityIdentifier("home-week-calendar")
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) { ForEach(days) { dayButton($0, selected: $0.day == shown?.day) } }
                    .padding(.horizontal, 6).padding(.top, 12).padding(.bottom, 9)
                Divider().padding(.horizontal, 12)
                if let shown { releases(shown, in: days, total: total) }
            }
            .background {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.surface)
                if let tint {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.03), tint.opacity(0.2)], startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay { RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(Theme.border, lineWidth: 1).allowsHitTesting(false) }
            retry
        }
        .animation(AppMotion.content(reduceMotion), value: shown?.day)
        .animation(AppMotion.content(reduceMotion), value: events.map(\.id))
        .accessibilityElement(children: .contain).accessibilityIdentifier("home-airing-week")
    }

    /// The date in a disc, with a dot in each title's colour for what airs that day.
    private func dayButton(_ item: DayReleases, selected: Bool) -> some View {
        let isToday = Calendar.current.isDate(item.day, inSameDayAs: now), past = item.day < now && !isToday
        let size = visuals.value(36, 46)
        return Button { focusedDay = isToday ? nil : item.day } label: {
            VStack(spacing: 5) {
                Text(item.day.formatted(.dateTime.weekday(.abbreviated))).font(.caption2.weight(isToday ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(isToday ? Theme.accent : Color.secondary)
                Text(item.day.formatted(.dateTime.day())).font(.system(size: size * 0.45, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(selected ? Theme.onAccent : Color.primary).opacity(past && !selected ? 0.55 : 1)
                    .frame(width: size, height: size)
                    .background { if selected { Circle().fill(Theme.accent) } else if isToday { Circle().strokeBorder(Theme.accent, lineWidth: 1.5) } }
                HStack(spacing: 3) {
                    ForEach(item.titles.prefix(3)) { title in
                        Circle().fill(PosterAccent(hex: title.anime.coverImage?.color)?.color ?? Theme.accent).frame(width: 6, height: 6)
                    }
                }.frame(height: 6).opacity(past ? 0.55 : 1)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(item.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) + (isToday ? ", Today" : ""))
            .accessibilityValue(item.titles.isEmpty ? "No tracked releases" : item.titles.map(\.anime.displayTitle).joined(separator: ", "))
            .accessibilityHint("Lists this day's releases").accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("home-week-\(Calendar.current.component(.weekday, from: item.day))")
    }

    private func releases(_ shown: DayReleases, in days: [DayReleases], total: Int) -> some View {
        let limit = shown.titles.count == 5 ? 5 : 4
        return VStack(spacing: 0) {
            if shown.titles.isEmpty { emptyDay(shown, in: days, total: total) }
            ForEach(shown.titles.prefix(limit)) { title in
                AnimeLink(id: title.id) { releaseRow(title).padding(.horizontal, 12).padding(.vertical, 9) }
                    .buttonStyle(.plain).accessibilityIdentifier("home-week-open-\(title.id)")
                if title.id != shown.titles.prefix(limit).last?.id { Divider().padding(.leading, 12) }
            }
            if shown.titles.count > limit {
                Divider().padding(.leading, 12)
                Button { chosenDay = HomeDaySelection(day: shown.day, anime: shown.titles.map(\.anime)) } label: {
                    Text("Show all \(shown.titles.count)").font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("home-week-show-all")
            }
        }.padding(.vertical, 3)
    }

    private func releaseRow(_ title: ScheduleTitleReleases) -> some View {
        let event = title.current(at: now)
        let aired = event.map { $0.certainty != .delayed && ($0.date ?? .distantFuture) <= now } ?? false
        let time = event?.date?.formatted(date: .omitted, time: .shortened)
        return HomeCompactRow(artwork: .anime(title.anime), title: title.anime.displayTitle, detail: [title.episodes, time].compactMap { $0 }.joined(separator: " · ")) {
            if let event {
                HomePill(text: aired ? "Aired" : ScheduleCountdown.label(for: event, at: now, compact: true),
                         symbol: aired ? "checkmark" : "clock", color: aired ? .secondary : nil, onArtwork: false)
            }
        }
    }

    /// Says the day is free and offers the next one that isn't.
    @ViewBuilder private func emptyDay(_ shown: DayReleases, in days: [DayReleases], total: Int) -> some View {
        let next = days.first { $0.day > shown.day && !$0.titles.isEmpty }
        HStack(spacing: 12) {
            Image(systemName: "calendar").font(.title3).foregroundStyle(.secondary).frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(total > 0 ? "Nothing on \(shown.day.formatted(.dateTime.weekday(.wide)))" : "Nothing from your library this week")
                    .font(.subheadline.weight(.semibold))
                Text(next?.titles.first.map { "Next: " + $0.anime.displayTitle } ?? (total > 0 ? "No more releases this week." : "Shows in your AniList library appear here when they air."))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? 3 : 2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let next {
                Button(next.day.formatted(.dateTime.weekday(.abbreviated))) { focusedDay = next.day }
                    .font(.footnote.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule)
                    .accessibilityLabel("Show " + next.day.formatted(.dateTime.weekday(.wide))).accessibilityIdentifier("home-week-next")
            }
        }.padding(.horizontal, 12).padding(.vertical, 12)
    }

    @ViewBuilder private var retry: some View {
        if let error = schedule.snapshot(in: week.window).error, !trackedIDs.isEmpty {
            Button { Task { await refresh(force: true) } } label: {
                Text("Weekly schedule unavailable · Retry").font(.caption2).foregroundStyle(.secondary)
            }.accessibilityHint(error)
        }
    }

    // MARK: Classic

    private var classic: some View {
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
            retry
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
