import SwiftUI
import AnimeCore

private struct DiscoveryRequestKey: Hashable { let filters: DiscoveryFilters; let includeAdult: Bool }

struct DiscoveryBrowseView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @EnvironmentObject private var dubFilters: DiscoveryFilterStore
    private var layoutChoice = SeriesLayoutChoice(.animeBrowse)
    private var layout: String { layoutChoice.mode.rawValue }
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.animeSplitPresentation) private var usesSplit
    @Environment(\.stackNavigator) private var navigator
    private var posters = PosterPreferences(.explore)
    @State private var showDisplay = false
    @State private var showDubFilters = false
    /// iPhone's one page of filters.
    @State private var showFilters = false
    let category: DiscoveryCategory
    let selection: SeasonSelection
    var titleOverride: String? = nil
    /// The formats the page opened with; Reset goes back to them.
    private let initialFormats: [String]
    /// What the page opened with, without its search: iPhone's Clear goes back to it.
    private let opening: DiscoveryFilters
    @State private var filters: DiscoveryFilters
    @State private var results: [Anime] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var loading = false
    @State private var loadingMore = false
    @State private var scanning = false
    @State private var scanID = UUID()
    @State private var error: String?
    @State private var paginationError: String?
    @State private var requestID = UUID()
    @State private var loadedFilters: DiscoveryFilters?
    @State private var loadedAdult: Bool?
    @State private var paginationVisible = false
    @State private var paginationPaused = false
    @State private var paginationScheduled = false
    @FocusState private var searching: Bool

    init(category: DiscoveryCategory, selection: SeasonSelection = .current(), titleOverride: String? = nil, initialGenre: String? = nil, initialFormats: [String] = [], initialQuery: String = "") {
        self.category = category; self.selection = selection; self.titleOverride = titleOverride
        self.initialFormats = initialFormats
        var initial = initialGenre.map { DiscoveryFilters(genre: $0) } ?? Self.start(category, selection, initialFormats)
        opening = initial
        initial.search = initialQuery
        _filters = State(initialValue: initial)
    }
    private static func start(_ category: DiscoveryCategory, _ selection: SeasonSelection, _ formats: [String]) -> DiscoveryFilters {
        formats.isEmpty ? DiscoveryFilters(category: category, selection: selection) : DiscoveryFilters(formats: formats)
    }
    /// The whole catalog's search, rather than one of Explore's lists.
    private var isSearch: Bool { titleOverride == DiscoveryRoute.search.titleOverride }
    private var margin: CGFloat { PhoneDesign.isOn ? Spotlight.margin : 12 }
    private var genres: [String] { DiscoveryGenres.all }
    private var formats: [(id: String, title: String)] { AnimeFilterNames.formats }
    private var statuses: [(id: String, title: String)] { AnimeFilterNames.statuses }
    private var queryFilters: DiscoveryFilters {
        var query = filters; query.minimumScore = dubFilters.selection.minimumScore; return query
    }
    private var visibleResults: [Anime] { results.filter { store.isVisible($0) && dubFilters.includes($0, dubs: dubs, library: store) } }
    private var locallyFiltered: Bool { dubFilters.selection.dub != .all || dubFilters.selection.hideCompleted }
    private var coverage: DiscoveryCoverage {
        DiscoveryCoverage(loaded: loadedFilters == queryFilters && loadedAdult == store.includeAdult,
                          loading: loading, scanning: scanning || loadingMore, hasMore: hasMore,
                          requiresDubs: dubFilters.selection.dub != .all, dubsLoaded: dubs.loaded, dubsUnavailable: dubs.unavailable)
    }

    var body: some View {
        GeometryReader { geometry in
          let contentWidth = max(0, min(geometry.size.width, layout == "grid" ? 1280 : 1000) - margin * 2)
          ScrollViewReader { scroll in
           ScrollView {
            // Keep controls mounted while the lazy results preserve their scroll layout.
            VStack(alignment: .leading, spacing: 16) {
                if PhoneDesign.isOn { phoneTop.id("discovery-top") } else { tabletTop }
                if let error { NoticeView(message: error) { Task { await load(refresh: true) } } }
                if loading { ProgressView(results.isEmpty ? "Loading anime…" : "Refreshing anime…").frame(maxWidth: .infinity).padding() }
                if coverage == .checkingDubs {
                    ProgressView("Checking English dubs…").frame(maxWidth: .infinity).padding()
                }
                if coverage == .unavailableDubs {
                    NoticeView(message: "Some dub information is unavailable. Matches may be incomplete; previously loaded information is still shown.") {
                        Task { await dubs.load(using: store.dubs, refresh: true); await fillFilteredPages() }
                    }.accessibilityIdentifier("discovery-dub-unavailable")
                    Button("Browse all anime") { dubFilters.selection.dub = .all }.buttonStyle(.bordered)
                }
                if locallyFiltered && hasMore {
                    Text("\(visibleResults.count) matches in \(results.count) checked titles · More titles remain")
                        .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("discovery-partial-results")
                }
                if layout == "list", posters.listPosterWidth(in: contentWidth - 18) < posters.listWidth - 1 {
                    Text("Covers fit this pane at \(Int(posters.listPosterWidth(in: contentWidth - 18))) pt. Your saved width is \(Int(posters.listWidth)) pt.")
                        .font(.caption2).foregroundStyle(.secondary).accessibilityIdentifier("explore-list-size-constrained")
                }
                if layout == "grid" {
                    SeriesGrid(visibleResults, collection: .animeBrowse, identifier: "discovery-grid") { anime in
                        if PhoneDesign.isOn { PhoneAnimeTile(anime: anime) } else { DiscoveryAnimeTile(anime: anime) }
                    }
                } else {
                    SeriesList(items: visibleResults, identifier: "discovery-list") { DiscoveryAnimeRow(anime: $0, posterWidth: posters.listPosterWidth(in: contentWidth - 18)) }
                }
                if let paginationError { NoticeView(message: paginationError) { Task { await continueBrowsing() } } }
                if hasMore {
                    Group {
                        if loadingMore || scanning { ProgressView("Checking more titles…") }
                        else if paginationError == nil { Text("Keep scrolling for more anime").font(.caption).foregroundStyle(.secondary) }
                    }.frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("discovery-pagination")
                }
                if visibleResults.isEmpty && error == nil && paginationError == nil, let title = coverage.emptyTitle {
                    if PhoneDesign.isOn { phoneEmpty(title) } else {
                    ContentUnavailableView(title, systemImage: "magnifyingglass", description: Text(coverage.emptyMessage ?? ""))
                        .accessibilityIdentifier("discovery-empty-state")
                    if dubFilters.selection.isActive { Button("Reset dub filters") { dubFilters.selection = DiscoveryPreferences() }.buttonStyle(.bordered) }
                    }
                }
                DiscoveryDataNote()
            }.padding(.horizontal, margin).padding(.vertical, 12).readableContent(width: layout == "grid" ? 1280 : 1000)
                .background {
                    DiscoveryScrollObserver { nearEnd, userContinued in
                        if paginationVisible != nearEnd { paginationVisible = nearEnd }
                        if userContinued { paginationPaused = false }
                        if nearEnd { automaticallyContinue() }
                    }.frame(width: 0, height: 0)
                }
           }.scrollDismissesKeyboard(.interactively)
               .accessibilityIdentifier("discovery-scroll")
               .onChange(of: loading) { _, busy in if !busy { automaticallyContinue() } }
               .onChange(of: filters) { _, _ in scroll.scrollTo("discovery-top", anchor: .top) }
               .onChange(of: dubFilters.selection) { _, _ in paginationPaused = false; scroll.scrollTo("discovery-top", anchor: .top) }
          }
        }.background(Theme.background)
            .navigationTitle(titleOverride ?? category.label(season: selection)).navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                if PhoneDesign.isOn {
                    if isSearch { ToolbarItem(placement: .principal) { PhoneSearchPlaceMenu(title: titleOverride ?? "") { navigator?.open(ExploreSearchRoute(scope: $0, text: filters.search)) } } }
                    ToolbarItem(placement: .topBarTrailing) { PhoneAnimeSearchOptions(grid: layoutChoice.isGrid) { showDisplay = true } }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showDubFilters = true } label: { Image(systemName: "line.3.horizontal.decrease") }
                            .accessibilityLabel("Dub filters").accessibilityIdentifier("explore-dub-filter-toolbar")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showDisplay = true } label: { Image(systemName: "slider.horizontal.3") }
                            .accessibilityLabel("Explore display options").accessibilityIdentifier("explore-display-options")
                    }
                }
            }
            .sheet(isPresented: $showDisplay) { DisplayOptionsView(scope: .explore) }
            .sheet(isPresented: $showDubFilters) { DubFiltersView() }
            .sheet(isPresented: $showFilters) {
                PhoneAnimeFilters(filters: $filters, opening: opening, found: visibleResults.count, more: hasMore,
                                  loading: loading || loadedFilters != queryFilters || (visibleResults.isEmpty && (scanning || loadingMore)))
            }
            .task(id: DiscoveryRequestKey(filters: queryFilters, includeAdult: store.includeAdult)) { await load(); await fillFilteredPages() }
            .task(id: dubFilters.selection) { await dubs.load(using: store.dubs); await fillFilteredPages() }
            .task(id: dubs.revision) { await fillFilteredPages() }
            .refreshable {
                async let metadata: Void = load(refresh: true)
                async let dubInfo: Void = dubs.load(using: store.dubs, refresh: true)
                _ = await (metadata, dubInfo)
                await fillFilteredPages()
            }
    }
    private var counted: String {
        dubFilters.selection.isActive ? "\(visibleResults.count) matches · \(results.count) loaded" : "\(results.count) titles"
    }
    private var phoneTop: some View {
        PhoneAnimeSearchTop(filters: $filters, opening: opening, prompt: isSearch ? "Search anime" : "Search this list", count: counted,
                            layout: layoutChoice.binding, searching: $searching) { showFilters = true }.zIndex(1)
    }
    @ViewBuilder private func phoneEmpty(_ title: String) -> some View {
        let picked = !AnimeActiveFilter.list(filters, opening: opening, dub: dubFilters.selection).isEmpty
        ContentUnavailableView {
            Label(title, systemImage: "magnifyingglass")
        } description: { Text(coverage.emptyMessage ?? "") } actions: {
            if picked {
                Button("Clear filters") {
                    var value = opening; value.search = filters.search
                    filters = value; dubFilters.selection = DiscoveryPreferences()
                }.buttonStyle(.bordered)
            }
            if !filters.search.isEmpty {
                NavigationLink("Search all catalogs", value: ExploreSearchRoute(scope: .catalogs, text: filters.search)).buttonStyle(.bordered)
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("discovery-empty-state")
    }
    /// iPad's controls, in the page's own column.
    @ViewBuilder private var tabletTop: some View {
        searchBar.id("discovery-top")
        DubFilterButton { showDubFilters = true }
        filterBar.zIndex(1)
        SeriesControlsRow(.animeBrowse, identifier: "discovery-layout", columnsIdentifier: "discovery-columns") {
            Text(counted).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("discovery-count")
        }.zIndex(1)
        HStack {
            Menu {
                ForEach(DiscoverySort.allCases, id: \.self) { order in
                    MenuChoice(title: order.label, selected: filters.sort == order) { filters.sort = order }
                }
            } label: { Label(filters.sort.label, systemImage: "arrow.up.arrow.down").font(.subheadline).padding(10).background(Theme.surface, in: RoundedRectangle(cornerRadius: 9)) }
                .accessibilityIdentifier("discovery-sort")
            Spacer()
            Button { filters = Self.start(category, selection, initialFormats) } label: { Image(systemName: "line.3.horizontal.decrease.circle").frame(width: 44, height: 44) }
                .accessibilityLabel("Reset category filters")
        }.zIndex(1)
    }
    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search this category", text: $filters.search).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                .focused($searching).onSubmit { searching = false }.accessibilityIdentifier("discovery-search")
            if !filters.search.isEmpty { Button { filters.search = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear category search") }
        }.padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle()).onTapGesture { searching = true }
    }
    private func chip(_ label: String, selected: Bool) -> some View {
        CompanionFilterChipLabel(title: label, selected: selected, opensMenu: true)
    }
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                Menu {
                    Button("All genres") { filters.genre = nil }.accessibilityIdentifier("discovery-genre-option-all")
                    ForEach(genres, id: \.self) { genre in
                        Button(genre) { filters.genre = genre }.accessibilityIdentifier("discovery-genre-option-\(genre)")
                    }
                } label: { chip(filters.genre ?? "Genre", selected: filters.genre != nil) }.accessibilityIdentifier("discovery-genre")
                Menu {
                    Button("All years") { filters.year = nil }
                    ForEach(Array((1970...SeasonSelection.current().year + 2).reversed()), id: \.self) { year in Button(String(year)) { filters.year = year } }
                } label: { chip(filters.year.map(String.init) ?? "Year", selected: filters.year != nil) }.accessibilityIdentifier("discovery-year")
                Menu {
                    Button("All seasons") { filters.season = nil }
                    ForEach(AnimeSeason.allCases, id: \.self) { season in Button(season.label) { filters.season = season } }
                } label: { chip(filters.season?.label ?? "Season", selected: filters.season != nil) }.accessibilityIdentifier("discovery-season")
                Menu {
                    Button("All formats") { filters.format = nil }
                    ForEach(formats, id: \.0) { format in Button(format.1) { filters.format = format.0 } }
                } label: { chip(formats.first { $0.0 == filters.format }?.1 ?? (filters.formats.isEmpty ? "Format" : "OVA & special"), selected: filters.format != nil || !filters.formats.isEmpty) }.accessibilityIdentifier("discovery-format")
                Menu {
                    Button("Any status") { filters.status = nil }
                    ForEach(statuses, id: \.0) { status in Button(status.1) { filters.status = status.0 } }
                } label: { chip(statuses.first { $0.0 == filters.status }?.1 ?? "Airing status", selected: filters.status != nil) }.accessibilityIdentifier("discovery-status")
            }
        }
    }
    private func load(refresh: Bool = false) async {
        // SwiftUI restarts this task after popping details. Keep the complete loaded
        // page, including appended titles, instead of collapsing its scroll content.
        let requestedAdult = store.includeAdult
        guard !Task.isCancelled, refresh || loadedFilters != queryFilters || loadedAdult != requestedAdult else { return }
        let attempt = UUID(); requestID = attempt; let selected = queryFilters
        if loadedFilters != selected || loadedAdult != requestedAdult {
            results = []; loadedFilters = nil; page = 1; hasMore = false
        }
        scanID = UUID(); scanning = false; paginationPaused = false
        loading = true; loadingMore = false; error = nil; paginationError = nil
        defer { if requestID == attempt { loading = false } }
        do {
            // Several filters are often picked one after the other.
            if !refresh && (!selected.search.isEmpty || showFilters) { try await Task.sleep(for: .milliseconds(400)) }
            let response = try await store.aniList.browse(selected, refresh: refresh, includeAdult: requestedAdult)
            try Task.checkCancellation(); guard requestID == attempt, queryFilters == selected, store.includeAdult == requestedAdult else { return }
            results = response.media ?? []; page = 1; hasMore = response.pageInfo?.hasNextPage == true
            loadedFilters = selected
            loadedAdult = requestedAdult
        } catch is CancellationError {} catch { if !Task.isCancelled, requestID == attempt { self.error = error.localizedDescription } }
    }
    private func loadMore() async {
        guard !Task.isCancelled, !loading, !loadingMore, hasMore, loadedFilters == queryFilters, loadedAdult == store.includeAdult else { return }
        loadingMore = true; let attempt = requestID; let selected = queryFilters; let nextPage = page + 1; let requestedAdult = store.includeAdult
        paginationError = nil
        defer { if requestID == attempt { loadingMore = false } }
        do {
            let response = try await store.aniList.browse(selected, page: nextPage, includeAdult: requestedAdult)
            try Task.checkCancellation(); guard requestID == attempt, queryFilters == selected, store.includeAdult == requestedAdult else { return }
            var ids = Set(results.map(\.id)); results += (response.media ?? []).filter { ids.insert($0.id).inserted }
            page = nextPage; hasMore = response.pageInfo?.hasNextPage == true
        } catch is CancellationError {} catch { if !Task.isCancelled, requestID == attempt { paginationError = error.localizedDescription } }
    }
    private func continueBrowsing() async {
        let attempt = requestID, previousPage = page, previousMatches = visibleResults.count
        if locallyFiltered { await fillFilteredPages(force: true) }
        else { await loadMore() }
        if requestID == attempt, page > previousPage {
            paginationPaused = DiscoveryPaginationPolicy.shouldPause(previousMatches: previousMatches, currentMatches: visibleResults.count)
        }
    }
    private func automaticallyContinue() {
        guard paginationVisible, !paginationPaused, !paginationScheduled, hasMore, !loading, !loadingMore, !scanning,
              dubFilters.selection.dub == .all || dubs.loaded,
              error == nil, paginationError == nil, loadedFilters == queryFilters, loadedAdult == store.includeAdult else { return }
        paginationScheduled = true
        Task { defer { paginationScheduled = false }; await continueBrowsing() }
    }
    private func fillFilteredPages(force: Bool = false) async {
        guard locallyFiltered, (dubFilters.selection.dub == .all || dubs.loaded), loadedFilters == queryFilters,
              loadedAdult == store.includeAdult, !loading, !loadingMore, !scanning else { return }
        let choice = dubFilters.selection, attempt = requestID, scan = UUID()
        let previousMatches = visibleResults.count
        var scanned = 0
        scanID = scan; scanning = true
        defer {
            if scanID == scan {
                if scanned > 0 {
                    paginationPaused = DiscoveryPaginationPolicy.shouldPause(previousMatches: previousMatches, currentMatches: visibleResults.count)
                }
                scanning = false
                // A new local filter can arrive while the previous scan is being cancelled.
                if choice != dubFilters.selection { Task { await fillFilteredPages() } }
            }
        }
        let target = force ? visibleResults.count + DiscoveryScanPolicy.targetMatches : DiscoveryScanPolicy.targetMatches
        if force { paginationError = nil }
        while DiscoveryScanPolicy.shouldContinue(matches: visibleResults.count, hasMore: hasMore, pagesScanned: scanned, target: target) {
            guard !Task.isCancelled, requestID == attempt, scanID == scan, dubFilters.selection == choice,
                  error == nil, paginationError == nil else { return }
            let previousPage = page
            await loadMore()
            guard page > previousPage else { return }
            scanned += 1
        }
    }
}

/// An anime in Explore's list: the same row shape as My Library's.
struct DiscoveryAnimeRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let anime: Anime
    var posterWidth: CGFloat = 128
    private var coverWidth: CGFloat { textSize.isAccessibilitySize ? min(posterWidth, 100) : posterWidth }
    var body: some View {
        SeriesListRow(posterWidth: coverWidth) {
            AnimeLink(id: anime.id, preview: anime) {
                SeriesRowContent(title: anime.displayTitle, posterWidth: coverWidth) {
                    AnimePoster(anime: anime, cornerRadius: 0, artworkIdentifierPrefix: "discovery")
                } details: {
                    DiscoveryLibraryBadge(anime: anime)
                    AnimeFactsLine(anime: anime)
                }
            }.buttonStyle(.plain).accessibilityIdentifier("discovery-entry-\(anime.id)")
        } footer: {
            AnimeGenres(anime: anime).accessibilityIdentifier("explore-genres-\(anime.id)")
        }
    }
}

/// An anime in Explore's grid: the shared card, so every card lines up.
struct DiscoveryAnimeTile: View {
    let anime: Anime
    var posterWidth: CGFloat = .infinity
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AnimeLink(id: anime.id, preview: anime) {
                VStack(alignment: .leading, spacing: 0) {
                    SeriesCardCover { AnimePoster(anime: anime, cornerRadius: 0, badgeStyle: .tile) }
                    SeriesCardInfo(title: anime.displayTitle) { detail in
                        DiscoveryLibraryBadge(anime: anime)
                        if detail.detailLines > 1 { AnimeFactsLine(anime: anime) }
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("discovery-entry-\(anime.id)")
            SeriesCardChips { AnimeGenres(anime: anime).accessibilityIdentifier("explore-genres-\(anime.id)") }
        }
        .seriesCardChrome()
        .frame(maxWidth: posterWidth)
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

/// Format, year and episode count on one line, leaving out what isn't known.
struct AnimeFactsLine: View {
    let anime: Anime
    var body: some View {
        let parts = [anime.format?.replacingOccurrences(of: "_", with: " "), anime.seasonYear.map(String.init),
                     anime.episodes.map { "\($0) ep" }].compactMap { $0 }
        Text(parts.isEmpty ? " " : parts.joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
    }
}
