import SwiftUI
import AnimeCore

/// A linked series opens one page wherever it is opened from (Library, Saved
/// series, Explore): its MangaBaka page with the source's chapters first. When
/// MangaBaka cannot be reached, the saved source page is offered instead.
struct LinkedSavedStoryView: View {
    @EnvironmentObject private var account: MangaBakaStore
    let link: MangaSourceLink
    @State private var series: MangaBakaSeries?
    @State private var error: String?
    @State private var retry = 0
    var body: some View {
        Group {
            if let series {
                MangaBakaDetailView(series: series).id(series.id)
            } else if let error {
                ContentUnavailableView {
                    Label("Series details unavailable", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try again") { retry += 1 }.buttonStyle(.borderedProminent)
                    NavigationLink("Open \(link.title.source.name)", value: MangaTitleRoute(title: link.title))
                }
            } else {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.background(Theme.background)
        .task(id: retry) {
            guard series == nil else { return }
            error = nil
            if account.profile?.id == link.library.accountID, let known = account.entries[link.library.seriesID]?.series {
                series = known
                return
            }
            do {
                let loaded = try await account.api.details(id: link.library.seriesID)
                try Task.checkCancellation()
                series = loaded
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}

struct MangaBakaDetailView: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var sourceLinks: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabIndicator
    @State private var choosingCategories = false
    @State private var web: SeriesWebPage?
    @State private var migrating = false
    @AppStorage("series.layout.manga.v1") private var sectionOrder = ""
    @State var series: MangaBakaSeries
    private var linkedSource: MangaSourceLink? {
        guard series.type != "novel", let target = account.sourceLinkTarget(for: series) else { return nil }
        return sourceLinks.link(for: target)
    }
    /// The source the Read tab shows: the linked title, or the source the person
    /// chose when that title is linked with other sources.
    private var readingTitle: MangaTitleReference? {
        linkedSource.map { reading.preferredTitle(for: $0.title.id) ?? $0.title }
    }
    /// Every saved source of the linked series, for categories.
    /// The MangaBaka cover, then each linked source's cover, to swipe between.
    private var coverGallery: [AnimeImagePreview] {
        let sources = linkedSource.map { reading.linkedSources(of: $0.title.id).map(\.title) } ?? []
        return AnimeImagePreview.seriesCovers(mangaBaka: series, sources: sources)
    }
    private var linkedIDs: [String] {
        guard let linkedSource else { return [] }
        return reading.linkedSources(of: linkedSource.title.id).map(\.id)
    }
    @State private var error: String?
    @State private var editing = false
    @State private var signingIn = false
    @State private var expanding = false
    @State private var linksExpanded = false
    @State private var refreshToken = 0
    @State private var preview: AnimeImagePreview?
    @State private var selectedTab = MangaTab.read
    /// Set once the person picks a tab, so a source link that loads late does not move them.
    @State private var pickedTab = false
    @State private var arranging = false
    @State private var navigationTitleVisible = true
    private enum MangaTab: String, CaseIterable { case read = "Read", info = "More Info", similar = "Similar" }
    private var tabs: [MangaTab] {
        var result: [MangaTab] = [.info]
        if hasReadingTab { result.insert(.read, at: 0) }
        if layout.visible.contains(.related) { result.append(.similar) }
        return result
    }
    /// A series linked to a reading source looks the same wherever it is opened
    /// (Library, Saved series, Explore): Chapters tab shown and selected first.
    private var hasReadingTab: Bool { layout.visible.contains(.reading) || linkedSource != nil }
    init(series: MangaBakaSeries) {
        _series = State(initialValue: series)
        let saved = UserDefaults.standard.string(forKey: "series.layout.manga.v1") ?? ""
        _selectedTab = State(initialValue: SeriesDetailLayout(page: .manga, saved: saved).visible.contains(.reading) ? .read : .info)
    }
    private var entry: MangaBakaLibraryEntry? { account.entries[series.id] }
    private var layout: SeriesDetailLayout { SeriesDetailLayout(page: .manga, saved: sectionOrder) }
    private var visibleSections: [SeriesDetailSection] {
        layout.visible.filter { section in
            if [.watchlist, .reading, .synopsis, .related].contains(section) { return false }
            if section == .coverage { return series.animeAdaptation.map { $0.exists || $0.hasCoverage } == true }
            return true
        }
    }
    private var publishers: [MangaBakaPublisher] {
        Array(Set(series.publishers.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }))
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var body: some View {
        detailScroll.seriesPosterSizing().ignoresSafeArea(.container, edges: .top)
            .stickyListSpace()
            .background(Theme.background).navigationTitle(series.displayTitle).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar).companionDockHidden()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(series.displayTitle).font(.headline).lineLimit(1)
                        .opacity(navigationTitleVisible ? 1 : 0)
                        .accessibilityHidden(!navigationTitleVisible)
                        .accessibilityIdentifier("mangabaka-navigation-title")
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: navigationTitleVisible)
                }
                ToolbarItem(placement: .topBarTrailing) { optionsMenu }
            }
            .onChange(of: series.id) { _, _ in navigationTitleVisible = true }
            .navigationDestination(for: MangaBakaAnimeRoute.self) { route in
                AnimeDetailView(mediaID: route.id).id(route.id)
                    .environment(\.animeDetailContext, true).toolbar(.visible, for: .navigationBar)
                    .animeNavigation().mangaBakaNavigation()
            }
            .navigationDestination(for: MangaBakaAnimeSearchRoute.self) { route in
                DiscoveryBrowseView(category: .trending, selection: .current(), initialQuery: route.title)
                    .id(route).toolbar(.visible, for: .navigationBar).animeNavigation().mangaBakaNavigation()
            }
            .task(id: account.connectionID) { await reload() }
            .task { await sourceLinks.load() }
            .refreshable { refreshToken += 1; await reload(refresh: true) }
            .sheet(isPresented: $editing) { AppNavigationStack { MangaBakaTrackingView(series: series) } }
            .sheet(isPresented: $arranging) { AppNavigationStack { SeriesLayoutEditor(page: .manga) } }
            .seriesWebBrowser($web)
            .sheet(isPresented: $migrating) {
                SeriesMigrationView(preselected: linkedIDs, startsSearching: true, from: readingTitle?.id)
            }
            .sheet(isPresented: $choosingCategories) {
                if !linkedIDs.isEmpty {
                    AppNavigationStack { SavedCategoryPicker(seriesIDs: linkedIDs) }.presentationDetents([.medium, .large])
                }
            }
            .sheet(isPresented: $signingIn) {
                AppNavigationStack { MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { signingIn = false } } } }
            }
            .fullScreenCover(item: $preview) { AnimeImageViewer(preview: $0, gallery: coverGallery) }
            .onChange(of: preferences.mangaBakaContent) { _, _ in preview = nil }
            .onChange(of: tabs) { _, value in if !value.contains(selectedTab) { selectedTab = .info } }
            .onChange(of: linkedSource?.title.id, initial: true) { _, linked in
                if linked != nil, !pickedTab { selectedTab = .read }
            }
    }
    private var detailScroll: some View {
        ScrollView {
            if series.isVisible(contentFilter: preferences.mangaBakaContent) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    CinematicMangaHero(series: series) { url in
                        preview = coverGallery.first ?? AnimeImagePreview(url: url, title: series.displayTitle, source: "MangaBaka", thumbnail: series.coverURL)
                    }
                    introduction.padding(.horizontal, 20).padding(.bottom, 20).readableContent(width: 1060)
                    tabPicker
                    VStack(alignment: .leading, spacing: 22) {
                        if let notice = account.notice { Text(notice).font(.caption).foregroundStyle(.mint) }
                        if let error { NoticeView(message: error) { Task { await reload(refresh: true) } } }
                        tabContent
                        MangaBakaAttribution(providers: series.providers)
                    }.id(selectedTab).transition(AppMotion.replacement(reduceMotion))
                        .padding(20).padding(.bottom, 28).readableContent(width: 1060)
                }.background(SeriesScrollTitleObserver { visible in
                    navigationTitleVisible = visible
                }.id(series.id))
            } else { ContentUnavailableView("Hidden by content settings", systemImage: "eye.slash").padding(.top, 120) }
        }.ignoresSafeArea(.container, edges: .top).contentMargins(.top, 0, for: .scrollContent)
            .accessibilityIdentifier("mangabaka-detail-scroll")
    }
    private var introduction: some View {
        VStack(alignment: .leading, spacing: 16) {
            if (hasReadingTab && linkedSource == nil) || layout.visible.contains(.watchlist) {
                HStack(spacing: 12) {
                    if hasReadingTab && linkedSource == nil { readAction }
                    if layout.visible.contains(.watchlist) {
                        Button { editEntry() } label: {
                            Image(systemName: entry == nil ? "plus" : "checkmark").font(.title2.weight(.semibold))
                                .frame(width: 60, height: 60).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(.plain).foregroundStyle(Theme.accent).disabled(account.connecting || !account.saving.isEmpty)
                            .accessibilityLabel(entry == nil ? "Add to library and choose status" : "Edit reading status and progress")
                            .accessibilityIdentifier("mangabaka-library-status")
                    }
                }
            }
            if let readingTitle {
                Button {
                    pickedTab = true
                    withAnimation(AppMotion.page(reduceMotion)) { selectedTab = .read }
                } label: { LinkedPill(text: "Reading on " + readingTitle.source.name) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Linked to \(readingTitle.source.name). Show chapters")
                    .accessibilityIdentifier("mangabaka-linked-pill")
            }
            if let entry {
                HStack(spacing: 8) {
                    TrackingStatusBadge(tone: TrackingStatusTone(reading: entry.state),
                        label: MangaBakaReadingStatus(rawValue: entry.state)?.label ?? entry.state.capitalized,
                        reading: true, identifier: "mangabaka-detail-list-status")
                    Text("Chapter " + (entry.chapter ?? 0).formatted()).font(.caption).foregroundStyle(.secondary)
                }
            }
            MangaBakaBadges(series: series)
            if layout.visible.contains(.synopsis) { story }
        }
    }
    private var readAction: some View {
        Button {
            if series.type == "novel" { withAnimation(AppMotion.page(reduceMotion)) { selectedTab = .read } }
            else { navigation.openMangaSearch(titles: series.searchTitles, linkingTo: account.sourceLinkTarget(for: series)) }
        } label: { readLabel(series.type == "novel" ? "Reading options" : "Find a reading source") }
            .buttonStyle(.plain).accessibilityIdentifier("mangabaka-read-now")
    }
    private func readLabel(_ title: String) -> some View {
        Label(title, systemImage: "book.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 60)
            .foregroundStyle(Theme.background).background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
    }
    private var tabPicker: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                Button {
                    pickedTab = true
                    withAnimation(AppMotion.page(reduceMotion)) { selectedTab = tab }
                } label: {
                    VStack(spacing: 14) {
                        Text(tab == .read && linkedSource != nil ? "Chapters" : tab.rawValue).font(.subheadline.weight(selectedTab == tab ? .bold : .medium))
                            .foregroundStyle(selectedTab == tab ? .primary : .secondary).frame(maxWidth: .infinity)
                        ZStack {
                            Color.clear.frame(height: 3)
                            if selectedTab == tab { Capsule().fill(Theme.accent).frame(height: 3).matchedGeometryEffect(id: "manga-tab", in: tabIndicator) }
                        }
                    }.padding(.top, 14).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
                    .accessibilityIdentifier("mangabaka-tab-" + tab.rawValue)
            }
        }.background(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
    @ViewBuilder private var tabContent: some View {
        switch selectedTab {
        case .read: readingSource
        case .info:
            if visibleSections.isEmpty { Text("Sections are hidden. Use Customize sections to show more.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(visibleSections) { section in detailSection(section).id(section.rawValue) }
        case .similar:
            detailSection(.related)
            MangaBakaSeriesStacks(series: series)
        }
    }
    private var optionsMenu: some View {
        Menu {
            Button("Customize sections", systemImage: "slider.horizontal.3") { arranging = true }
            Button("Edit reading status", systemImage: "square.and.pencil", action: editEntry)
                .disabled(account.connecting || !account.saving.isEmpty)
            Button("MangaBaka account", systemImage: "person.crop.circle") { signingIn = true }
            Section("Web") {
                Button { web = .mangaBaka(series) } label: {
                    Label("Open MangaBaka page", systemImage: "books.vertical")
                    Text("Opens in AniNext")
                }.accessibilityIdentifier("mangabaka-open-webview")
                if let readingTitle, let page = SeriesWebPage.source(readingTitle, extensions: extensions) {
                    Button { web = page } label: {
                        Label("Open \(readingTitle.source.name) website", systemImage: "globe")
                        Text("Reading source, opens in AniNext")
                    }.accessibilityIdentifier("mangabaka-open-source-webview")
                }
                let others = linkedIDs.filter { $0 != readingTitle?.id }
                    .compactMap { reading.record($0).flatMap { SeriesWebPage.source($0.title, extensions: extensions) } }
                if !others.isEmpty {
                    Menu {
                        ForEach(others) { page in Button(page.name) { web = page } }
                    } label: { Label("Another source's website", systemImage: "globe") }
                }
            }
            if let linkedSource, let readingTitle {
                Menu("Reading source", systemImage: "square.stack.3d.up") {
                    NavigationLink(value: MangaSearchRoute(titles: series.searchTitles, linkingTo: linkedSource.library, origin: readingTitle)) {
                        Label("Search all sources", systemImage: "magnifyingglass")
                    }
                    if linkedIDs.contains(where: { reading.record($0)?.saved == true }) {
                        Button("Migrate to another source…", systemImage: "arrow.triangle.swap") { migrating = true }
                            .accessibilityIdentifier("mangabaka-migrate-source")
                    }
                }.accessibilityIdentifier("mangabaka-reading-source-menu")
            }
            if linkedIDs.contains(where: { reading.record($0)?.saved == true }) {
                Divider()
                SavedCategoryMenu(seriesIDs: linkedIDs) { choosingCategories = true }
            }
        } label: { Image(systemName: "ellipsis").frame(width: 32, height: 32) }
            .accessibilityLabel("Series options")
    }
    private func editEntry() { if account.connected { editing = true } else { signingIn = true } }
    @ViewBuilder private func detailSection(_ section: SeriesDetailSection) -> some View {
        switch section {
        case .watchlist: actions
        case .reading: readingSource
        case .synopsis: story
        case .publication:
            DetailCard(title: "Information") {
                metadata
                if !series.sourceRatings.isEmpty { DisclosureGroup("Ratings across sources") { sourceRatings } }
            }
        case .artwork:
            DetailCard(title: "Artwork & covers") {
                MangaBakaCoverGallery(series: series, refreshToken: refreshToken)
            }.accessibilityIdentifier("series-artwork")
        case .related:
            DetailCard(title: "Related & recommendations") {
                ForEach(MangaBakaRelatedKind.allCases, id: \.self) { kind in
                    MangaBakaRelatedSection(series: series, kind: kind, refreshToken: refreshToken).id(kind.rawValue)
                }
            }.accessibilityIdentifier("series-related")
        case .adaptations: MangaBakaAnimeSection(series: series, refreshToken: refreshToken)
        case .coverage: animeCoverage
        case .tags: MangaBakaSeriesTags(series: series)
        case .links: officialLinks
        default: EmptyView()
        }
    }
    private var actions: some View {
        Button { if account.connected { editing = true } else { signingIn = true } } label: {
            HStack {
                Image(systemName: entry == nil ? "plus" : "checkmark.circle.fill")
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.map { MangaBakaReadingStatus(rawValue: $0.state)?.label ?? $0.state.capitalized } ?? "Add to My Library").font(.headline)
                    if let entry { Text("Chapter \(entry.chapter ?? 0, specifier: "%g") · Edit progress").font(.caption) }
                    else if !account.connected { Text("Connect your MangaBaka account").font(.caption) }
                }
                Spacer(); Image(systemName: "chevron.right")
            }.padding(16).foregroundStyle(Theme.background).background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }
    @ViewBuilder private var story: some View {
        if !series.synopsis.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("The story").font(.title3.bold())
                Text(series.synopsis).font(.body).foregroundStyle(.secondary).lineLimit(expanding ? nil : 4)
                Button(expanding ? "Show less" : "Read more") { expanding.toggle() }.font(.subheadline.bold())
            }
        }
    }
    private var metadata: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !series.authors.isEmpty { LabeledContent("Story", value: series.authors.joined(separator: ", ")) }
            if !series.artists.isEmpty { LabeledContent("Art", value: series.artists.joined(separator: ", ")) }
            if let start = series.publishedStart { LabeledContent("Publication began", value: start) }
            if let end = series.publishedEnd { LabeledContent("Publication ended", value: end) }
            if !publishers.isEmpty {
                Text("Publishers").foregroundStyle(.secondary)
                MangaBakaFlowLayout {
                    ForEach(publishers, id: \.self) { publisher in
                        NavigationLink(value: MangaBakaBrowseRoute(query: .init(publisher: publisher))) {
                            HStack(spacing: 6) { Text(publisher.name); Image(systemName: "chevron.right").font(.caption2) }
                                .font(.subheadline.weight(.medium)).foregroundStyle(.mint)
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .background(Color.mint.opacity(0.1), in: Capsule())
                        }.buttonStyle(.plain).accessibilityLabel("Browse series from " + publisher.name)
                    }
                }
            }
            if !series.titles.isEmpty { alternativeTitles }
        }.font(.subheadline)
    }
    private var alternativeTitles: some View {
        DisclosureGroup("Alternative titles (\(series.titles.count))") {
            ForEach(Array(series.titles.enumerated()), id: \.offset) { _, title in
                HStack(alignment: .top, spacing: 12) {
                    Text(title.language.uppercased()).font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
                    Text(title.title).font(.subheadline).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.vertical, 4)
            }
        }
    }
    @ViewBuilder private var sourceRatings: some View {
        if !series.sourceRatings.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Community ratings").font(.headline)
                MangaBakaFlowLayout {
                    ForEach(series.sourceRatings, id: \.provider) { value in
                        Text(value.provider + " · " + value.score.formatted(.number.precision(.fractionLength(0...1))) + "%")
                            .font(.caption).padding(9).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }
    @ViewBuilder private var readingSource: some View {
        if series.type == "novel" {
            VStack(alignment: .leading, spacing: 8) {
                Label("Novel discovery & tracking", systemImage: "text.book.closed").font(.headline)
                Text("Use an official publisher or reading service for the book. MangaBaka provides metadata and progress tracking.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else {
            MangaBakaSourceLinkSection(series: series, showsChapterList: true)
            if let linkedSource { SeriesStatusCard(titleID: linkedSource.title.id) }
            if let linkedSource, let readingTitle {
                MangaTitleDetailView(title: readingTitle, linkingTo: linkedSource.library, chaptersOnly: true,
                                     refreshID: refreshToken)
                    .id(readingTitle.id)
            }
        }
    }
    @ViewBuilder private var animeCoverage: some View {
        if let anime = series.animeAdaptation, anime.exists || anime.hasCoverage {
            VStack(alignment: .leading, spacing: 14) {
                Label("Anime chapter coverage", systemImage: "play.rectangle").font(.title3.bold())
                if let start = anime.start { coverageNote("Anime starts at", note: start) }
                if let end = anime.end { coverageNote("Anime ends at", note: end) }
                if !anime.hasCoverage {
                    Text("An anime adaptation exists, but chapter and volume coverage has not been listed yet.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Text("MangaBaka · MangaUpdates coverage notes").font(.caption).foregroundStyle(.secondary)
            }.accessibilityIdentifier("mangabaka-anime-coverage")
        }
    }
    private func coverageNote(_ title: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.bold()).foregroundStyle(.mint)
            Text(note).font(.subheadline).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var officialLinks: some View {
        DisclosureGroup(isExpanded: $linksExpanded) {
            Link(destination: series.websiteURL) { Label("View on MangaBaka", systemImage: "arrow.up.right.square") }
                .padding(.vertical, 6)
            ForEach(officialURLs, id: \.self) { url in
                Link(destination: url) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(url.host ?? "Related site").font(.subheadline)
                        Text(url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                }
            }
        } label: {
            Text("Links (\(officialURLs.count + 1))").font(.headline)
        }
    }
    private var officialURLs: [URL] {
        var seen: Set<URL> = [series.websiteURL]
        return series.links.compactMap(MangaBakaSeries.publicURL).filter { seen.insert($0).inserted }
    }
    private func reload(refresh: Bool = false) async {
        error = nil
        do {
            let loaded = try await account.api.details(id: series.id, refresh: refresh)
            try Task.checkCancellation(); series = loaded
        } catch is CancellationError { return } catch { self.error = error.localizedDescription }
        if account.connected {
            do { _ = try await account.loadEntry(series) } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}
