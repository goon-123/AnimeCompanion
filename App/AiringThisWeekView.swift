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
    @Environment(\.colorScheme) private var scheme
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

    private struct DayReleases: Identifiable { let day: Date; let titles: [ScheduleTitleReleases]; var id: Date { day } }

    /// Seven days, and what airs on the chosen one. Classic shows a cover for
    /// each day; the other style keeps to the dates.
    private var weeklyContent: some View {
        let week = self.week, events = self.events, ids = trackedIDs, now = self.now
        let days = week.days.map { DayReleases(day: $0, titles: ScheduleDayReleases(on: $0, events: events, now: now).tracked(ids: ids)) }
        let shown = days.first { $0.day == focusedDay } ?? days.first { Calendar.current.isDate($0.day, inSameDayAs: now) } ?? days.first
        return VStack(alignment: .leading, spacing: 12) {
            HomeWidgetHeader(title: "This week") {
                HomeMoreButton(label: "Open full calendar", title: "Calendar") { navigation.openSchedule() }.accessibilityIdentifier("home-week-calendar")
            }
            VStack(alignment: .leading, spacing: 6) {
                if style == .grid { covers(days, shown: shown) }
                else { HStack(spacing: 0) { ForEach(days) { day in dayButton(day, selected: day.day == shown?.day) { dayDate(day, selected: day.day == shown?.day) } } } }
                if let shown { releases(shown, in: days, total: days.reduce(0) { $0 + $1.titles.count }) }
            }
            retry
        }
        .animation(AppMotion.content(reduceMotion), value: shown?.day)
        .animation(AppMotion.content(reduceMotion), value: events.map(\.id))
        .task(id: events.map { "\($0.id)@\($0.date?.timeIntervalSince1970 ?? 0)" }) { await EpisodeReminders.shared.follow(events) }
        .accessibilityElement(children: .contain).accessibilityIdentifier("home-airing-week")
    }

    // MARK: The days

    private func dayButton<Label: View>(_ item: DayReleases, selected: Bool, @ViewBuilder label: () -> Label) -> some View {
        let isToday = Calendar.current.isDate(item.day, inSameDayAs: now)
        return Button { focusedDay = isToday ? nil : item.day } label: { label().contentShape(Rectangle()) }.buttonStyle(.plain)
            .accessibilityLabel(item.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) + (isToday ? ", Today" : ""))
            .accessibilityValue(item.titles.isEmpty ? "No tracked releases" : item.titles.map(\.anime.displayTitle).joined(separator: ", "))
            .accessibilityHint("Lists this day's releases").accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("home-week-\(Calendar.current.component(.weekday, from: item.day))")
    }
    /// A cover for each day. The chosen one opens up to a little over twice the width.
    private func covers(_ days: [DayReleases], shown: DayReleases?) -> some View {
        let gap: CGFloat = 5, room = visuals.pageWidth - gap * CGFloat(max(0, days.count - 1))
        let width = max(24, (room / (CGFloat(max(1, days.count)) + 1.2)).rounded(.down))
        return HStack(spacing: gap) {
            ForEach(days) { day in
                let selected = day.day == shown?.day
                dayButton(day, selected: selected) { dayCover(day, selected: selected) }
                    .frame(width: selected ? nil : width).frame(maxWidth: selected ? .infinity : width)
            }
        }.frame(height: visuals.value(176, 250))
    }
    private func dayCover(_ item: DayReleases, selected: Bool) -> some View {
        let isToday = Calendar.current.isDate(item.day, inSameDayAs: now), anime = item.titles.first?.anime
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return Color.clear.overlay {
            if let anime {
                GeometryReader { geometry in
                    ArtworkImage(url: anime.coverURL, pointSize: geometry.size.height) { $0.resizable().scaledToFill() } placeholder: {
                        PosterAccent(hex: anime.coverImage?.color)?.backdrop.color ?? Theme.surface
                    }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
                }.opacity(selected ? 1 : 0.6).background(.black)
                LinearGradient(stops: [.init(color: .black.opacity(0.74), location: 0), .init(color: .black.opacity(0.3), location: 0.34), .init(color: .clear, location: 0.6)],
                               startPoint: .top, endPoint: .bottom)
            } else { Color.primary.opacity(selected ? 0.14 : 0.08) }
        }.overlay(alignment: .top) {
            VStack(spacing: 0) {
                Text(item.day, format: .dateTime.weekday(.abbreviated)).font(.footnote.weight(.semibold))
                Text(item.day, format: .dateTime.day()).narrowText(28)
            }.lineLimit(1).minimumScaleFactor(0.6).padding(.top, 9).padding(.horizontal, 2)
                .foregroundStyle(isToday ? Theme.accent : Color.primary).environment(\.colorScheme, anime == nil ? scheme : .dark)
        }.overlay(alignment: .bottom) {
            if item.titles.count > 1 {
                Text("\(item.titles.count)").font(.footnote.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                    .frame(minWidth: 24, minHeight: 20).background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 7, style: .continuous)).padding(.bottom, 10)
            }
        }.clipShape(shape).overlay { if selected { shape.strokeBorder(Theme.accent, lineWidth: 2) } }
            // The rows below repeat this in full, at any text size.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    /// The date in a disc, with a dot in each title's color for what airs that day.
    private func dayDate(_ item: DayReleases, selected: Bool) -> some View {
        let isToday = Calendar.current.isDate(item.day, inSameDayAs: now), past = item.day < now && !isToday
        let size = visuals.value(38, 48)
        return VStack(spacing: 5) {
            Text(item.day, format: .dateTime.weekday(.abbreviated)).font(.footnote.weight(isToday ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isToday ? Theme.accent : Color.secondary)
            Text(item.day, format: .dateTime.day()).narrowText(22).foregroundStyle(selected ? Theme.onAccent : Color.primary).opacity(past && !selected ? 0.6 : 1)
                .frame(width: size, height: size)
                .background { if selected { Circle().fill(Theme.accent) } else if isToday { Circle().strokeBorder(Theme.accent, lineWidth: 1.5) } }
            HStack(spacing: 3) {
                ForEach(item.titles.prefix(3)) { title in
                    Circle().fill(PosterAccent(hex: title.anime.coverImage?.color)?.color ?? Theme.accent).frame(width: 6, height: 6)
                }
            }.frame(height: 6).opacity(past ? 0.55 : 1)
        }.frame(maxWidth: .infinity).dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: The chosen day

    @ViewBuilder private func releases(_ shown: DayReleases, in days: [DayReleases], total: Int) -> some View {
        let limit = shown.titles.count == 5 ? 5 : 4
        if shown.titles.isEmpty { emptyDay(shown, in: days, total: total) }
        else {
            VStack(alignment: .leading, spacing: 0) {
                HomeRows(items: Array(shown.titles.prefix(limit))) { releaseRow($0) }
                if shown.titles.count > limit {
                    HomeLine()
                    Button { chosenDay = HomeDaySelection(day: shown.day, anime: shown.titles.map(\.anime)) } label: { SpotlightLink(title: "Show all \(shown.titles.count)") }
                        .buttonStyle(.plain).accessibilityIdentifier("home-week-show-all")
                }
            }
        }
    }
    private func releaseRow(_ title: ScheduleTitleReleases) -> some View {
        let event = title.current(at: now), large = textSize.isAccessibilitySize
        let aired = event.map { $0.certainty != .delayed && ($0.date ?? .distantFuture) <= now } ?? false
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        // "Ep 12, in 3h 30m"
        let state = event.map { ScheduleCountdown.label(for: $0, at: now) }.map { $0.prefix(1).lowercased() + $0.dropFirst() }
        return HStack(spacing: 6) {
            AnimeLink(id: title.id) {
                layout {
                    Text(event?.date?.formatted(date: .omitted, time: .shortened) ?? "Soon").font(.callout.weight(.bold).monospacedDigit())
                        .foregroundStyle(aired ? Color.secondary : Spotlight.time).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: large ? nil : visuals.value(84, 96), alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title.anime.displayTitle).font(.callout.weight(.semibold)).lineLimit(large ? 3 : 1)
                        Text([title.episodes, state].compactMap { $0 }.joined(separator: ", ")).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(large ? 3 : 1)
                    }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }.foregroundStyle(.primary).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("home-week-open-\(title.id)")
            if let event, EpisodeReminderButton.offers(event, at: now) { EpisodeReminderButton(event: event) }
            else if aired { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary).frame(width: 44, height: 44).accessibilityHidden(true) }
        }
    }

    /// Says the day is free and offers the next one that isn't.
    @ViewBuilder private func emptyDay(_ shown: DayReleases, in days: [DayReleases], total: Int) -> some View {
        let next = days.first { $0.day > shown.day && !$0.titles.isEmpty }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(total > 0 ? "Nothing on \(shown.day.formatted(.dateTime.weekday(.wide)))" : "Nothing from your library this week")
                    .font(.callout.weight(.semibold))
                Text(next?.titles.first.map { "Next: " + $0.anime.displayTitle } ?? (total > 0 ? "No more releases this week." : "Shows in your AniList library appear here when they air."))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? 4 : 2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let next {
                Button { focusedDay = next.day } label: { SpotlightChip(title: next.day.formatted(.dateTime.weekday(.abbreviated))) }.buttonStyle(.plain)
                    .accessibilityLabel("Show " + next.day.formatted(.dateTime.weekday(.wide))).accessibilityIdentifier("home-week-next")
            }
        }.padding(.vertical, 10)
    }

    @ViewBuilder private var retry: some View {
        if let error = schedule.snapshot(in: week.window).error, !trackedIDs.isEmpty {
            Button { Task { await refresh(force: true) } } label: {
                Text("Weekly schedule unavailable · Retry").font(.footnote).foregroundStyle(.secondary).frame(minHeight: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint(error)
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
