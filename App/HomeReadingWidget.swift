import SwiftUI
import AnimeCore

/// A series to go back to: one read here, with its MangaBaka series when it is
/// linked, or one only tracked on MangaBaka.
enum HomeReadingItem: Identifiable {
    case record(MangaReadingRecord, HomeBookLink?), tracked(MangaBakaLibraryEntry, MangaBakaSeries)
    var id: String { switch self { case .record(let record, _): return record.id; case .tracked(let entry, _): return "mangabaka-\(entry.id)" } }
    var artwork: HomeArtwork { switch self { case .record(let record, let linked): return linked?.series.map(HomeArtwork.series) ?? .source(record.title); case .tracked(_, let series): return .series(series) } }
    var title: String { switch self { case .record(let record, _): return record.title.manga.title; case .tracked(_, let series): return series.displayTitle } }
    var source: String { switch self { case .record(let record, _): return record.title.source.name; case .tracked: return "MangaBaka" } }
    /// Set for a source title whose MangaBaka page opens instead of the source's.
    var link: MangaSourceLink? { if case .record(_, let linked) = self { return linked?.link }; return nil }
    private var position: MangaReadingPosition? {
        guard case .record(let record, _) = self else { return nil }
        return record.lastChapterURL.flatMap { record.position(for: $0) }
    }
    var chapter: String {
        if case .tracked(let entry, _) = self { return "Ch. " + (entry.chapter ?? 0).formatted() }
        return position?.chapterName ?? "Start reading"
    }
    var page: String? { position.flatMap { $0.pageCount > 0 ? "p. \($0.pageIndex + 1)/\($0.pageCount)" : nil } }
    var pageWords: String? { position.flatMap { $0.pageCount > 0 ? "page \($0.pageIndex + 1) of \($0.pageCount)" : nil } }
    /// A chapter was opened here, so there is a place to go back to.
    var started: Bool { position != nil }
    var finished: Bool { position?.completed == true }
    var detail: String { [chapter, page].compactMap { $0 }.joined(separator: " · ") }
    /// Through the chapter that is open.
    var progress: Double? {
        guard let position, position.pageCount > 0 else { return nil }
        return position.completed ? 1 : Double(position.pageIndex + 1) / Double(position.pageCount)
    }

    /// What was read here, latest first, then what is only followed on MangaBaka.
    @MainActor static func items(reading: MangaReadingStore, books: MangaBakaStore, links: MangaSourceLinkStore, extensions: MangaExtensionStore,
                                 anime: AppStore, records: LinkedSeriesRecords, limit: Int) -> [HomeReadingItem] {
        // Their covers and links together, so none changes a moment after it appears.
        guard !links.loading, !books.restoring, records.ready else { return [] }
        let recent = HomeRecentReading.records(reading: reading, extensions: extensions, preferences: anime, limit: limit)
        let linked = HomeBookLinks(reading: reading, books: books, links: links, filter: anime.mangaBakaContent, records: records.records)
        let items = recent.map { HomeReadingItem.record($0, linked.link($0.title)) }
        let resumed = Set(recent.map { $0.title.id }), opened = Set(items.compactMap { $0.link?.library.seriesID })
        let tracked = books.library.map { books.entries[$0.id] ?? $0 }.lazy.compactMap { entry -> HomeReadingItem? in
            guard ["reading", "rereading"].contains(entry.state), let series = entry.series,
                  series.isVisible(contentFilter: anime.mangaBakaContent), !opened.contains(series.id) else { return nil }
            if let target = books.sourceLinkTarget(for: series), let link = links.link(for: target), resumed.contains(link.title.id) { return nil }
            return .tracked(entry, series)
        }.prefix(max(0, limit - recent.count))
        return items + Array(tracked)
    }
    /// Chapters after the last one read, by record. Chapter lists can be long,
    /// so they are compared off the main thread.
    static func newCounts(_ records: [MangaReadingRecord]) async -> [String: Int] {
        await Task.detached(priority: .utility) {
            records.reduce(into: [String: Int]()) { result, record in
                if let count = HomeReadingContent.newCount(record), count > 0 { result[record.id] = count }
            }
        }.value
    }
}

/// Continue reading: opens the chapter and page each series was left on, or the
/// MangaBaka page of a linked one, which has its chapters and place.
struct HomeReadingWidget: View {
    static let sourceKey = "home.reading.showsSource.v1"
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var sourceLinks: MangaSourceLinkStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(HomeReadingWidget.sourceKey) private var showsSource = true
    @ObservedObject private var records = LinkedSeriesRecords.shared
    let limit: Int
    @State private var fresh: [String: Int] = [:]

    private var items: [HomeReadingItem] {
        HomeReadingItem.items(reading: reading, books: books, links: sourceLinks, extensions: extensions, anime: anime, records: records, limit: limit)
    }
    var body: some View {
        let items = self.items
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: HomeSection.reading.title) {
                HomeMoreButton(label: "Reading history", title: "History") { navigation.openReadingHistory() }
                    .accessibilityIdentifier("home-reading-see-history")
            }
            if items.isEmpty {
                if reading.loading || sourceLinks.loading || !records.ready || books.restoring || books.loadingLibrary || (!reading.state.records.isEmpty && extensions.loading) {
                    HomeRowPlaceholder(height: visuals.value(104, 144))
                } else {
                    HomeWidgetEmpty(symbol: "book", title: "Your next chapter is waiting.", detail: "Read from a source to see your saved place here.")
                }
            } else if textSize.isAccessibilitySize { list(items) }
            else {
                switch style {
                case .featured:
                    if let first = items.first { link(first) { HomeReadingFeature(item: first, fresh: fresh[first.id], showsSource: showsSource) } }
                    if items.count > 1 { shelf(Array(items.dropFirst())) }
                case .carousel: shelf(items)
                case .grid:
                    LazyVGrid(columns: homeGridColumns(visuals, layout), spacing: 14) {
                        ForEach(items) { item in link(item) { tile(item, width: nil) } }
                    }
                case .list: list(items)
                }
            }
        }.animation(AppMotion.content(reduceMotion), value: items.map(\.id))
            .task(id: "\(reading.state.revision)-\(items.map(\.id))") { await countNew(items) }
            .linkedSeriesRecords(items.compactMap { $0.link?.library.seriesID }, api: books.api)
    }
    private func link<Label: View>(_ item: HomeReadingItem, @ViewBuilder label: () -> Label) -> some View {
        Group {
            switch item {
            case .record(let record, let linked):
                if let linked {
                    NavigationLink(value: LinkedSeriesRoute(link: linked.link), label: label)
                        .contextMenu { NavigationLink(value: MangaTitleRoute(title: record.title, resume: true)) { SwiftUI.Label("Continue reading", systemImage: "book.fill") } }
                        .accessibilityIdentifier("home-read-" + record.id)
                } else {
                    NavigationLink(value: MangaTitleRoute(title: record.title, resume: true), label: label).accessibilityIdentifier("home-read-" + record.id)
                }
            case .tracked(let entry, let series):
                NavigationLink(value: MangaBakaSeriesRoute(series: series), label: label).accessibilityIdentifier("home-reading-library-\(entry.id)")
            }
        }.buttonStyle(.plain)
    }
    private func tile(_ item: HomeReadingItem, width: CGFloat?) -> some View {
        HomePosterTile(artwork: item.artwork, title: item.title, detail: item.detail, note: showsSource ? item.source : nil,
                       progress: item.progress, badge: fresh[item.id].map { "\($0) new" }, badgeColor: .blue, width: width)
    }
    private func shelf(_ items: [HomeReadingItem]) -> some View {
        HomeShelf { ForEach(items) { item in link(item) { tile(item, width: visuals.poster(layout)) } } }
    }
    private func list(_ items: [HomeReadingItem]) -> some View {
        HomeRows(items: items) { item in
            link(item) {
                HomeCompactRow(artwork: item.artwork, title: item.title, detail: item.detail, note: showsSource ? item.source : nil, progress: item.progress) {
                    if let count = fresh[item.id] { HomePill(text: "\(count) new", color: .blue, onArtwork: false) }
                }
            }
        }
    }
    private func countNew(_ items: [HomeReadingItem]) async {
        let counts = await HomeReadingItem.newCounts(items.compactMap { item in if case .record(let record, _) = item { return record }; return nil })
        if !Task.isCancelled, counts != fresh { fresh = counts }
    }
}

/// The records behind Continue reading, wherever it is shown.
@MainActor enum HomeRecentReading {
    static func records(reading: MangaReadingStore, extensions: MangaExtensionStore, preferences: AppStore, limit: Int) -> [MangaReadingRecord] {
        guard !extensions.loading else { return [] }
        let mature = preferences.mangaBakaContent.allowsMatureSources
        let shown = reading.state.records.filter { record in
            guard record.lastReadAt != nil else { return false }
            return mature || !(record.title.source.adult || extensions.installed(record.title.source.extensionID)?.descriptor.adult == true)
        }.sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }
        return Array(reading.onePerSeries(shown).prefix(limit))
    }
}

/// The last series read, on its cover's own colour.
private struct HomeReadingFeature: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    let item: HomeReadingItem
    let fresh: Int?
    let showsSource: Bool
    @State private var accent: PosterAccent?
    var body: some View {
        let tint = (accent ?? item.artwork.accent ?? .fallback).backdrop.color
        HStack(spacing: 14) {
            HomeCover(artwork: item.artwork, width: visuals.poster(layout) * 0.78, cornerRadius: 10).shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 6) {
                if let fresh { HomePill(text: "\(fresh) new chapter\(fresh == 1 ? "" : "s")", color: .blue) }
                Text(item.title).wideText(18).lineLimit(2)
                Text(item.chapter).font(.subheadline).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                HStack(spacing: 6) {
                    if let page = item.page { Text(page).monospacedDigit() }
                    if showsSource { Text(item.source).lineLimit(1) }
                }.font(.caption).foregroundStyle(.white.opacity(0.7))
                if let progress = item.progress { HomeProgressBar(value: progress, tint: .white) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "book.fill").font(.subheadline.weight(.bold)).foregroundStyle(Theme.onAccent)
                .frame(width: 44, height: 44).background(Theme.accent, in: Circle()).accessibilityHidden(true)
        }.foregroundStyle(.white).multilineTextAlignment(.leading).padding(14)
            .background(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .task(id: item.artwork.key) {
                guard case .record = item else { return }
                accent = await SpotlightColor.find(item.artwork, extensions: extensions)
            }
    }
}

/// Saved series with chapters after the last one read, from lists already on the device.
struct HomeNewChaptersWidget: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var sourceLinks: MangaSourceLinkStore
    @ObservedObject private var records = LinkedSeriesRecords.shared
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.dynamicTypeSize) private var textSize
    let limit: Int
    @State private var items: [HomeNewChapters] = []
    @State private var ready = false
    private var shown: [HomeNewChapters] {
        let mature = anime.mangaBakaContent.allowsMatureSources
        return Array(items.filter { mature || !($0.record.title.source.adult || extensions.installed($0.record.title.source.extensionID)?.descriptor.adult == true) }.prefix(limit))
    }
    var body: some View {
        let shown = self.shown
        let total = shown.reduce(0) { $0 + $1.count }
        let links = HomeBookLinks(reading: reading, books: books, links: sourceLinks, filter: anime.mangaBakaContent, records: records.records)
        let linked = Dictionary(shown.compactMap { item in links.link(item.record.title).map { (item.id, $0) } }, uniquingKeysWith: { first, _ in first })
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: HomeSection.newChapters.title, detail: total > 0 ? "\(total) to read in your saved series" : nil) {
                HomeMoreButton(label: "New chapters, see saved series") { navigation.openSavedSeries() }
            }
            if shown.isEmpty {
                if !ready || reading.loading { HomeRowPlaceholder(height: 104) }
                else { HomeWidgetEmpty(symbol: "checkmark.circle", title: "You're up to date.", detail: "New chapters of saved series you've started appear here after a refresh.") }
            } else if style == .list || textSize.isAccessibilitySize {
                HomeRows(items: shown) { item in
                    link(item, linked[item.id]) {
                        HomeCompactRow(artwork: artwork(item, linked[item.id]), title: item.record.title.manga.title, detail: item.record.chapterDigest?.latestName ?? "", note: age(item)) {
                            HomePill(text: "\(item.count) new", color: .blue, onArtwork: false)
                        }
                    }
                }
            } else if style == .grid {
                LazyVGrid(columns: homeGridColumns(visuals, layout), spacing: 14) { ForEach(shown) { item in link(item, linked[item.id]) { tile(item, linked[item.id], width: nil) } } }
            } else {
                HomeShelf { ForEach(shown) { item in link(item, linked[item.id]) { tile(item, linked[item.id], width: visuals.poster(layout)) } } }
            }
        }.task(id: "\(reading.state.revision)-\(reading.loading)") {
            guard !reading.loading else { return }
            let records = reading.onePerSeries(reading.state.records.filter(\.saved))
            let found = await Task.detached(priority: .utility) { HomeReadingContent.newChapters(records) }.value
            if !Task.isCancelled { items = found; ready = true }
        }
        .linkedSeriesRecords(shown.compactMap { linked[$0.id]?.link.library.seriesID }, api: books.api)
    }
    /// "Ch. 41": the count comes first, and a cover is narrow.
    private func shortChapter(_ name: String) -> String { name.hasPrefix("Chapter ") ? "Ch. " + name.dropFirst(8) : name }
    private func age(_ item: HomeNewChapters) -> String? { item.date.map { $0.formatted(.relative(presentation: .named)) } }
    private func artwork(_ item: HomeNewChapters, _ linked: HomeBookLink?) -> HomeArtwork { linked?.series.map(HomeArtwork.series) ?? .source(item.record.title) }
    private func tile(_ item: HomeNewChapters, _ linked: HomeBookLink?, width: CGFloat?) -> some View {
        HomePosterTile(artwork: artwork(item, linked), title: item.record.title.manga.title,
                       detail: ["\(item.count) new", (item.record.chapterDigest?.latestName).map(shortChapter)].compactMap { $0 }.joined(separator: " · "), note: age(item), width: width)
    }
    private func link<Label: View>(_ item: HomeNewChapters, _ linked: HomeBookLink?, @ViewBuilder label: @escaping () -> Label) -> some View {
        SavedSeriesLink(title: item.record.title, link: linked?.link, label: label).buttonStyle(.plain).accessibilityIdentifier("home-new-chapters-" + item.id)
    }
}
