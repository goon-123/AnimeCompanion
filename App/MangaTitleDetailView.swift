import SwiftUI
import AnimeCore

@MainActor
final class MangaBookModel: ObservableObject {
    @Published var manga: SourceManga
    @Published var chapters: [SourceMangaChapter] = []
    @Published var loading = false
    @Published var error: String?
    @Published var needsVerification = false
    private var attempted = false
    init(_ title: MangaTitleReference) { manga = title.manga }
    func load(_ title: MangaTitleReference, extensions: MangaExtensionStore, reading: MangaReadingStore, force: Bool = false) async {
        guard !loading, !attempted || force else { return }
        attempted = true; loading = true; error = nil; needsVerification = false
        defer { loading = false }
        do {
            let book = try await extensions.book(title)
            try Task.checkCancellation()
            manga = title.manga.merging(book.manga)
            chapters = MangaChapterSequence.readingOrder(book.chapters)
            await reading.metadata(MangaTitleReference(source: title.source, manga: manga), chapters: chapters)
        } catch is CancellationError { attempted = false }
        catch {
            self.error = error.localizedDescription
            needsVerification = MangaExtensionError.needsWebsiteVerification(error)
        }
    }
}

struct MangaReaderRoute: Identifiable {
    let id = UUID()
    let title: MangaTitleReference
    let chapters: [SourceMangaChapter]
    let chapter: SourceMangaChapter
    var startAtBeginning = false
}

/// A source title's series page. A series linked across sources can switch
/// to another source here; the page then shows that source's chapters.
struct MangaTitleDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: MangaTitleReference
    let linkingTo: MangaSourceLinkTarget?
    let resumeOnOpen: Bool
    let chaptersOnly: Bool
    let refreshID: Int
    /// Another linked source the person switched to on this page.
    @State private var switched: MangaTitleReference?
    init(title: MangaTitleReference, linkingTo: MangaSourceLinkTarget? = nil, resumeOnOpen: Bool = false,
         chaptersOnly: Bool = false, refreshID: Int = 0) {
        self.title = title; self.linkingTo = linkingTo; self.resumeOnOpen = resumeOnOpen
        self.chaptersOnly = chaptersOnly; self.refreshID = refreshID
    }
    var body: some View {
        let shown = switched ?? title
        MangaTitleDetailContent(title: shown, linkingTo: linkingTo, resumeOnOpen: resumeOnOpen && switched == nil,
                                chaptersOnly: chaptersOnly, refreshID: refreshID) { next in
            withAnimation(AppMotion.content(reduceMotion)) { switched = next.id == title.id ? nil : next }
        }
        .id(shown.id)
        .transition(.opacity)
        .onChange(of: title.id) { _, _ in switched = nil }
    }
}

private struct MangaTitleDetailContent: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    @AppStorage("manga.chaptersNewestFirst") private var newestFirst = false
    @AppStorage("series.layout.reader.v1") private var sectionOrder = ""
    let title: MangaTitleReference
    let linkingTo: MangaSourceLinkTarget?
    let resumeOnOpen: Bool
    let chaptersOnly: Bool
    let refreshID: Int
    let switchSource: (MangaTitleReference) -> Void
    @StateObject private var model: MangaBookModel
    @State private var expanded = false
    @State private var searchChapters = false
    @State private var chapterQuery = ""
    @AppStorage(ChapterListPreferences.storageKey) private var chapterSettings = ""
    @State private var chapterOptionsShown = false
    /// Filters set aside to show the current chapter, until the list is changed again.
    @State private var filtersPaused = false
    @FocusState private var chapterSearchFocused: Bool
    @State private var arranging = false
    @State private var sourceSettings = false
    @State private var marking: [SourceMangaChapter] = []
    @State private var confirmMark = false
    @State private var updatingChapters = false
    @State private var jumpURL: String?
    @State private var jumpToken = UUID()
    @State private var reader: MangaReaderRoute?
    @State private var showWebsite = false
    @State private var autoVerified = false
    @State private var manageExtensions = false
    @State private var resumed = false
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var account: MangaBakaStore
    @State private var choosingCategories = false
    @State private var duplicate: DuplicateSaveRequest?
    @State private var linkingSeries = false
    @State private var web: SeriesWebPage?
    @State private var comparingSources = false
    @State private var migrating = false
    @State private var coverPreview: AnimeImagePreview?
    @StateObject private var sourcesLoader = LinkedSourcesLoader()
    /// Every source of this series; just this one when it isn't linked.
    private var memberIDs: [String] {
        let ids = reading.linkedSources(of: title.id).map(\.id)
        return ids.contains(title.id) ? ids : [title.id] + ids
    }
    /// Saved, from this source or a source linked with it.
    private var seriesSaved: Bool { reading.linkedSources(of: title.id).contains(where: \.saved) || record?.saved == true }
    /// The MangaBaka link for this series (any of its sources), for the connected account.
    private var seriesLink: MangaSourceLink? {
        guard account.connected else { return nil }
        let all = Array(links.state.links.values), accountID = account.profile?.id
        return memberIDs.lazy.compactMap { MangaProgressPolicy.link(for: $0, accountID: accountID, links: all) }.first
    }
    /// This source's cover, then the series' other linked sources and its MangaBaka cover.
    private var coverGallery: [AnimeImagePreview] {
        let others = reading.linkedSources(of: title.id).map(\.title).filter { $0.id != title.id }
        let baka = seriesLink.flatMap { account.entries[$0.library.seriesID]?.series }
        return AnimeImagePreview.seriesCovers(mangaBaka: baka, sources: [current] + others, mangaBakaFirst: false)
    }
    @State private var navigationTitleVisible = true
    init(title: MangaTitleReference, linkingTo: MangaSourceLinkTarget?, resumeOnOpen: Bool,
         chaptersOnly: Bool, refreshID: Int, switchSource: @escaping (MangaTitleReference) -> Void) {
        self.title = title; self.linkingTo = linkingTo; self.resumeOnOpen = resumeOnOpen
        self.chaptersOnly = chaptersOnly; self.refreshID = refreshID; self.switchSource = switchSource
        _model = StateObject(wrappedValue: MangaBookModel(title))
    }
    private var installed: InstalledMangaExtension? { extensions.installed(title.source.extensionID) }
    private var source: MangaSourceReference {
        guard let installed, let live = installed.sources.first(where: { $0.id == title.source.sourceID }) else { return title.source }
        return MangaSourceReference(installation: installed, source: live)
    }
    private var sourceReady: Bool { installed?.enabled == true && installed?.sources.contains(where: { $0.id == title.source.sourceID }) == true }
    private var matureSource: Bool { title.source.adult || source.adult }
    private var availabilityKey: String { "\(extensions.loading)-\(sourceReady)-\(installed?.descriptor.sha256 ?? "")-\(showMature)" }
    private var current: MangaTitleReference { MangaTitleReference(source: source, manga: model.manga) }
    private var record: MangaReadingRecord? { reading.record(title.id) }
    private var layout: SeriesDetailLayout { SeriesDetailLayout(page: .reader, saved: sectionOrder) }
    private var visibleSections: [SeriesDetailSection] {
        layout.visible.filter {
            if $0 == .synopsis { return !model.manga.description.isEmpty }
            if $0 == .genres { return !model.manga.genre.isEmpty }
            return true
        }
    }
    /// Sorting, filters and group choices for every series; the older Newest first
    /// switch becomes the default direction until something is saved.
    private var chapterPreferences: ChapterListPreferences {
        ChapterListPreferences(saved: chapterSettings.isEmpty ? nil : chapterSettings, legacyNewestFirst: newestFirst)
    }
    private func setChapterOptions(_ options: ChapterListOptions) {
        var preferences = chapterPreferences
        preferences.set(options, for: title.id)
        filtersPaused = false
        withAnimation(AppMotion.content(reduceMotion)) { chapterSettings = preferences.saved }
    }
    private func arrange(_ options: ChapterListOptions) -> ChapterListResult {
        ChapterList.arrange(model.chapters, options: filtersPaused ? options.withoutFilters : options, record: record, query: chapterQuery)
    }
    /// What the reader steps through: the series in reading order, without hidden
    /// groups and with one version of each chapter in priority mode.
    private func readingSequence(for chapter: SourceMangaChapter) -> [SourceMangaChapter] {
        let options = chapterPreferences.options(for: title.id)
        guard options.groupMode == .priority || !options.hiddenGroups.isEmpty else { return model.chapters }
        let groupsOnly = ChapterListOptions(sort: .source, groupMode: options.groupMode, hiddenGroups: options.hiddenGroups, groupPriority: options.groupPriority)
        let sequence = ChapterList.arrange(model.chapters, options: groupsOnly, record: nil).chapters
        return sequence.contains(chapter) ? sequence : model.chapters
    }
    private var readCount: Int {
        let read = Set((record?.positions ?? []).filter(\.completed).map(\.chapterURL))
        return model.chapters.filter { read.contains($0.url) }.count
    }
    private var nextChapter: SourceMangaChapter? { MangaChapterSequence.nextToRead(model.chapters, record: record) }
    var body: some View {
        Group {
            if chaptersOnly { presentation } else { standalone }
        }
            .alert("Possible duplicate", isPresented: Binding(get: { catalog.warning != nil }, set: { if !$0 { catalog.warning = nil } })) {
                Button("OK") { catalog.warning = nil }
            } message: { Text(catalog.warning ?? "") }
            .onChange(of: title.id) { _, _ in navigationTitleVisible = true }
            .sheet(isPresented: $sourceSettings) { MangaSourceSettingsView(source: source) { Task { await loadChapters(force: true) } } }
            .sheet(isPresented: $arranging) { AppNavigationStack { SeriesLayoutEditor(page: .reader) } }
            .sheet(isPresented: $choosingCategories) {
                AppNavigationStack { SavedCategoryPicker(seriesIDs: memberIDs) }.presentationDetents([.medium, .large])
            }
            .sheet(item: $duplicate) { DuplicateSaveSheet(request: $0) }
            .sheet(isPresented: $linkingSeries) { LinkSeriesPicker(titleID: title.id) }
            .sheet(isPresented: $comparingSources) {
                LinkedSourcesSheet(titleID: title.id, loader: sourcesLoader) { switchSource($0) }
            }
            .sheet(isPresented: $migrating) {
                SeriesMigrationView(preselected: memberIDs, startsSearching: true, from: title.id) { moved in
                    // The page follows its series to the source it moved to.
                    if let outcome = moved.first(where: { $0.from.id == title.id }) { switchSource(outcome.to) }
                }
            }
            .seriesWebBrowser($web)
            .fullScreenCover(item: $coverPreview) { AnimeImageViewer(preview: $0, gallery: coverGallery) }
            .confirmationDialog("Mark \(marking.count) chapters as read?", isPresented: $confirmMark, titleVisibility: .visible) {
                Button("Mark as read") {
                    let chapters = marking; updatingChapters = true
                    Task { await reading.mark(current, chapters: chapters, read: true); updatingChapters = false }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This changes read status. Your saved series and reading history are kept.") }
            .task(id: availabilityKey) {
                await extensions.load(refreshCatalog: false)
                guard !Task.isCancelled, sourceReady, showMature || !matureSource else { return }
                await reading.load()
                await loadChapters()
            }
            .onChange(of: refreshID) { _, _ in
                if chaptersOnly { Task { await loadChapters(force: true) } }
            }
            .background { MangaReaderPresentation(route: $reader).allowsHitTesting(false) }
            .sheet(isPresented: $showWebsite) {
                MangaSourceSessionView(source: source, verifying: model.needsVerification) {
                    Task { await loadChapters(force: true) }
                }
            }
            .onChange(of: model.needsVerification) { _, needed in
                guard needed, !autoVerified, reader == nil, !manageExtensions else { return }
                autoVerified = true
                showWebsite = true
            }
            .sheet(isPresented: $manageExtensions) { MangaExtensionSheet() }
    }
    private var presentation: some View {
        Group {
            if matureSource && !showMature { ContentUnavailableView("Collection hidden", systemImage: "eye.slash") }
            else if !sourceReady && !extensions.loading { unavailableSource }
            else if chaptersOnly { embeddedChapters }
            else { content }
        }.tint(MangaStyle.accent)
    }
    private var standalone: some View {
        presentation.background(Theme.background).navigationBarTitleDisplayMode(.inline)
            .navigationTitle(showMature || !matureSource ? model.manga.title : "")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(showMature || !matureSource ? model.manga.title : "").font(.headline).lineLimit(1)
                        .opacity(navigationTitleVisible ? 1 : 0)
                        .accessibilityHidden(!navigationTitleVisible)
                        .accessibilityIdentifier("manga-navigation-title")
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: navigationTitleVisible)
                }
                ToolbarItem(placement: .topBarTrailing) { if showMature || !matureSource { seriesOptions } }
            }
    }
    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    header
                    VStack(alignment: .leading, spacing: 14) {
                        readingAction
                        LinkedSourcesBar(titleID: title.id, switchSource: switchSource)
                        MangaSourceLinkControl(title: current, requestedTarget: linkingTo, chapters: model.chapters)
                        SeriesStatusCard(titleID: title.id)
                    }.padding(.horizontal, 20)
                        // A container, so Read, the link controls and Status keep their own identifiers.
                        .accessibilityElement(children: .contain).accessibilityIdentifier("manga-primary-actions")
                    if visibleSections.isEmpty {
                        Text("Details are hidden. Use Arrange sections in the options menu to show more.")
                            .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 20)
                    }
                    ForEach(visibleSections) { section in detailSection(section).id(section.rawValue) }
                }.padding(.bottom, 100).frame(maxWidth: 1000).frame(maxWidth: .infinity)
                    .background(SeriesScrollTitleObserver { visible in
                        navigationTitleVisible = visible
                    }.id(title.id))
            }.accessibilityIdentifier("manga-title-detail")
                .stickyListSpace()
                .refreshable { await loadChapters(force: true) }
                .task(id: jumpToken) {
                    guard let jumpURL else { return }
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                    withAnimation { proxy.scrollTo("chapter:" + jumpURL, anchor: .center) }
                }
        }
    }
    @ViewBuilder private func detailSection(_ section: SeriesDetailSection) -> some View {
        switch section {
        case .synopsis: synopsis
        case .genres: genres
        case .chapters: chapterSection.padding(.horizontal, 20)
        default: EmptyView()
        }
    }
    @ViewBuilder private var synopsis: some View {
        if !model.manga.description.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Synopsis").font(.title3.bold())
                Text(model.manga.description).font(.subheadline).foregroundStyle(.secondary).lineLimit(expanded ? nil : 5)
                Button(expanded ? "Show less" : "Read more") { expanded.toggle() }.font(.caption.bold())
            }.padding(.horizontal, 20)
        }
    }
    @ViewBuilder private var genres: some View {
        if !model.manga.genre.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(Set(model.manga.genre.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })).sorted(), id: \.self) {
                        Text($0).font(.caption).padding(.horizontal, 12).padding(.vertical, 8)
                            .overlay(Capsule().stroke(.white.opacity(0.20)))
                    }
                }.padding(.horizontal, 20)
            }
        }
    }
    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            Button { coverPreview = AnimeImagePreview.cover(of: current) } label: {
                MangaCover(title: current, width: 126).frame(width: 126, height: 186).clipShape(RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).disabled(current.coverAddress.isEmpty)
                .accessibilityLabel("Enlarge series cover").accessibilityIdentifier("manga-series-cover")
            VStack(alignment: .leading, spacing: 10) {
                Text(model.manga.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("manga-detail-title")
                if !model.manga.author.isEmpty { Text(model.manga.author).font(.subheadline).foregroundStyle(.secondary) }
                Text(status).font(.caption.weight(.medium)).foregroundStyle(MangaStyle.accent)
                sourceMenu
                if let link = seriesLink { linkedPill(link) }
                Button(action: toggleSave) {
                    Label(seriesSaved ? "Saved series" : "Save series", systemImage: seriesSaved ? "bookmark.fill" : "bookmark")
                }
                    .font(.subheadline.bold()).buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(reading.loading || reading.unreadable)
                    .accessibilityIdentifier("manga-save-title")
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(20).padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
            .background {
                MangaCover(title: current, width: 500).blur(radius: 28).opacity(0.30)
                    .overlay(LinearGradient(colors: [Theme.background.opacity(0.35), Theme.background], startPoint: .top, endPoint: .bottom)).clipped()
            }
    }
    /// Opened on its own, a linked title offers its one series page. Opened from
    /// that page (or to link it), the pill only shows the link.
    @ViewBuilder private func linkedPill(_ link: MangaSourceLink) -> some View {
        if linkingTo == nil {
            NavigationLink(value: LinkedSeriesRoute(link: link)) {
                LinkedPill(text: "Series page", showsChevron: true)
            }.buttonStyle(.plain)
                .accessibilityLabel("Linked to MangaBaka. Open series page")
                .accessibilityIdentifier("manga-linked-series-page")
        } else {
            LinkedPill(text: "Linked")
        }
    }
    private var readingAction: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let chapter = nextChapter {
                Button { open(chapter) } label: {
                    Label(record?.position(for: chapter.url)?.completed == false ? "Continue \(chapter.name)" : "Read \(chapter.name)", systemImage: "play.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(MangaStyle.accent).foregroundStyle(.black).accessibilityIdentifier("manga-read")
            }
            if !model.chapters.isEmpty {
                HStack {
                    Label("\(readCount) / \(model.chapters.count) read", systemImage: "checkmark.circle")
                    Spacer()
                    if let latest = model.chapters.last {
                        Button("Read latest") { open(latest) }.fontWeight(.semibold).accessibilityIdentifier("manga-read-latest")
                    }
                }.font(.caption).foregroundStyle(.secondary)
                ProgressView(value: Double(readCount), total: Double(model.chapters.count)).tint(MangaStyle.accent)
                    .accessibilityLabel("Chapters read")
            }
            if let url = record?.lastChapterURL, let point = record?.position(for: url) {
                Text(point.chapterName + (point.completed ? " · Finished" : point.pageCount > 0 ? " · Page \(point.pageIndex + 1) of \(point.pageCount)" : ""))
                    .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("manga-reading-progress")
            }
            if model.loading { ProgressView("Loading chapters…").font(.subheadline) }
            if let error = model.error {
                Text(error).font(.subheadline).foregroundStyle(.secondary)
                MangaSourceUpdateButton(source: title.source) { await loadChapters(force: true) }
                Button(model.needsVerification ? "Verify on website" : "Open source website / verify") { showWebsite = true }
                    .accessibilityIdentifier("manga-book-verify")
                Button("Try again") { Task { await loadChapters(force: true) } }
            }
            if let error = reading.error { Text(error).font(.caption).foregroundStyle(.orange) }
        }
    }
    private var seriesOptions: some View {
        Menu {
            Button("Refresh chapters", systemImage: "arrow.clockwise") { Task { await loadChapters(force: true) } }.disabled(model.loading || !sourceReady)
            Menu("Source", systemImage: "square.stack.3d.up") { sourceActions }
            Button("Source settings", systemImage: "slider.horizontal.3") { sourceSettings = true }.disabled(!sourceReady)
            Button("Website check and sign-in", systemImage: "checkmark.shield") { showWebsite = true }
            if seriesSaved {
                Divider()
                SavedCategoryMenu(seriesIDs: memberIDs) { choosingCategories = true }
            }
            Divider()
            Button("Arrange sections", systemImage: "rectangle.3.group") { arranging = true }.accessibilityIdentifier("series-arrange-reader")
        } label: { Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44) }
            .accessibilityLabel("Series options").accessibilityIdentifier("manga-series-options")
    }
    /// The source's name under the title, opening everything about sources:
    /// searching others, linked sources, linking, moving and the web pages.
    private var sourceMenu: some View {
        Menu { sourceActions } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.stack.3d.up").font(.caption2.weight(.semibold))
                Text(source.name).lineLimit(1)
                if memberIDs.count > 1 { Text("+\(memberIDs.count - 1)").foregroundStyle(.secondary) }
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.primary)
            .padding(.horizontal, 10).frame(minHeight: 30)
            .background(.white.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel("Source, \(source.name). Source options")
        .accessibilityIdentifier("manga-source-menu")
    }
    /// Titles to search other sources with: this one, its alternatives and its linked sources'.
    private var searchTitles: [String] {
        var names = [model.manga.title] + SeriesMatcher.alternativeTitles(in: model.manga.description)
        names += catalog.identities[title.id]?.titles ?? []
        names += reading.linkedSources(of: title.id).map(\.title.manga.title)
        return LibraryImportModel.unique(names)
    }
    @ViewBuilder private var sourceActions: some View {
        Section {
            NavigationLink(value: MangaSearchRoute(titles: searchTitles, linkingTo: linkingTo, origin: current)) {
                Label("Search all sources", systemImage: "magnifyingglass")
            }.accessibilityIdentifier("manga-source-global-search")
            if memberIDs.count > 1 {
                Button { comparingSources = true } label: {
                    Label("Linked sources", systemImage: "square.stack")
                    Text("Compare or switch \(memberIDs.count) sources")
                }.accessibilityIdentifier("manga-source-linked")
            }
            if seriesSaved {
                Button { linkingSeries = true } label: {
                    Label(memberIDs.count > 1 ? "Link another saved series…" : "Link with a saved series…", systemImage: "link.badge.plus")
                }.disabled(memberIDs.count >= MangaSeriesGroup.maximumMembers).accessibilityIdentifier("manga-link-series")
                Button { migrating = true } label: {
                    Label("Migrate to another source…", systemImage: "arrow.triangle.swap")
                    Text("Moves progress, bookmarks and categories")
                }.accessibilityIdentifier("manga-source-migrate")
            }
        }
        Section("Web") {
            if let page = SeriesWebPage.source(current, extensions: extensions) {
                Button { web = page } label: {
                    Label("Open in WebView", systemImage: "safari")
                    Text(source.name + " website")
                }.accessibilityIdentifier("manga-source-webview")
            }
            let others = reading.linkedSources(of: title.id).filter { $0.id != title.id }
                .compactMap { SeriesWebPage.source($0.title, extensions: extensions) }
            if !others.isEmpty {
                Menu {
                    ForEach(others) { page in Button(page.name) { web = page } }
                } label: { Label("Another source's website", systemImage: "globe") }
                    .accessibilityIdentifier("manga-source-webview-other")
            }
            if let link = seriesLink {
                Button { web = .mangaBaka(id: link.library.seriesID) } label: {
                    Label("Open MangaBaka page", systemImage: "books.vertical")
                    Text("Catalog entry and your list")
                }.accessibilityIdentifier("manga-source-mangabaka-web")
            }
            if let url = source.webURL(for: model.manga.url) {
                ShareLink(item: url) { Label("Share series", systemImage: "square.and.arrow.up") }
            }
        }
    }
    private var embeddedChapters: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            if extensions.loading || model.loading {
                ProgressView("Loading chapters…")
            }
            if let error = model.error {
                NoticeView(message: error) { Task { await loadChapters(force: true) } }
                MangaSourceUpdateButton(source: source) { await loadChapters(force: true) }
                Button(model.needsVerification ? "Verify on website" : "Open source website") { showWebsite = true }
            }
            LinkedSourcesBar(titleID: title.id, compact: true, switchSource: switchSource)
            if !extensions.loading && (!model.loading || !model.chapters.isEmpty) {
                Button(action: toggleSave) {
                    Label(seriesSaved ? "Saved series" : "Save series", systemImage: seriesSaved ? "bookmark.fill" : "bookmark")
                }.buttonStyle(.bordered).disabled(reading.loading || reading.unreadable)
                    .accessibilityIdentifier("manga-save-title")
                chapterSection
            }
        }.accessibilityIdentifier("mangabaka-linked-chapters")
    }
    private var chapterSection: some View {
        let preferences = chapterPreferences
        let options = preferences.options(for: title.id)
        let result = arrange(options)
        let groups = ChapterList.groups(model.chapters)
        let narrowed = (!filtersPaused && options.isFiltering) || !chapterQuery.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chapters").font(.title3.bold())
                    Text("\(model.chapters.count - readCount) unread").font(.caption).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Spacer()
                Menu {
                    if !chaptersOnly, let nextChapter { Button("Show current chapter", systemImage: "bookmark") { jump(to: nextChapter) } }
                    Button("Mark all as read", systemImage: "checkmark.circle") { confirmRead(model.chapters) }
                        .disabled(model.chapters.isEmpty || updatingChapters || reading.loading || reading.unreadable)
                    Button("Sort & filter", systemImage: "line.3.horizontal.decrease") { chapterOptionsShown = true }
                } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44) }
                    .accessibilityLabel("Chapter actions").accessibilityIdentifier("manga-chapter-actions")
            }
            StickyListHeader { stuck in
                ChapterListToolbar(total: model.chapters.count, groups: groups.count, matching: narrowed ? result.chapters.count : nil,
                                   sort: options.sort, descending: options.descending,
                                   filterCount: filtersPaused ? 0 : options.activeFilterCount, searching: searchChapters, stuck: stuck,
                                   toggleSearch: {
                                       withAnimation(AppMotion.content(reduceMotion)) { searchChapters.toggle() }
                                       if searchChapters { chapterSearchFocused = true } else { chapterQuery = "" }
                                   },
                                   flip: { var value = options; value.descending.toggle(); setChapterOptions(value) },
                                   openFilters: { chapterOptionsShown = true })
            } content: {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if searchChapters {
                        TextField("Chapter name or number", text: $chapterQuery).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                            .focused($chapterSearchFocused).submitLabel(.search)
                            .accessibilityIdentifier("manga-chapter-search")
                    }
                    if filtersPaused {
                        Button { filtersPaused = false } label: {
                            Label("Filters are off to show your current chapter. Turn them back on", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption).multilineTextAlignment(.leading)
                        }.buttonStyle(.plain).foregroundStyle(MangaStyle.accent)
                    }
                    if !model.loading && result.chapters.isEmpty && model.error == nil {
                        ContentUnavailableView {
                            Label(model.chapters.isEmpty ? "No chapters" : "No matching chapters", systemImage: "text.book.closed")
                        } description: {
                            Text(model.chapters.isEmpty ? "This source returned no chapters." : "Nothing matches your search and filters.")
                        } actions: {
                            if !model.chapters.isEmpty && options.isFiltering {
                                Button("Clear filters") { setChapterOptions(options.withoutFilters) }.accessibilityIdentifier("manga-chapter-clear-filters")
                            }
                        }
                    }
                    ForEach(result.chapters) { chapter in
                        chapterRow(chapter, alternates: result.alternates[chapter.url] ?? []).id("chapter:" + chapter.url)
                    }
                }.padding(.top, 6)
            }
        }
        .sheet(isPresented: $chapterOptionsShown) {
            ChapterListOptionsSheet(
                options: Binding(get: { chapterPreferences.options(for: title.id) }, set: { setChapterOptions($0) }),
                groups: groups, defaults: preferences.defaults, hasOwnSettings: preferences.hasOwnSettings(title.id),
                reset: {
                    var value = chapterPreferences; value.reset(title.id)
                    filtersPaused = false; chapterSettings = value.saved
                },
                saveAsDefault: {
                    var value = chapterPreferences; value.setDefaults(value.options(for: title.id)); chapterSettings = value.saved
                },
                applyEverywhere: {
                    var value = chapterPreferences; value.applyEverywhere(value.options(for: title.id)); chapterSettings = value.saved
                })
        }
    }
    private func chapterRow(_ chapter: SourceMangaChapter, alternates: [SourceMangaChapter] = []) -> some View {
        let isRead = record?.position(for: chapter.url)?.completed == true
        let isCurrent = record?.lastChapterURL == chapter.url
        let isBookmarked = record?.bookmarks?.contains(chapter.url) == true
        return HStack(spacing: 8) {
            Button { Task { await reading.mark(current, chapter: chapter, read: !isRead) } } label: {
                Image(systemName: isRead ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(isRead ? MangaStyle.accent : Color.secondary).frame(width: 44, height: 52)
            }.buttonStyle(.plain).disabled(updatingChapters || reading.loading || reading.unreadable)
                .accessibilityLabel((isRead ? "Mark unread: " : "Mark read: ") + chapter.name)
            Button { open(chapter) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(chapter.name.isEmpty ? "Chapter" : chapter.name).font(.subheadline.weight(.semibold))
                            if isBookmarked {
                                Image(systemName: "bookmark.fill").font(.caption2).foregroundStyle(.orange)
                                    .accessibilityLabel("Bookmarked")
                            }
                            if isCurrent { Text("Current").font(.caption2.weight(.semibold)).foregroundStyle(MangaStyle.accent) }
                        }
                        HStack(spacing: 6) {
                            if chapter.uploadedAt > 0 { Text(Date(timeIntervalSince1970: Double(chapter.uploadedAt) / 1000), style: .date) }
                            if let scanlator = MangaChapterBrowsing.scanlator(chapter.scanlator) { Text(scanlator).lineLimit(1) }
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if alternates.isEmpty { Image(systemName: "play.fill").font(.caption).foregroundStyle(MangaStyle.accent) }
                }.padding(.vertical, 14).padding(.trailing, alternates.isEmpty ? 12 : 0).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("manga-chapter-\(model.chapters.firstIndex(of: chapter) ?? 0)")
            if !alternates.isEmpty {
                // Other groups' versions of this chapter, folded away by group priority.
                Menu {
                    Section("Other versions") {
                        ForEach(alternates) { other in
                            Button(ChapterList.group(of: other), systemImage: "play") { open(other) }
                        }
                    }
                } label: {
                    Text("+\(alternates.count)").font(.caption.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(MangaStyle.accent.opacity(0.14), in: Capsule()).foregroundStyle(MangaStyle.accent)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.padding(.trailing, 6)
                    .accessibilityLabel("\(alternates.count) other \(alternates.count == 1 ? "version" : "versions")")
                    .accessibilityIdentifier("manga-chapter-versions")
            }
        }.background(isCurrent ? MangaStyle.accent.opacity(0.09) : Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .contextMenu {
                Button("Read from beginning", systemImage: "backward.end") { open(chapter, fromBeginning: true) }
                Button(isRead ? "Mark unread" : "Mark read", systemImage: "checkmark.circle") {
                    Task { await reading.mark(current, chapter: chapter, read: !isRead) }
                }.disabled(updatingChapters || reading.loading || reading.unreadable)
                Button(isBookmarked ? "Remove bookmark" : "Bookmark", systemImage: isBookmarked ? "bookmark.slash" : "bookmark") {
                    Task { await reading.bookmark(current, chapterURL: chapter.url, on: !isBookmarked) }
                }.disabled(reading.loading || reading.unreadable)
                if let index = model.chapters.firstIndex(of: chapter) {
                    Button("Mark read through this chapter", systemImage: "checkmark.circle.fill") { confirmRead(Array(model.chapters.prefix(index + 1))) }
                        .disabled(updatingChapters || reading.loading || reading.unreadable)
                }
                if !alternates.isEmpty {
                    Menu("Other versions", systemImage: "square.stack") {
                        ForEach(alternates) { other in Button(ChapterList.group(of: other)) { open(other) } }
                    }
                }
                if let url = source.webURL(for: chapter.url) { ShareLink(item: url) { Label("Share chapter", systemImage: "square.and.arrow.up") } }
            }
    }
    private func jump(to chapter: SourceMangaChapter) {
        chapterQuery = ""; searchChapters = false
        // Set filters aside, without changing them, when they hide the chapter.
        if !arrange(chapterPreferences.options(for: title.id)).chapters.contains(chapter) { filtersPaused = true }
        jumpURL = chapter.url; jumpToken = UUID()
    }
    private func confirmRead(_ chapters: [SourceMangaChapter]) { marking = chapters; confirmMark = true }
    /// Unsaving removes the whole series. Saving asks first when it looks like a saved series.
    private func toggleSave() {
        if seriesSaved {
            let id = title.id
            Task { await reading.unsaveSeries(id) }
            return
        }
        let title = current, chapters = model.chapters, mature = showMature
        Task {
            // The cover on screen counts too, so a series saved under another title is still recognized.
            let cover = await CoverFingerprints.ofShownCover(title, extensions: extensions)
            duplicate = await reading.saveOrAsk(title, chapters: chapters, cover: cover, showMature: mature)
        }
    }
    private var status: String {
        switch model.manga.status {
        case 1: return "Ongoing"
        case 2: return "Completed"
        case 3: return "Licensed"
        case 4: return "Finished"
        case 5: return "Cancelled"
        case 6: return "On hiatus"
        default: return "Manga & manhwa"
        }
    }
    private func open(_ chapter: SourceMangaChapter, fromBeginning: Bool = false) {
        reader = MangaReaderRoute(title: current, chapters: readingSequence(for: chapter), chapter: chapter, startAtBeginning: fromBeginning)
    }
    private func loadChapters(force: Bool = false) async {
        guard !Task.isCancelled, sourceReady, showMature || !matureSource else { return }
        await model.load(current, extensions: extensions, reading: reading, force: force || model.error != nil)
        guard !Task.isCancelled, resumeOnOpen, !resumed, model.error == nil,
              let chapter = MangaChapterSequence.nextToRead(model.chapters, record: record) else { return }
        resumed = true; open(chapter)
    }
    private var unavailableSource: some View {
        ContentUnavailableView {
            Label(installed?.enabled == false ? "Reading source disabled" : "Reading source unavailable", systemImage: "puzzlepiece.extension")
        } description: {
            Text("Saved source: " + title.source.name + ". Enable or install it to read again. You can change the source link from your library entry.")
        } actions: {
            if installed?.enabled == false {
                Button("Enable source") { Task { await extensions.setEnabled(title.source.extensionID, true) } }.disabled(extensions.busy)
            }
            Button("Manage extensions") { manageExtensions = true }.buttonStyle(.borderedProminent)
        }
    }
}
