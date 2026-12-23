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
        VStack(alignment: .leading, spacing: 10) {
            HomeWidgetHeader(title: section.title) {
                HomeMoreButton(label: section.title + ", open library") { navigation.openAccountLibrary(.aniList) }
            }
            switch section {
            case .libraryStats: stats
            case .planned: plannedShelf
            case .randomPick: randomPick
            default: EmptyView()
            }
        }
    }
    /// Four numbers on one strip, or two by two when the space is narrow.
    private var stats: some View {
        let columns = textSize.isAccessibilitySize ? 1 : (visuals.pageWidth < 320 ? 2 : 4)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: 12) {
            stat("Watching", count: entries.filter { $0.status == .watching || $0.status == .rewatching }.count, color: .yellow)
            stat("Completed", count: entries.filter { $0.status == .completed }.count, color: .green)
            stat("Planned", count: planned.count, color: .blue)
            stat("Reading", count: visibleBooks.filter { ["reading", "rereading"].contains($0.state) }.count, color: .purple)
        }.padding(.vertical, 14).background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(Theme.border) }
    }
    private func stat(_ title: String, count: Int, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(count, format: .number).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
    @ViewBuilder private var plannedShelf: some View {
        let shown = Array(planned.compactMap(\.media).prefix(limit))
        if shown.isEmpty {
            HomeWidgetEmpty(symbol: "bookmark", title: "Your next favorites go here.", detail: "Add titles to Plan to watch in AniList or your library.")
        } else if style == .list || textSize.isAccessibilitySize {
            HomeRowPanel(items: shown) { value in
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
                    Image(systemName: "shuffle").font(.headline).foregroundStyle(Theme.accent).frame(width: 40, height: 40)
                        .background(Theme.accent.opacity(0.14), in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(candidates.count < 2).accessibilityLabel("Another pick").accessibilityIdentifier("home-shuffle-pick")
            }.padding(12).background {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.surface)
                if let tint = PosterAccent(hex: value.coverImage?.color)?.color {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(LinearGradient(colors: [tint.opacity(0.30), .clear], startPoint: .leading, endPoint: .trailing))
                }
            }.onAppear { if pickedID == nil { pickedID = candidates.randomElement()?.id } }
        } else {
            HomeWidgetEmpty(symbol: "shuffle", title: "Save a few possibilities.", detail: "Shuffle picks from your planned titles with confirmed aired episodes.")
        }
    }
}

/// Chapters and episodes finished in the last week, as seven small bars.
struct HomeActivityWidget: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @State private var activity: HomeActivity?
    private var finished: Int { playback.progress.values.reduce(0) { $0 + ($1.finished ? 1 : 0) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HomeWidgetHeader(title: "This week") {
                HomeMoreButton(label: "Reading history", symbol: "clock.arrow.circlepath") { navigation.openReadingHistory() }
            }
            let value = activity ?? HomeActivity(records: [], playback: [:])
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    total(value.chapters, "chapter", .purple); total(value.episodes, "episode", .orange)
                }.fixedSize()
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(value.days) { day in
                        VStack(spacing: 4) {
                            VStack(spacing: 1) {
                                Spacer(minLength: 0)
                                bar(day.episodes, of: value.busiest, .orange); bar(day.chapters, of: value.busiest, .purple)
                                if day.total == 0 { Capsule().fill(Color.primary.opacity(0.12)).frame(height: 3) }
                            }.frame(height: 44)
                            Text(day.date, format: .dateTime.weekday(.narrow)).font(.caption2).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity)
                    }
                }.accessibilityHidden(true)
            }.padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(Theme.border) }
                .accessibilityElement(children: .combine)
        }.task(id: "\(reading.state.revision)-\(finished)-\(Calendar.current.startOfDay(for: .now))") {
            let records = reading.state.records, watched = playback.progress
            let value = await Task.detached(priority: .utility) { HomeActivity(records: records, playback: watched) }.value
            if !Task.isCancelled { activity = value }
        }
    }
    private func total(_ count: Int, _ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(count)").font(.system(.headline, design: .rounded, weight: .bold)).monospacedDigit()
            Text(count == 1 ? name : name + "s").font(.caption).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private func bar(_ count: Int, of busiest: Int, _ color: Color) -> some View {
        if count > 0, busiest > 0 { RoundedRectangle(cornerRadius: 2).fill(color).frame(height: max(3, 40 * CGFloat(count) / CGFloat(busiest))) }
    }
}

struct HomeWidgetEmpty: View {
    @Environment(\.homeVisuals) private var visuals
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol).font(visuals.iconFont).foregroundStyle(Theme.accent).frame(width: visuals.value(26, 40))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).companionPanel(padding: 14)
    }
}
