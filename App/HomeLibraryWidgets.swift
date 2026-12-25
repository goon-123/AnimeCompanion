import SwiftUI
import AnimeCore

struct HomeLibraryWidget: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.dynamicTypeSize) private var textSize
    let section: HomeSection
    let limit: Int
    @State private var pickedID: Int?
    private var entries: [LibraryEntry] { anime.isSignedIn ? HomeLibraryContent.unique(anime.visibleEntries) : [] }
    private var planned: [LibraryEntry] { HomeLibraryContent.planned(entries) }
    private var candidates: [Anime] { HomeLibraryContent.shuffleCandidates(entries) }
    private var visibleBooks: [MangaBakaLibraryEntry] {
        guard books.connected else { return [] }
        var seen = Set<Int>()
        return books.library.map { books.entries[$0.id] ?? $0 }.filter {
            guard let series = $0.series else { return false }
            return series.isVisible(contentFilter: anime.mangaBakaContent) && seen.insert($0.id).inserted
        }
    }
    var body: some View {
        if section == .libraryStats { stats }
        else {
            VStack(alignment: .leading, spacing: 14) {
                heading
                if section == .planned { plannedShelf } else { randomPick }
            }
        }
    }
    private var heading: some View {
        HomeWidgetHeader(title: section.title) {
            HomeMoreButton(label: section.title + ", open library", title: "Library") { navigation.openAccountLibrary(.aniList) }
        }
    }
    /// Four numbers on one line, or two by two when the space is narrow. They
    /// need no heading, except beside another widget.
    private var stats: some View {
        let columns = textSize.isAccessibilitySize ? 1 : (visuals.pageWidth < 320 ? 2 : 4)
        return VStack(alignment: .leading, spacing: 18) {
            if visuals.shared { heading } else { HomeLine() }
            Button { navigation.openAccountLibrary(.aniList) } label: {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: columns), alignment: .leading, spacing: 16) {
                    SpotlightFigure(value: entries.filter { $0.status == .watching || $0.status == .rewatching }.count, label: "Watching", color: Spotlight.watching)
                    SpotlightFigure(value: visibleBooks.filter { ["reading", "rereading"].contains($0.state) }.count, label: "Reading", color: Spotlight.reading)
                    SpotlightFigure(value: planned.count, label: "Planned", color: Spotlight.planned)
                    SpotlightFigure(value: entries.filter { $0.status == .completed }.count, label: "Finished", color: Spotlight.finished)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Opens your library").accessibilityIdentifier("home-library-numbers")
        }
    }
    @ViewBuilder private var plannedShelf: some View {
        let shown = Array(planned.compactMap(\.media).prefix(limit))
        if shown.isEmpty {
            HomeWidgetEmpty(symbol: "bookmark", title: "Your next favorites go here.", detail: "Add titles to Plan to watch in AniList or your library.")
        } else if style == .list || textSize.isAccessibilitySize {
            HomeRows(items: shown) { value in
                AnimeLink(id: value.id) { HomeCompactRow(artwork: .anime(value), title: value.displayTitle, detail: plannedDetail(value)) }.buttonStyle(.plain)
            }
        } else if style == .grid {
            LazyVGrid(columns: homeGridColumns(visuals, layout), spacing: 14) { ForEach(shown) { plannedTile($0, width: nil) } }
        } else {
            HomeShelf { ForEach(shown) { plannedTile($0, width: visuals.poster(layout)) } }
        }
    }
    private func plannedDetail(_ value: Anime) -> String {
        if value.status == "NOT_YET_RELEASED" { return "Not yet aired" }
        return value.episodes.map { $0 == 1 ? "1 episode" : "\($0) episodes" } ?? "Saved for later"
    }
    private func plannedTile(_ value: Anime, width: CGFloat?) -> some View {
        AnimeLink(id: value.id) { HomePosterTile(artwork: .anime(value), title: value.displayTitle, detail: plannedDetail(value), width: width) }.buttonStyle(.plain)
    }
    @ViewBuilder private var randomPick: some View {
        if let value = candidates.first(where: { $0.id == pickedID }) ?? candidates.first {
            HStack(spacing: 4) {
                AnimeLink(id: value.id) { HomeCompactRow(artwork: .anime(value), title: value.displayTitle, detail: "From your plan-to-watch list") }.buttonStyle(.plain)
                Button { pickedID = candidates.filter { $0.id != value.id }.randomElement()?.id } label: {
                    Image(systemName: "shuffle").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(candidates.count < 2).accessibilityLabel("Another pick").accessibilityIdentifier("home-shuffle-pick")
            }.padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 12).panelBackground(20)
                .onAppear { if pickedID == nil { pickedID = candidates.randomElement()?.id } }
        } else {
            HomeWidgetEmpty(symbol: "shuffle", title: "Save a few possibilities.", detail: "Shuffle picks from your planned titles with confirmed aired episodes.")
        }
    }
}

/// Episodes and chapters finished in the last seven days, day by day.
struct HomeActivityWidget: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var activity: HomeActivity?
    private static let height: CGFloat = 96
    private var finished: Int { playback.progress.values.reduce(0) { $0 + ($1.finished ? 1 : 0) } }
    var body: some View {
        let value = activity ?? HomeActivity(records: [], playback: [:]), large = textSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 26))
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "Your last seven days") {
                HomeMoreButton(label: "Reading history", title: "History") { navigation.openReadingHistory() }
            }
            layout {
                VStack(alignment: .leading, spacing: 0) {
                    SpotlightFigure(value: value.episodes, label: value.episodes == 1 ? "episode" : "episodes", color: Spotlight.episodes, size: 58, inline: true)
                    SpotlightFigure(value: value.chapters, label: value.chapters == 1 ? "chapter" : "chapters", color: Spotlight.chapters, size: 58, inline: true)
                }.fixedSize(horizontal: !large, vertical: true)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(value.days) { day in column(day, busiest: value.busiest).frame(maxWidth: .infinity) }
                }.frame(maxWidth: 360)
            }
        }.task(id: "\(reading.state.revision)-\(finished)-\(Calendar.current.startOfDay(for: .now))") {
            let records = reading.state.records, watched = playback.progress
            let value = await Task.detached(priority: .utility) { HomeActivity(records: records, playback: watched) }.value
            if !Task.isCancelled { activity = value }
        }
    }
    private func column(_ day: HomeActivity.Day, busiest: Int) -> some View {
        VStack(spacing: 7) {
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if day.total == 0 { Capsule().fill(Color.primary.opacity(0.2)).frame(width: 13, height: 3) }
                if day.episodes > 0 { bar(day.episodes, of: busiest, Spotlight.episodes, top: true) }
                if day.chapters > 0 { bar(day.chapters, of: busiest, Spotlight.chapters, top: day.episodes == 0) }
            }.frame(height: Self.height)
            Text(day.date, format: .dateTime.weekday(.narrow)).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
            .accessibilityValue("\(day.episodes) episode\(day.episodes == 1 ? "" : "s"), \(day.chapters) chapter\(day.chapters == 1 ? "" : "s")")
    }
    private func bar(_ count: Int, of busiest: Int, _ color: Color, top: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: top ? 4 : 0, topTrailingRadius: top ? 4 : 0, style: .continuous).fill(color)
            .frame(width: 13, height: max(4, (Self.height - 2) * CGFloat(count) / CGFloat(max(1, busiest))))
    }
}
