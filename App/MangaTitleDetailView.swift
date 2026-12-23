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
    @State private var showsEveryTitle = false
    /// The cover's colour, for the header. Read once per cover and remembered.
    @State private var accent: PosterAccent?
    @State private var choosingLink = false
    /// Chapters picked for a bulk action; nil when not selecting.
    @State private var selection: Set<String>?
    @Environment(\.horizontalSizeClass) private var sizeClass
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
    @State private var saving: SeriesSaveRequest?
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
            // Genres sit beside the cover.
            return $0 != .genres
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
    private var preferredSequence: [SourceMangaChapter] {
        let options = chapterPreferences.options(for: title.id)
        guard options.groupMode == .priority || !options.hiddenGroups.isEmpty else { return model.chapters }
        let groupsOnly = ChapterListOptions(sort: .source, groupMode: options.groupMode, hiddenGroups: options.hiddenGroups, groupPriority: options.groupPriority)
        let sequence = ChapterList.arrange(model.chapters, options: groupsOnly, record: nil).chapters
        return sequence.isEmpty ? model.chapters : sequence
    }
    private func readingSequence(for chapter: SourceMangaChapter) -> [SourceMangaChapter] {
        let sequence = preferredSequence
        return sequence.contains(chapter) ? sequence : model.chapters
    }
    private var readCount: Int {
        let read = Set((record?.positions ?? []).filter(\.completed).map(\.chapterURL))
        return model.chapters.filter { read.contains($0.url) }.count
    }
    /// Start, continue or re-read, and the chapter that opens, in the groups being read.
    private var readingAction: SeriesReadingAction? { SeriesReadingAction(chapters: preferredSequence, record: record) }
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
            .seriesSaveSheet($saving)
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
            .task(id: current.coverAddress) {
                guard !chaptersOnly, showMature || !matureSource else { return }
                accent = CoverPalette.shared.remembered(current)
                if accent == nil { accent = await CoverPalette.shared.color(for: current, extensions: extensions) }
            }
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
                LazyVStack(alignment: .leading, spacing: 16) {
                    header
                    VStack(alignment: .leading, spacing: 12) {
                        actions
                        sourcesAndTracking
                    }.padding(.horizontal, 20)
                        // A container, so Read, the link controls and Status keep their own identifiers.
                        .accessibilityElement(children: .contain).accessibilityIdentifier("manga-primary-actions")
                    if visibleSections.isEmpty {
                        Text("Details are hidden. Use Arrange sections in the options menu to show more.")
                            .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 20)
                    }
                    ForEach(visibleSections) { section in detailSection(section).id(section.rawValue) }
                }.padding(.bottom, 100).frame(maxWidth: 1000).frame(maxWidth: .infinity)
                    .background(alignment: .top) { SeriesHeaderBackdrop(accent: accent ?? CoverPalette.shared.remembered(current)) }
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
        case .chapters: chapterSection.padding(.horizontal, 20)
        default: EmptyView()
        }
    }
    @ViewBuilder private var synopsis: some View {
        let text = model.manga.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            // Short enough to fit needs no button.
            let long = text.count > 150 || text.filter(\.isNewline).count > 2
            VStack(alignment: .leading, spacing: 4) {
                Text(text).font(.subheadline).foregroundStyle(.secondary).lineSpacing(2)
                    .lineLimit(expanded || !long ? nil : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { if long { withAnimation(AppMotion.content(reduceMotion)) { expanded.toggle() } } }
                    .accessibilityIdentifier("manga-synopsis")
                if long {
                    Button(expanded ? "Show Less" : "Read More") { withAnimation(AppMotion.content(reduceMotion)) { expanded.toggle() } }
                        .font(.subheadline.weight(.semibold)).buttonStyle(.plain).foregroundStyle(MangaStyle.accent)
                        .frame(minHeight: 32).contentShape(Rectangle())
                        .accessibilityIdentifier("manga-synopsis-toggle")
                }
            }.padding(.horizontal, 20)
        }
    }

    // MARK: Header

    private var alternativeTitles: [String] {
        let shown = SavedIdentity.normalize(model.manga.title)
        let names = SeriesMatcher.alternativeTitles(in: model.manga.description) + (catalog.identities[title.id]?.titles ?? [])
        return LibraryImportModel.unique(names).filter { SavedIdentity.normalize($0) != shown }
    }
    private var genreNames: [String] {
        var seen = Set<String>()
        return model.manga.genreNames.filter { seen.insert($0.lowercased()).inserted }
    }
    private var header: some View {
        let width: CGFloat = sizeClass == .regular ? 168 : 118
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                Button { coverPreview = AnimeImagePreview.cover(of: current) } label: {
                    MangaCover(title: current, width: width).frame(width: width, height: width * 1.45)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.12)))
                        .shadow(color: .black.opacity(0.28), radius: 10, y: 5)
                }.buttonStyle(.plain).disabled(current.coverAddress.isEmpty)
                    .accessibilityLabel("Enlarge series cover").accessibilityIdentifier("manga-series-cover")
                VStack(alignment: .leading, spacing: 7) {
                    Text(model.manga.title).font(.title2.bold()).lineLimit(4).minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("manga-detail-title")
                    let others = alternativeTitles
                    if !others.isEmpty {
                        Text(others.prefix(8).joined(separator: " · ")).font(.caption).foregroundStyle(.primary.opacity(0.72))
                            .lineLimit(showsEveryTitle ? nil : 2)
                            .onTapGesture { withAnimation(AppMotion.content(reduceMotion)) { showsEveryTitle.toggle() } }
                            .accessibilityLabel("Also known as " + others.prefix(8).joined(separator: ", "))
                            .accessibilityIdentifier("manga-alternative-titles")
                    }
                    if let credit = model.manga.creditLine {
                        Text(credit).font(.subheadline.weight(.medium)).foregroundStyle(.primary.opacity(0.8)).lineLimit(2)
                            .accessibilityIdentifier("manga-credit")
                    }
                    if layout.visible.contains(.genres) && !genreNames.isEmpty { genreChips }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            metadata
        }.padding(.horizontal, 20).padding(.top, 10).frame(maxWidth: .infinity, alignment: .leading)
    }
    /// Small, on one line, and scrolled sideways, so many genres take no more room than one.
    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(genreNames, id: \.self) {
                    Text($0).font(.caption2.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 5)
                        .background(.primary.opacity(0.12), in: Capsule())
                }
            }.padding(.trailing, 20)
        }
        .padding(.trailing, -20)
        .accessibilityIdentifier("manga-genres")
    }
    /// Status, source and chapter count on one line.
    private var metadata: some View {
        ViewThatFits(in: .horizontal) {
            metadataRow
            ScrollView(.horizontal, showsIndicators: false) { metadataRow }
        }
    }
    private var metadataRow: some View {
        HStack(spacing: 10) {
            // Lists rarely carry a status, so it's unknown only once the details are in.
            if model.manga.publicationStatus.isKnown || !model.loading {
                HStack(spacing: 5) {
                    Image(systemName: model.manga.publicationStatus.symbol).foregroundStyle(model.manga.publicationStatus.color).accessibilityHidden(true)
                    Text(model.manga.publicationStatus.label).lineLimit(1)
                        .accessibilityLabel("Publication status: " + model.manga.publicationStatus.label)
                        .accessibilityIdentifier("manga-publication-status")
                }
                metadataDivider
            }
            sourceMenu
            if !model.chapters.isEmpty {
                metadataDivider
                Text("\(model.chapters.count.formatted()) ch.").monospacedDigit().lineLimit(1)
                    .accessibilityLabel("\(model.chapters.count) chapters").accessibilityIdentifier("manga-chapter-count")
            }
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, 14).frame(minHeight: 40)
        .background(.primary.opacity(0.10), in: Capsule())
    }
    private var metadataDivider: some View {
        Rectangle().fill(.primary.opacity(0.22)).frame(width: 1, height: 14).accessibilityHidden(true)
    }

    // MARK: Actions

    /// Read, with the chapter as the smaller line, and Save beside it.
    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let action = readingAction {
                    Button { open(action.chapter) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: action.kind == .reread ? "arrow.counterclockwise" : "play.fill").font(.headline)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(action.title).font(.headline)
                                if !action.chapter.name.isEmpty { Text(action.chapter.name).font(.caption).opacity(0.78).lineLimit(1) }
                            }
                        }
                        .frame(maxWidth: .infinity).frame(minHeight: 54).padding(.horizontal, 14)
                        .foregroundStyle(Theme.onAccent)
                        .background(MangaStyle.accent, in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(action.title + ", " + action.chapter.name).accessibilityIdentifier("manga-read")
                } else if model.loading || extensions.loading {
                    HStack(spacing: 10) { ProgressView(); Text("Loading chapters…").font(.subheadline.weight(.medium)) }
                        .frame(maxWidth: .infinity).frame(minHeight: 54).background(.primary.opacity(0.08), in: Capsule())
                } else {
                    Text(model.error == nil ? "No chapters to read" : "Chapters couldn't be loaded").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).frame(minHeight: 54).background(.primary.opacity(0.06), in: Capsule())
                }
                Button(action: toggleSave) {
                    Image(systemName: seriesSaved ? "bookmark.fill" : "bookmark").font(.title3.weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(seriesSaved ? MangaStyle.accent : Color.primary)
                        .frame(width: 54, height: 54)
                        .background(seriesSaved ? MangaStyle.accent.opacity(0.16) : Color.primary.opacity(0.10), in: Circle())
                        .contentShape(Circle())
                }.buttonStyle(.plain).disabled(reading.loading || reading.unreadable)
                    .accessibilityLabel(seriesSaved ? "Saved series" : "Save series")
                    .accessibilityHint(seriesSaved ? "Changes its categories or removes it" : "Saves it to My Library and asks for categories")
                    .accessibilityIdentifier("manga-save-title")
            }
            progress
            if let error = model.error {
                Text(error).font(.subheadline).foregroundStyle(.secondary)
                MangaSourceUpdateButton(source: title.source) { await loadChapters(force: true) }
                HStack(spacing: 10) {
                    Button("Try again") { Task { await loadChapters(force: true) } }
                    Button(model.needsVerification ? "Verify on website" : "Open source website / verify") { showWebsite = true }
                        .accessibilityIdentifier("manga-book-verify")
                }.font(.subheadline).buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
            if let error = reading.error { Text(error).font(.caption).foregroundStyle(.orange) }
        }
    }
    @ViewBuilder private var progress: some View {
        let point = record?.lastChapterURL.flatMap { record?.position(for: $0) }
        let read = readCount
        if point != nil || read > 0 {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if let point {
                        Text(point.chapterName + (point.completed ? " · Finished" : point.pageCount > 0 ? " · Page \(point.pageIndex + 1) of \(point.pageCount)" : ""))
                            .lineLimit(1).accessibilityIdentifier("manga-reading-progress")
                    }
                    Spacer(minLength: 0)
                    if !model.chapters.isEmpty {
                        Text("\(read) / \(model.chapters.count) read").monospacedDigit().layoutPriority(1)
                    }
                }.font(.caption).foregroundStyle(.secondary)
                if !model.chapters.isEmpty {
                    ProgressView(value: Double(read), total: Double(model.chapters.count)).tint(MangaStyle.accent)
                        .accessibilityLabel("Chapters read")
                }
            }.padding(.horizontal, 4)
        }
    }
    /// Where the series is saved, linked and tracked: one line until it's opened.
    private var sourcesAndTracking: some View {
        SeriesStatusCard(titleID: title.id, title: "Sources & tracking", alwaysShown: true,
                         link: linkingTo == nil ? { choosingLink = true } : nil) { open in
            LinkedSourcesBar(titleID: title.id, showsSummary: open, embedded: true, switchSource: switchSource)
            MangaSourceLinkControl(title: current, requestedTarget: linkingTo, chapters: model.chapters, expanded: open, choosing: $choosingLink)
            if open {
                HStack(spacing: 8) {
                    if let link = seriesLink { linkedPill(link) }
                    NavigationLink(value: MangaSearchRoute(titles: searchTitles, linkingTo: linkingTo, origin: current)) {
                        Label("Search all sources", systemImage: "magnifyingglass")
                    }.font(.caption.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                        .accessibilityIdentifier("manga-management-search")
                }.padding(.top, 10)
            }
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
                Text(source.name).lineLimit(1)
                if memberIDs.count > 1 { Text("+\(memberIDs.count - 1)").foregroundStyle(.secondary) }
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary).frame(minHeight: 40).contentShape(Rectangle())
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
        let members = reading.linkedSources(of: title.id).filter { showMature || !$0.title.source.adult || $0.id == title.id }
        if members.count > 1 {
            Section("Read from") {
                ForEach(members) { member in
                    MenuChoice(title: member.title.source.name, selected: member.id == title.id) {
                        guard member.id != title.id else { return }
                        Task { await reading.setPreferred(member.id) }
                        switchSource(member.title)
                    }
                }
            }
        }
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
            if let link = seriesLink, linkingTo == nil {
                NavigationLink(value: LinkedSeriesRoute(link: link)) { Label("Open series page", systemImage: "book.pages") }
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
        // Looked up once for the list: a series can have thousands of chapters.
        let points = Dictionary((record?.positions ?? []).map { ($0.chapterURL, $0) }, uniquingKeysWith: { _, latest in latest })
        let places = Dictionary(model.chapters.enumerated().map { ($0.element.url, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let shared = ChapterList.sharedGroup(groups)
        return VStack(alignment: .leading, spacing: 4) {
            StickyListHeader { stuck in
                if let selection {
                    ChapterSelectionBar(count: selection.count, total: result.chapters.count, busy: updatingChapters || reading.loading || reading.unreadable, stuck: stuck,
                                        cancel: { select(nil) },
                                        selectAll: { select(Set(result.chapters.map(\.url))) },
                                        selectUnread: { select(Set(result.chapters.map(\.url).filter { points[$0]?.completed != true })) },
                                        mark: { markSelection(read: $0) }, bookmark: { bookmarkSelection($0) })
                } else {
                    ChapterListToolbar(total: model.chapters.count, groups: groups.count, matching: narrowed ? result.chapters.count : nil,
                                       sort: options.sort, descending: options.descending,
                                       filterCount: filtersPaused ? 0 : options.activeFilterCount, searching: searchChapters, stuck: stuck,
                                       unread: model.chapters.isEmpty ? nil : model.chapters.count - readCount,
                                       updated: ChapterList.latestUpload(model.chapters), onlyGroup: shared, menu: AnyView(chapterActions),
                                       toggleSearch: {
                                           withAnimation(AppMotion.content(reduceMotion)) { searchChapters.toggle() }
                                           if searchChapters { chapterSearchFocused = true } else { chapterQuery = "" }
                                       },
                                       flip: { var value = options; value.descending.toggle(); setChapterOptions(value) },
                                       openFilters: { chapterOptionsShown = true })
                }
            } content: {
                LazyVStack(alignment: .leading, spacing: 8) {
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
                    LazyVStack(spacing: 0) {
                        ForEach(result.chapters) { chapter in
                            chapterRow(chapter, index: places[chapter.url] ?? 0, point: points[chapter.url],
                                       showsGroup: shared == nil, first: chapter.url == result.chapters.first?.url,
                                       last: chapter.url == result.chapters.last?.url,
                                       alternates: result.alternates[chapter.url] ?? []).id("chapter:" + chapter.url)
                        }
                    }
                }.padding(.top, 4)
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
    /// Behind the toolbar's last button.
    @ViewBuilder private var chapterActions: some View {
        let locked = model.chapters.isEmpty || updatingChapters || reading.loading || reading.unreadable
        if !chaptersOnly, let chapter = readingAction?.chapter {
            Button("Show current chapter", systemImage: "scope") { jump(to: chapter) }
        }
        if let latest = preferredSequence.last {
            Button("Read latest chapter", systemImage: "forward.end") { open(latest) }.accessibilityIdentifier("manga-read-latest")
        }
        Button("Select chapters", systemImage: "checkmark.circle.badge.questionmark") { select([]) }
            .disabled(locked).accessibilityIdentifier("manga-chapter-select")
        Divider()
        Button("Mark all as read", systemImage: "checkmark.circle") { confirmRead(model.chapters) }.disabled(locked)
        Button("Sort & filter", systemImage: "line.3.horizontal.decrease") { chapterOptionsShown = true }
    }
    private func select(_ value: Set<String>?) {
        withAnimation(AppMotion.content(reduceMotion)) { selection = value }
    }
    /// The picked chapters, in reading order. Picks a filter has since hidden count too.
    private var selectedChapters: [SourceMangaChapter] { model.chapters.filter { selection?.contains($0.url) == true } }
    private func markSelection(read: Bool) {
        let chapters = selectedChapters
        guard !chapters.isEmpty, !updatingChapters else { return }
        updatingChapters = true
        Task { await reading.mark(current, chapters: chapters, read: read); updatingChapters = false; select(nil) }
    }
    private func bookmarkSelection(_ on: Bool) {
        let urls = selectedChapters.map(\.url)
        guard !urls.isEmpty, !updatingChapters else { return }
        updatingChapters = true
        Task { await reading.bookmark(current, chapterURLs: urls, on: on); updatingChapters = false; select(nil) }
    }
    private func chapterRow(_ chapter: SourceMangaChapter, index: Int, point: MangaReadingPosition?, showsGroup: Bool,
                            first: Bool, last: Bool, alternates: [SourceMangaChapter]) -> some View {
        let isRead = point?.completed == true
        let isBookmarked = record?.bookmarks?.contains(chapter.url) == true
        let part = point.flatMap { !$0.completed && $0.pageCount > 0 && ($0.pageIndex > 0 || $0.fraction > 0) ? "Page \($0.pageIndex + 1) of \($0.pageCount)" : nil }
        let picked = selection.map { $0.contains(chapter.url) }
        let locked = updatingChapters || reading.loading || reading.unreadable
        let shape = UnevenRoundedRectangle(topLeadingRadius: first ? 16 : 0, bottomLeadingRadius: last ? 16 : 0,
                                           bottomTrailingRadius: last ? 16 : 0, topTrailingRadius: first ? 16 : 0, style: .continuous)
        return HStack(spacing: 0) {
            Button {
                guard var chosen = selection else { open(chapter); return }
                if chosen.remove(chapter.url) == nil { chosen.insert(chapter.url) }
                select(chosen)
            } label: {
                ChapterRowLabel(chapter: chapter, read: isRead, current: record?.lastChapterURL == chapter.url, bookmarked: isBookmarked,
                                isNew: ChapterList.isNew(chapter, read: isRead), progress: part,
                                group: showsGroup ? MangaChapterBrowsing.scanlator(chapter.scanlator) : nil, picked: picked)
            }.buttonStyle(.plain)
                .accessibilityValue(isRead ? "Read" : part ?? "Unread")
                .accessibilityAddTraits(picked == true ? .isSelected : [])
                .accessibilityIdentifier("manga-chapter-\(index)")
            if !alternates.isEmpty && selection == nil {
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
        }
        .background(Theme.surface)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.border).frame(height: 1).padding(.leading, 14) } }
        .clipShape(shape)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contextMenu {
            Button(isRead ? "Mark as unread" : "Mark as read", systemImage: isRead ? "circle.dashed" : "checkmark.circle") {
                Task { await reading.mark(current, chapter: chapter, read: !isRead) }
            }.disabled(locked)
            Button("Mark previous as read", systemImage: "checkmark.circle.fill") { confirmRead(ChapterList.before(chapter, in: model.chapters)) }
                .disabled(locked || index == 0)
            Button(isBookmarked ? "Remove bookmark" : "Bookmark", systemImage: isBookmarked ? "bookmark.slash" : "bookmark") {
                Task { await reading.bookmark(current, chapterURL: chapter.url, on: !isBookmarked) }
            }.disabled(reading.loading || reading.unreadable)
            Button("Select chapters", systemImage: "checkmark.circle.badge.questionmark") { select([chapter.url]) }.disabled(locked)
            Divider()
            Button("Read from beginning", systemImage: "backward.end") { open(chapter, fromBeginning: true) }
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
    /// A saved series opens its categories, where it can also be removed. Saving
    /// asks for categories, and first whether it's a series already saved.
    private func toggleSave() {
        if seriesSaved {
            saving = .categories(SeriesCategoryRequest(title: current, saved: true))
            return
        }
        let title = current, chapters = model.chapters, mature = showMature
        Task {
            // The cover on screen counts too, so a series saved under another title is still recognized.
            let cover = await CoverFingerprints.ofShownCover(title, extensions: extensions)
            saving = await reading.beginSave(title, chapters: chapters, cover: cover, showMature: mature)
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
