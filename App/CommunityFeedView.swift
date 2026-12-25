import SwiftUI
import AnimeCore

struct CommunityFeedView: View {
    @EnvironmentObject private var store: AppStore
    @AppStorage(CommunityDestination.storageKey) private var savedSource = CommunityDestination.aniList.rawValue
    @State private var filter: CommunityFilter
    @State private var sort = CommunityThreadSort.active
    @State private var selectedShow = 0
    @State private var seasonal: [Anime] = []
    @State private var seasonPage = 0
    @State private var moreSeasonal = true
    @State private var loadingShows = false
    @State private var showsError: String?
    @State private var showsAttempt = UUID()
    @State private var showsAdult: Bool?
    @State private var threads: [CommunityThread] = []
    @State private var loading = false
    @State private var error: String?
    @State private var pendingGroups: [Int] = []
    @State private var pagesByGroup: [Int: Int] = [:]
    @State private var hasMore = false
    @State private var attempt = UUID()
    @State private var loadedScope = ""
    init(initialFilter: CommunityFilter = .season) { _filter = State(initialValue: initialFilter.feedFilter) }
    private var source: CommunityDestination { CommunityDestination(preference: savedSource) }
    private var myShows: [Anime] {
        var seen = Set<Int>()
        return store.entries.sorted { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }.compactMap(\.media)
            .filter { store.isVisible($0) && seen.insert($0.id).inserted }
    }
    private var shows: [Anime] { filter == .myShows ? myShows : seasonal.filter { store.isVisible($0) } }
    private var selectedAnime: Anime? { shows.first { $0.id == selectedShow } }
    private var mediaIDs: [Int] { selectedAnime.map { [$0.id] } ?? shows.map(\.id) }
    private var visibleThreads: [CommunityThread] {
        guard loadedScope == scopeKey else { return [] }
        let ids = Set(mediaIDs)
        return threads.filter { thread in
            thread.source == .aniList && !ids.isDisjoint(with: thread.media.filter { $0.type == "ANIME" }.map(\.id)) &&
                (store.includeAdult || !thread.media.contains { $0.isAdult == true })
        }.sorted {
            if sort == .newest { return $0.threadID > $1.threadID }
            if sort == .comments, $0.commentCount != $1.commentCount { return ($0.commentCount ?? 0) > ($1.commentCount ?? 0) }
            if $0.activityAt != $1.activityAt { return ($0.activityAt ?? .distantPast) > ($1.activityAt ?? .distantPast) }
            return $0.threadID > $1.threadID
        }
    }
    private var progress: [Int: Int] { Dictionary(store.entries.map { ($0.mediaId, $0.progressValue) }, uniquingKeysWith: max) }
    private var scopeKey: String { "\(source)-\(filter)-\(sort)-\(selectedShow)-\(store.includeAdult)-\(store.viewer?.id ?? 0)" }
    private var loadKey: String { scopeKey + "-\(mediaIDs)" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    CompanionSectionHeading(title: "Community", subtitle: "Conversations about this season and your shows")
                    CommunitySourcePicker()
                }
                Group {
                    Picker("Discussions", selection: $filter) {
                        ForEach(CommunityFilter.feedCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).onChange(of: filter) { _, _ in selectedShow = 0 }
                    showPicker
                    if shows.isEmpty {
                        if loadingShows { ProgressView("Loading this season…") }
                        else { Text(filter == .myShows ? "Connect AniList and add shows to your library to see their discussions." : "No seasonal shows are available yet.").foregroundStyle(.secondary).companionPanel() }
                    } else { nativeFeed }
                }
            }.padding(16).frame(maxWidth: 940, alignment: .leading).frame(maxWidth: .infinity)
        }.background(Theme.background).navigationTitle("Community").navigationBarTitleDisplayMode(.inline)
            .companionDockHidden()
            .task(id: loadKey) {
                if source == .aniList { await load(reset: true) }
                else { attempt = UUID(); threads = []; loading = false }
            }
            .task(id: "\(source)-\(filter)-\(store.includeAdult)") {
                if source == .aniList && filter == .season && (seasonal.isEmpty || showsAdult != store.includeAdult) { await loadShows(replace: true) }
            }
            .refreshable {
                guard source == .aniList else { return }
                if filter == .season { await loadShows(replace: true) }
                await load(reset: true, refresh: true)
            }
            .accessibilityIdentifier("community-feed")
    }
    private var showPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Anime", selection: $selectedShow) {
                Text("All listed shows").tag(0)
                ForEach(shows) { Text($0.displayTitle).tag($0.id) }
            }.pickerStyle(.menu)
            if filter == .season {
                Text(SeasonSelection.current().label).font(.caption).foregroundStyle(.secondary)
                if loadingShows { ProgressView("Loading shows…") }
                else if moreSeasonal { Button("Load more seasonal shows") { Task { await loadShows() } }.font(.caption).frame(minHeight: 44) }
            }
            if let showsError { NoticeView(message: showsError) { Task { await loadShows() } } }
        }.frame(maxWidth: .infinity, alignment: .leading).companionPanel(padding: 12)
    }
    private var nativeFeed: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("AniList", systemImage: "text.bubble").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                Spacer()
                Picker("Thread order", selection: $sort) { ForEach(CommunityThreadSort.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            }
            if let error { NoticeView(message: error) { Task { await load(reset: threads.isEmpty, refresh: true) } } }
            ForEach(visibleThreads) { thread in
                PageLink { CommunityThreadReader(thread: thread, anime: selectedAnime) } label: {
                    CommunityThreadRow(thread: thread, title: thread.previewTitle(progress: progress, mediaID: selectedAnime?.id),
                        hiddenPreview: thread.hidesPreview(progress: progress, mediaID: selectedAnime?.id), anime: selectedAnime)
                }.buttonStyle(.plain)
            }
            if loading { ProgressView("Loading discussions…").frame(maxWidth: .infinity).padding() }
            else if visibleThreads.isEmpty && error == nil {
                Text("No discussions found for these shows yet. Choose a show or keep scrolling.").foregroundStyle(.secondary).companionPanel()
            }
            AutomaticPageFooter(cursor: pagesByGroup, ready: loadedScope == scopeKey && hasMore && !loading && error == nil) {
                await load(reset: false)
            }.id(loadKey)
        }
    }
    @MainActor private func loadShows(replace: Bool = false) async {
        guard replace || !loadingShows else { return }
        let current = UUID(); showsAttempt = current
        let adult = store.includeAdult
        if showsAdult != adult { seasonal = []; seasonPage = 0; moreSeasonal = true; showsAdult = adult }
        let requestedPage = replace ? 1 : seasonPage + 1
        loadingShows = true; showsError = nil
        defer { if showsAttempt == current { loadingShows = false } }
        do {
            let result = try await store.aniList.seasonal(.current(), page: requestedPage, includeAdult: adult)
            try Task.checkCancellation()
            guard showsAttempt == current, source == .aniList, store.includeAdult == adult else { return }
            var ids = Set(replace ? [] : seasonal.map(\.id))
            let incoming = (result.media ?? []).filter { ids.insert($0.id).inserted }
            seasonal = replace ? incoming : seasonal + incoming
            seasonPage = requestedPage; moreSeasonal = result.pageInfo?.hasNextPage == true
        } catch is CancellationError {} catch { if showsAttempt == current { showsError = error.localizedDescription } }
    }
    @MainActor private func load(reset: Bool, refresh: Bool = false) async {
        guard source == .aniList, reset || !loading else { return }
        let current = UUID(); attempt = current
        let wantedScope = scopeKey, ids = mediaIDs
        if reset {
            threads = []; loadedScope = wantedScope; hasMore = false; pagesByGroup = [:]
            pendingGroups = Array(0..<((ids.count + 7) / 8))
        }
        loading = false; error = nil
        guard !ids.isEmpty, let group = pendingGroups.first else { return }
        let batch = Array(ids.dropFirst(group * 8).prefix(8))
        let page = (pagesByGroup[group] ?? 0) + 1
        loading = true
        defer { if attempt == current { loading = false } }
        do {
            let result = try await store.aniList.communityThreads(mediaIDs: batch, page: page, sort: sort, refresh: refresh)
            try Task.checkCancellation()
            guard attempt == current, scopeKey == wantedScope else { return }
            var seen = Set(threads.map(\.id))
            threads += result.threads.filter { seen.insert($0.id).inserted }
            pagesByGroup[group] = page
            pendingGroups.removeFirst()
            if result.hasNextPage { pendingGroups.append(group) }
            hasMore = !pendingGroups.isEmpty
        } catch is CancellationError {} catch { if attempt == current { self.error = error.localizedDescription } }
    }
}

struct CommunityThreadRow: View {
    @Environment(\.homeVisuals) private var visuals
    let thread: CommunityThread
    let title: String
    let hiddenPreview: Bool
    var anime: Anime? = nil
    private var imageURL: URL? {
        anime?.coverURL ?? thread.media.first?.coverURL ?? (!thread.mentionsEpisode ? CommunityText.previewImage(thread.body ?? "") : nil)
    }
    private var snippet: String { hiddenPreview ? "" : CommunityText.preview(thread.body ?? "") }
    var body: some View {
        HStack(alignment: .top, spacing: visuals.value(12, 16)) {
            CommunityThreadArtwork(url: imageURL)
            VStack(alignment: .leading, spacing: 7) {
                if !thread.mentionsEpisode, let name = anime?.displayTitle ?? thread.seriesName {
                    Text(name).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(2)
                }
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                if hiddenPreview {
                    Label("Plot preview hidden · Tap to read", systemImage: "eye.slash")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if !snippet.isEmpty && snippet != "[No text]" {
                    Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                CommunityThreadMetadata(thread: thread)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            .companionPanel(padding: visuals.value(14, 18)).contentShape(Rectangle())
    }
}

struct HomeCommunityWidget: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(CommunityDestination.storageKey) private var savedSource = CommunityDestination.aniList.rawValue
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var textSize
    static let filterKey = "home.community.filter.v1"
    var limit = 3
    let refreshID: Int
    var activationID = 0
    @AppStorage(HomeCommunityWidget.filterKey) private var savedFilter = CommunityFilter.season.rawValue
    @State private var threads: [CommunityThread] = []
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = UUID()
    @State private var appliedRefreshID = 0
    @State private var loadedKey = ""
    private var filter: CommunityFilter { CommunityFilter(rawValue: savedFilter)?.feedFilter ?? .season }
    private var source: CommunityDestination { CommunityDestination(preference: savedSource) }
    private var progress: [Int: Int] { Dictionary(store.entries.map { ($0.mediaId, $0.progressValue) }, uniquingKeysWith: max) }
    private var libraryIDs: [Int] {
        var seen = Set<Int>()
        return store.visibleEntries.sorted { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }.compactMap(\.media)
            .map(\.id).filter { seen.insert($0).inserted }
    }
    private var requestKey: String { "\(source)-\(filter)-\(SeasonSelection.current().label)-\(store.includeAdult)-\(store.viewer?.id ?? 0)-\(filter == .myShows ? libraryIDs : [])" }
    private var previews: [CommunityThread] {
        guard loadedKey == requestKey else { return [] }
        return Array(threads.filter { store.includeAdult || !$0.media.contains { $0.isAdult == true } }.prefix(limit))
    }
    var body: some View {
        let previews = self.previews, progress = self.progress
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                HomeWidgetHeader(title: "People are talking") {
                    PageLink { CommunityFeedView(initialFilter: filter) } label: { SpotlightLink(title: "Community") }
                        .buttonStyle(.plain).accessibilityLabel("Open Community").accessibilityIdentifier("home-community-open")
                }
                Menu {
                    Picker("Discussions", selection: $savedFilter) { ForEach(CommunityFilter.feedCases) { Text($0.title).tag($0.rawValue) } }
                } label: {
                    HStack(spacing: 5) { Text(filter.title); Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
                        .font(.subheadline).foregroundStyle(.secondary).frame(minHeight: 34).contentShape(Rectangle())
                }.accessibilityLabel("Discussions").accessibilityValue(filter.title).accessibilityIdentifier("home-community-filter")
            }
            Group {
                if !previews.isEmpty {
                    if style == .carousel && !textSize.isAccessibilitySize {
                        HomeShelf {
                            ForEach(previews) { thread in
                                link(thread) {
                                    HomeCommunityRow(thread: thread, title: thread.previewTitle(progress: progress), hidden: thread.hidesPreview(progress: progress), lines: 3)
                                        .padding(14).frame(width: min(visuals.value(290, 350), visuals.pageWidth * 0.86), height: 128, alignment: .top).panelBackground(20)
                                }
                            }
                        }
                    } else {
                        HomeRows(items: previews) { thread in
                            link(thread) { HomeCommunityRow(thread: thread, title: thread.previewTitle(progress: progress), hidden: thread.hidesPreview(progress: progress)) }
                        }
                    }
                    let hidden = previews.filter { $0.hidesPreview(progress: progress) }.count
                    if hidden > 0 {
                        Label("\(hidden) title\(hidden == 1 ? "" : "s") hidden until you watch \(hidden == 1 ? "that episode" : "those episodes")", systemImage: "shield")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if loading && previews.isEmpty { HomeRowPlaceholder(height: visuals.value(144, 180)) }
                else if previews.isEmpty {
                    Text(filter == .myShows && libraryIDs.isEmpty ? "Add shows to AniList to see their conversations." :
                        (failed ? "Open Community to retry." : "No conversations found for these shows yet."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if failed && !previews.isEmpty { Text("Showing saved conversations. Open Community to retry.").font(.footnote).foregroundStyle(.secondary) }
            }
        }.animation(AppMotion.content(reduceMotion), value: previews.map(\.id))
            .animation(AppMotion.content(reduceMotion), value: loading)
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-community-widget")
            .task(id: "\(requestKey)-\(refreshID)-\(activationID)") { await load() }
    }
    private func link<Label: View>(_ thread: CommunityThread, @ViewBuilder label: () -> Label) -> some View {
        PageLink { CommunityThreadReader(thread: thread) } label: { label() }.buttonStyle(.plain)
    }
    @MainActor private func load() async {
        let current = UUID(); attempt = current
        let key = requestKey, adult = store.includeAdult, selected = filter
        loading = false; failed = false
        guard source == .aniList else { threads = []; return }
        loading = true
        defer { if attempt == current { loading = false } }
        do {
            var ids: [Int] = []
            if selected == .myShows { ids = libraryIDs }
            else {
                if let saved = await store.homeCatalog.cached(.current(), includeAdult: adult) {
                    ids = saved.value.filter { store.isVisible($0) }.map(\.id)
                    if let cached = await store.homeCommunity.cached(mediaIDs: ids, includeAdult: adult) {
                        guard attempt == current, requestKey == key, !Task.isCancelled else { return }
                        threads = cached.value.threads; loadedKey = key
                    }
                }
                do {
                    let lineup = try await store.homeCatalog.season(.current(), includeAdult: adult, refresh: refreshID != appliedRefreshID)
                    ids = lineup.value.filter { store.isVisible($0) }.map(\.id)
                } catch is CancellationError { return }
                catch { if ids.isEmpty { throw error }; failed = true }
            }
            try Task.checkCancellation()
            guard attempt == current, requestKey == key else { return }
            if let cached = await store.homeCommunity.cached(mediaIDs: ids, includeAdult: adult) {
                guard attempt == current, requestKey == key else { return }
                threads = cached.value.threads; loadedKey = key
            }
            let result = try await store.homeCommunity.feed(mediaIDs: ids, includeAdult: adult, refresh: refreshID != appliedRefreshID)
            try Task.checkCancellation()
            guard attempt == current, requestKey == key else { return }
            threads = result.value.threads; loadedKey = key; appliedRefreshID = refreshID
        } catch is CancellationError {} catch { if attempt == current { failed = true } }
    }
}

/// One discussion in two or three lines. Titles that could spoil an unwatched
/// episode arrive here already replaced.
private struct HomeCommunityRow: View {
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.dynamicTypeSize) private var textSize
    let thread: CommunityThread
    let title: String
    let hidden: Bool
    var lines = 2
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if !textSize.isAccessibilitySize {
                ArtworkImage(url: thread.media.first?.coverURL, pointSize: 60) { $0.resizable().scaledToFill() } placeholder: {
                    LinearGradient(colors: [Theme.accent.opacity(0.25), Theme.secondarySurface], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay { Image(systemName: "bubble.left.and.bubble.right").font(.caption).foregroundStyle(Theme.accent) }
                }.frame(width: visuals.value(44, 54), height: visuals.value(44, 54)).clipShape(Circle()).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(.primary).lineLimit(textSize.isAccessibilitySize ? nil : lines)
                HStack(spacing: 5) {
                    Text(facts).lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                    if hidden { Image(systemName: "eye.slash").imageScale(.small).accessibilityLabel("Preview hidden: episode not watched yet") }
                }.font(.subheadline).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.multilineTextAlignment(.leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
    private var facts: String {
        let name = thread.seriesName.flatMap { title.contains($0) ? nil : $0 }
        let replies = thread.commentCount.map { "\($0.formatted()) repl\($0 == 1 ? "y" : "ies")" }
        let age = thread.activityAt.map { min($0, .now).formatted(.relative(presentation: .named)) }
        return [name, replies, age].compactMap { $0 }.joined(separator: " · ")
    }
}
