import SwiftUI
import AnimeCore

/// Both libraries on one wall: anime from AniList, manga and novels from MangaBaka.
struct CombinedLibraryView: View {
    @ObservedObject var page: LibraryPageState
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var reading: MangaBakaStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var mangaReading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.scenePhase) private var scene
    private var layout = SeriesLayoutChoice(.libraryAll)
    private var posterWidth = SeriesListPosterWidth()
    @AppStorage("combined.library.sort") private var sortValue = ReadingLibrarySort.title.rawValue
    @AppStorage("combined.library.ascending") private var ascending = true
    @AppStorage(CoverDetails.key(.libraryAll)) private var savedDetails = ""
    @State private var dubProgress: [Int: LibraryDubProgress] = [:]
    @State private var now = Date()
    private static let statuses: [CombinedLibraryStatus] = [.active, .all, .planned, .completed, .paused, .dropped]
    init(page: LibraryPageState) { self.page = page }

    @Environment(\.libraryStyle) private var style
    /// The iPhone's shelves hold every list.
    private var status: CombinedLibraryStatus { style == .shelves ? .all : page.combined }
    private var showsShelves: Bool { style == .shelves && page.query.isEmpty }
    private var loading: Bool { (anime.isSignedIn && anime.loadingLibrary) || (reading.connected && reading.loadingLibrary) }
    private var error: Bool { (anime.isSignedIn && anime.libraryError != nil) || (reading.connected && reading.libraryError != nil) }
    private var connected: Bool { anime.isSignedIn && reading.connected }

    private func merged(query: String, status: CombinedLibraryStatus) -> [CombinedLibraryItem] {
        CombinedLibraryItem.merge(anime: anime.isSignedIn ? anime.entries : [], reading: reading.connected ? reading.library : [],
                                  includeAdult: anime.includeAdult, query: query, status: status, contentFilter: anime.mangaBakaContent)
    }
    private var shown: [CombinedLibraryItem] {
        (ReadingLibrarySort(rawValue: sortValue) ?? .title).sorted(merged(query: page.query, status: status), ascending: ascending)
    }

    var body: some View {
        let values = shown
        let firstLoad = loading && values.isEmpty && page.query.isEmpty
        let covers = layout.isGrid && !error && (firstLoad || !values.isEmpty)
        let lists = LibraryLists(choices: choices, chosen: status.rawValue, choose: { page.combined = CombinedLibraryStatus(rawValue: $0) ?? .active }, searchIdentifier: "combined-library-search")
        LibraryPage(page: page, startsWithCovers: covers, identifier: "combined-library", list: status.rawValue, lists: lists, loading: loading && !firstLoad,
                    refresh: { await refreshLibrary() }) { viewport in
            content(values, lists: lists, firstLoad: firstLoad, viewport: viewport)
        } bar: {
            LibraryBar(page: page, lists: lists) { LibraryUndoMessage() }
        }
        .environment(\.showsListStatus, status == .all && !showsShelves)
        .onChange(of: page.request, initial: true) { _, request in
            guard request == .sync else { return }
            page.request = nil
            Task { await refreshLibrary() }
        }
        .task(id: "\(reading.connected)-\(reading.connectionID)-\(reading.revision)") { await loadReading() }
        .task(id: "\(anime.isSignedIn)-\(anime.entries.count)") { await loadDubs() }
        .task(id: dubs.revision) { applyDubs() }
        .task(id: "\(anime.isSignedIn)-\(scene)") {
            guard scene == .active else { return }
            while !Task.isCancelled {
                now = Date()
                await anime.refreshLibraryIfNeeded(now: now)
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }
    private var choices: [LibraryBarChoice] {
        guard anime.isSignedIn || reading.connected else { return [] }
        let all = merged(query: "", status: .all), counts = Dictionary(grouping: all, by: \.status).mapValues(\.count)
        return Self.statuses.map { status in
            LibraryBarChoice(id: status.rawValue, title: status == .all ? "Everything" : status.label, count: status == .all ? all.count : counts[status] ?? 0,
                             identifier: "combined-library-status-" + status.rawValue)
        }
    }

    @ViewBuilder private func content(_ values: [CombinedLibraryItem], lists: LibraryLists, firstLoad: Bool, viewport: SpotlightViewport) -> some View {
        if error {
            LibraryColumn {
                if anime.isSignedIn, let message = anime.libraryError { NoticeView(message: message) { Task { await anime.reloadLibrary() } } }
                if reading.connected, let message = reading.libraryError { NoticeView(message: message) { Task { await loadReading(refresh: true) } } }
            }.padding(.vertical, 14)
        }
        if firstLoad && layout.isGrid { CoverWallPlaceholder(collection: .libraryAll, viewport: viewport) }
        else if firstLoad { ProgressView("Loading your stories…").frame(maxWidth: .infinity).padding(.vertical, 60) }
        else if values.isEmpty { if !loading && !error { empty } }
        else if showsShelves {
            let groups = Dictionary(grouping: values, by: \.status)
            let shelves = lists.shelves(first: page.combined.rawValue) { id -> [CombinedLibraryItem] in
                guard let status = CombinedLibraryStatus(rawValue: id) else { return [] }
                return status == .all ? values : groups[status] ?? []
            }
            LibraryShelves(shelves: shelves, section: .all, everything: page.combined == .all ? nil : lists.choices.first { $0.id == "all" }) { item, place in tile(item, place: place) }
            if !connected { connect.padding(.horizontal, Spotlight.margin).padding(.top, 22) }
        } else if layout.isGrid {
            CoverWall(values, collection: .libraryAll, width: viewport.width, underHeader: !error, identifier: "combined-library-grid",
                      extraIndex: connected ? nil : values.count) { item, place in tile(item, place: place) } extra: { place in
                Button { page.request = .settings } label: {
                    CoverWallNotice(title: connectTitle, action: "Connect", symbol: "person.crop.circle.badge.plus", tint: Theme.accent, place: place)
                }.buttonStyle(.plain).accessibilityIdentifier("combined-connect")
            }
        } else {
            LibraryColumn {
                if !connected { connect }
                rows(values, width: min(viewport.width, 1040) - Spotlight.margin * 2)
            }.padding(.top, 14)
        }
        if !values.isEmpty {
            LibraryFootnotes {
                AutomaticPageFooter(cursor: reading.library.count,
                    ready: reading.connected && reading.hasMoreLibrary && !reading.loadingLibrary && reading.libraryError == nil) {
                    await loadReading()
                }.id(reading.connectionID)
                if let notice = dubs.notice { Text(notice) }
                Text("Anime progress syncs with AniList. Reading progress syncs with MangaBaka.")
            }
        }
    }
    @ViewBuilder private var empty: some View {
        if !anime.isSignedIn && !reading.connected {
            LibraryEmpty(title: "All your stories in one place", symbol: "books.vertical",
                         detail: "Connect AniList for anime and MangaBaka for manga and novels. What you save from sources is under Local.") { connect }
        } else if !page.query.isEmpty {
            LibraryEmpty(title: "No matching titles", symbol: "magnifyingglass", detail: "Try another title or list.") {
                if status != .all { LibraryLookWider(title: "Look in Everything") { page.combined = .all } }
            }
        } else {
            LibraryEmpty(title: "Nothing here yet", symbol: "books.vertical", detail: "Choose another list, or add a title from Explore.") { if !connected { connect } }
        }
    }
    private var connectTitle: String {
        !anime.isSignedIn && !reading.connected ? "Connect your libraries" : !anime.isSignedIn ? "Add your AniList library" : "Add your MangaBaka library"
    }
    private var connect: some View {
        Button { page.request = .settings } label: { Label(connectTitle, systemImage: "person.crop.circle.badge.plus") }.buttonStyle(.bordered)
            .accessibilityIdentifier("combined-connect")
    }

    // MARK: Titles

    /// Each title looks the way it does in its own part of the library.
    @ViewBuilder private func tile(_ item: CombinedLibraryItem, place: CoverWallPlace) -> some View {
        let details = CoverDetails(.libraryAll, saved: savedDetails)
        switch item {
        case .anime(let entry):
            if let media = entry.media {
                LibraryAnimeCover(entry: entry, anime: media, dub: dubProgress[media.id], airing: airing(media, entry: entry), now: now, place: place, details: details, saysKind: true)
            }
        case .reading(let entry):
            if let series = entry.series {
                LibraryReadingCover(entry: entry, series: series, place: place, details: details, saysKind: true, identifier: "combined-entry-" + item.id)
            }
        }
    }
    private func rows(_ values: [CombinedLibraryItem], width: CGFloat) -> some View {
        SeriesList(items: values, identifier: "combined-library-list") { item in
            switch item {
            case .anime(let entry):
                if let media = entry.media { LibraryAnimeRow(entry: entry, anime: media, dub: dubProgress[media.id], posterWidth: posterWidth.width(in: width)) }
            case .reading(let entry):
                if let series = entry.series {
                    NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
                        MangaBakaLibraryRow(entry: entry, series: series, posterWidth: posterWidth.width(in: width)).accessibilityIdentifier("combined-title-" + item.id)
                    }.buttonStyle(.plain).accessibilityIdentifier("combined-entry-" + item.id).contextMenu { MangaLibrarySourceMenu(series: series) }
                }
            }
        }
    }
    private func airing(_ media: Anime, entry: LibraryEntry) -> LibraryAiringProgress? {
        LibraryAiringProgress(anime: media, watched: entry.progressValue, source: .broadcast, now: now)
    }

    // MARK: Loading

    /// Pull to refresh: both lists update in place, then the shown titles'
    /// covers and the reading titles' linked sources are checked.
    private func refreshLibrary() async {
        let before = anime.entries
        async let watched: Void = anime.reloadLibrary(silent: true)
        async let books: Void = loadReading(refresh: true)
        _ = await (watched, books)
        guard !Task.isCancelled else { return }
        var covers: [URL] = [], series: [MangaBakaSeries] = []
        for item in shown {
            switch item {
            case .anime(let entry): if let url = entry.media?.coverURL { covers.append(url) }
            case .reading(let entry):
                if let value = entry.series { series.append(value); if let url = value.coverURL { covers.append(url) } }
            }
        }
        LibraryRefreshCenter.shared.check(
            sources: LibraryRefreshCenter.sources(for: series, account: reading, links: links, reading: mangaReading),
            covers: covers, listSummary: LibraryRefreshCenter.newEpisodes(before: before, after: anime.entries),
            listFailed: error, extensions: extensions, reading: mangaReading)
    }
    /// Dub badges and counts, the same as in Anime.
    private func loadDubs(refresh: Bool = false) async {
        guard anime.isSignedIn, !anime.entries.isEmpty else { applyDubs(); return }
        await dubs.load(using: anime.dubs, refresh: refresh)
        guard !Task.isCancelled else { return }
        applyDubs()
    }
    private func applyDubs() {
        let known = Dictionary(anime.entries.compactMap { $0.media.map { ($0.id, $0) } }, uniquingKeysWith: { first, _ in first })
        dubProgress = dubs.loaded ? known.mapValues { LibraryDubProgress(anime: $0, snapshot: dubs.snapshot, index: dubs.index) } : [:]
    }
    private func loadReading(refresh: Bool = false) async {
        guard reading.connected else { return }
        let connection = reading.connectionID
        // Home may already own the first page. Finish that request before
        // asking the shared store to complete pagination, without duplicating it.
        if reading.loadingLibrary {
            for await loading in reading.$loadingLibrary.values {
                guard !Task.isCancelled, connection == reading.connectionID else { return }
                if !loading { break }
            }
        }
        guard !Task.isCancelled, reading.connected, connection == reading.connectionID else { return }
        await reading.loadCompleteLibrary(state: nil, refresh: refresh)
    }
}
