import SwiftUI
import UIKit
import AnimeCore

/// The iPhone has calmer pages of its own for Explore, My Library and Sources.
/// iPad keeps the ones with room for more.
enum PhoneDesign {
    @MainActor static let isOn = UIDevice.current.userInterfaceIdiom == .phone
}

// MARK: Explore's parts

/// One Explore page with everything, and one for each kind of title.
enum PhoneExploreTab: String, CaseIterable, Identifiable {
    case all, anime, manga, novels
    static let storageKey = "explore.phone.tab"
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Shown by the reading catalog's page.
    var written: Bool { self == .manga || self == .novels }
    var searchScope: StorySearchScope {
        switch self { case .all, .anime: return .catalogs; case .manga: return .manga; case .novels: return .novels }
    }
    var identifier: String { "explore-media-" + (self == .manga ? "written" : rawValue) }
    /// The part to show. Other pages only say which catalog they want.
    @MainActor static func shown(saved: String, written: Bool) -> Self {
        let value = Self(rawValue: saved) ?? (previewing ? .anime : .all)
        return value.written == written ? value : (written ? .manga : .anime)
    }
    /// Test launches begin on the page of one catalog.
    private static var previewing: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--ui-") }
        #else
        return false
        #endif
    }
}

/// All, Anime, Manga and Novels in Explore's header. The one on screen is
/// bright, with a line under it.
struct PhoneExploreTabs: View {
    let tab: PhoneExploreTab
    let choose: (PhoneExploreTab) -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            words(17, spacing: 16)
            words(16, spacing: 13)
            words(15, spacing: 10)
            words(14, spacing: 8)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-media-switch")
    }
    private func words(_ size: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(PhoneExploreTab.allCases) { value in
                let selected = value == tab
                Button { if !selected { choose(value) } } label: {
                    Text(value.title).font(.system(size: size, weight: .bold)).foregroundStyle(.primary.opacity(selected ? 1 : 0.72)).lineLimit(1).fixedSize()
                        .frame(minHeight: 44)
                        .overlay(alignment: .bottom) { if selected { Capsule().fill(Theme.accent).frame(height: 3).padding(.bottom, 6) } }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected, .isHeader] : []).accessibilityIdentifier(value.identifier)
            }
        }
    }
}

// MARK: The picture

/// One title fills the top of the page, its name and two buttons in the
/// middle. Swipe for the next one. A show has a picture of its own; something
/// to read stands there as its whole cover, never stretched.
struct PhoneExplorePicture: View {
    let titles: [HomeArtwork]
    let waits: Bool
    let viewport: SpotlightViewport
    let fill: Color
    let identifier: String
    @Binding var page: ExplorePageState
    /// The color this page had last.
    @Binding var remembered: String
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var library: AppStore
    @Environment(\.showActions) private var shows
    @Environment(\.trackSeries) private var track
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: String?
    private var posters = PosterPreferences(.explore)

    init(titles: [HomeArtwork], waits: Bool, viewport: SpotlightViewport, fill: Color, identifier: String, page: Binding<ExplorePageState>, remembered: Binding<String>) {
        self.titles = titles; self.waits = waits; self.viewport = viewport; self.fill = fill; self.identifier = identifier
        _page = page; _remembered = remembered
    }
    private var height: CGFloat {
        guard posters.fillFeaturedScreen else { return PosterLayout.spotlightHeight(viewport, posters) }
        return viewport.picture(posters.balancedFeatured ? 0.58 : 0.70)
    }

    var body: some View {
        let known = Dictionary(titles.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let current = selection.flatMap { known[$0] } ?? titles.first
        Group {
            if !titles.isEmpty {
                SpotlightHero(titles: titles.map { SpotlightTitle(id: $0.key, artwork: $0, title: Self.name($0)) }, viewport: viewport, height: height,
                              fill: fill, identifier: identifier, selection: $selection, passed: $page.passed, dots: true) { title in
                    if let artwork = known[title.id] {
                        open(artwork) {
                            if case .series(let series) = artwork { PhoneSharpCover(series: series).contentShape(Rectangle()) }
                            else { Color.clear.contentShape(Rectangle()) }
                        }.accessibilityHidden(true)
                    }
                } info: { title in
                    if let artwork = known[title.id] { info(artwork, near: isNear(title.id)) }
                }
            } else {
                if waits { SpotlightPlaceholder(viewport: viewport, height: height, centered: true).accessibilityIdentifier(identifier + "-loading") }
                else { Color.clear.frame(height: Spotlight.header) }
                SpotlightTopMarker(top: viewport.top, passed: $page.passed)
            }
        }
        .animation(AppMotion.content(reduceMotion), value: titles.isEmpty)
        .onChange(of: !titles.isEmpty || waits, initial: true) { _, value in page.hasPicture = value }
        .task(id: current?.key) {
            guard let current, let found = await SpotlightColor.find(current, extensions: extensions), !Task.isCancelled else { return }
            if page.accent != found { withAnimation(Spotlight.change(reduceMotion)) { page.accent = found } }
            if current.key == titles.first?.key, remembered != found.hex { remembered = found.hex }
        }
    }
    private static func name(_ artwork: HomeArtwork) -> String {
        switch artwork {
        case .anime(let show): return show.displayTitle
        case .series(let series): return series.displayTitle
        case .source(let title): return title.manga.title
        }
    }
    /// The title on the picture and the ones a swipe away, whose logos are read first.
    private func isNear(_ id: String) -> Bool {
        guard let index = titles.firstIndex(where: { $0.key == id }) else { return false }
        return abs(index - (titles.firstIndex { $0.key == selection } ?? 0)) <= 1
    }
    @ViewBuilder private func open<Label: View>(_ artwork: HomeArtwork, @ViewBuilder label: () -> Label) -> some View {
        switch artwork {
        case .anime(let show): AnimeLink(id: show.id, preview: show, label: label).buttonStyle(.plain)
        case .series(let series): NavigationLink(value: MangaBakaSeriesRoute(series: series), label: label).buttonStyle(.plain)
        case .source(let title): NavigationLink(value: MangaTitleRoute(title: title), label: label).buttonStyle(.plain)
        }
    }

    // MARK: Its words and buttons

    private func info(_ artwork: HomeArtwork, near: Bool) -> some View {
        VStack(spacing: 18) {
            open(artwork) {
                VStack(spacing: 8) {
                    switch artwork {
                    case .anime(let show):
                        SpotlightShowText(kicker: nil, show: show, width: max(1, viewport.width - 2 * viewport.inset), near: near, centered: true)
                        line(["Anime", show.genres?.prefix(2).joined(separator: ", ")])
                    case .series(let series):
                        SpotlightText(kicker: nil, title: series.displayTitle, centered: true)
                        line([series.type == "novel" ? "Novel" : series.formatLabel, series.genres.prefix(2).map(\.label).joined(separator: ", ")])
                    case .source(let title): SpotlightText(kicker: nil, title: title.manga.title, centered: true)
                    }
                }.contentShape(Rectangle())
            }.accessibilityElement(children: .combine).accessibilityHint("Opens the series").accessibilityIdentifier(titleIdentifier(artwork))
            HStack(spacing: 10) {
                switch artwork {
                case .anime(let show): buttons(show)
                case .series(let series): buttons(series)
                case .source: EmptyView()
                }
            }
        }.multilineTextAlignment(.center)
    }
    private func line(_ parts: [String?]) -> some View {
        Text(parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.primary.opacity(0.88)).lineLimit(1)
    }
    private func titleIdentifier(_ artwork: HomeArtwork) -> String {
        switch artwork {
        case .anime(let show): return "featured-title-\(show.id)"
        case .series(let series): return "reading-featured-title-\(series.id)"
        case .source(let title): return "featured-title-" + title.id
        }
    }
    @ViewBuilder private func buttons(_ show: Anime) -> some View {
        if AnimePremiere.defersEpisodes(for: show) {
            open(.anime(show)) { PhonePictureButton(title: "Open") }.accessibilityLabel("Open \(show.displayTitle)").accessibilityIdentifier("featured-details-\(show.id)")
        } else {
            Button { shows?.watch(show) } label: { PhonePictureButton(title: "Watch", symbol: "play.fill") }.buttonStyle(.plain)
                .accessibilityLabel("Watch \(show.displayTitle)").accessibilityHint("Choose a stream and open it in your video player")
                .accessibilityIdentifier("featured-watch-\(show.id)")
        }
        let listed = library.entry(for: show.id) != nil
        Button { shows?.track(show) } label: { PhonePictureButton(title: listed ? "Added" : "Add", symbol: listed ? "checkmark" : "plus", main: false) }.buttonStyle(.plain)
            .disabled((library.isSignedIn && library.loadingLibrary && !listed) || library.savingMedia.contains(show.id))
            .accessibilityLabel(listed ? "Edit \(show.displayTitle) in library" : "Add \(show.displayTitle) to library")
            .accessibilityIdentifier("featured-add-library-\(show.id)")
    }
    @ViewBuilder private func buttons(_ series: MangaBakaSeries) -> some View {
        open(.series(series)) { PhonePictureButton(title: "Read", symbol: "book.fill") }
            .accessibilityLabel("Read \(series.displayTitle)").accessibilityHint("Opens the series").accessibilityIdentifier("reading-featured-details-\(series.id)")
        let listed = account.entries[series.id] != nil
        Button { track?(series) } label: { PhonePictureButton(title: listed ? "Added" : "Add", symbol: listed ? "checkmark" : "plus", main: false) }.buttonStyle(.plain)
            .accessibilityLabel(listed ? "Edit \(series.displayTitle) in library" : "Add \(series.displayTitle) to library")
            .accessibilityIdentifier("reading-featured-library-\(series.id)")
    }
}

/// The whole cover between the page's header and the title's name, at a size
/// its picture is sharp at.
private struct PhoneSharpCover: View {
    let series: MangaBakaSeries
    var body: some View {
        Color.clear.frame(minHeight: 150).overlay {
            GeometryReader { space in
                let height = min(345, space.size.height)
                ZStack {
                    // The small cover is often there already, from a row of covers.
                    layer(series.coverURL, points: 142) {
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Spotlight.panel).aspectRatio(1 / 1.45, contentMode: .fit)
                    }
                    layer(series.sharpCoverURL, points: 345) { Color.clear }
                }
                .frame(width: min(space.size.width, height * 0.8), height: height)
                .shadow(color: .black.opacity(0.42), radius: 22, y: 12)
                .frame(width: space.size.width, height: space.size.height)
            }
        }.padding(.top, Spotlight.header + 10).padding(.bottom, 20)
    }
    private func layer<Empty: View>(_ url: URL?, points: CGFloat, @ViewBuilder empty: @escaping () -> Empty) -> some View {
        ArtworkImage(url: url, pointSize: points) { image in
            image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        } placeholder: { empty() }
    }
}

/// One of the two equal buttons on the picture.
private struct PhonePictureButton: View {
    let title: String
    var symbol: String? = nil
    var main = true
    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol) }
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.body.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(main ? Color(uiColor: .systemBackground) : Color.primary).padding(.horizontal, 10)
        .frame(minHeight: 50).frame(maxWidth: 150)
        .background(main ? Color.primary : Color.primary.opacity(0.2), in: Capsule()).contentShape(Capsule())
    }
}

// MARK: Rows of the mixed page

/// What people read right now, manga and novels together.
struct PhoneTrendingReads: View {
    @ObservedObject var model: MangaBakaHomeModel
    let items: [MangaBakaSeries]
    let width: CGFloat
    let retry: () -> Void
    var body: some View {
        PhoneSeriesShelf(title: "Trending to read", query: .init(shelf: .trending), identifier: "explore-trending-reads", items: items, width: width,
                         loading: model.loading.contains(.trending) || (model.items[.trending] == nil && model.errors[.trending] == nil), error: model.errors[.trending], retry: retry)
    }
}

/// A row of series with a page behind it.
struct PhoneSeriesShelf: View {
    let title: String
    let query: MangaBakaQuery
    let identifier: String
    let items: [MangaBakaSeries]
    let width: CGFloat
    let loading: Bool
    let error: String?
    let retry: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: title) {
                NavigationLink(value: MangaBakaBrowseRoute(query: query)) { SpotlightLink(title: "See all") }.buttonStyle(.plain)
                    .accessibilityLabel("See all, " + title).accessibilityIdentifier(identifier + "-all")
            }
            if !items.isEmpty { HomeShelf { ForEach(items.prefix(16)) { SeriesTile(series: $0).frame(width: width) } } }
            else if loading { SpotlightShelfPlaceholder(width: width) }
            else if error == nil { Text("No titles match your content ratings.").font(.subheadline).foregroundStyle(.secondary) }
            if let error { NoticeView(message: error, action: retry) }
        }.padding(.horizontal, Spotlight.margin).accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
    }
}

/// The three other parts of Explore, where the mixed page ends.
struct PhoneExploreMore: View {
    let choose: (PhoneExploreTab) -> Void
    var body: some View {
        HStack(spacing: 10) {
            ForEach([PhoneExploreTab.anime, .manga, .novels]) { tab in
                Button { choose(tab) } label: {
                    Text("More " + tab.rawValue).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 48).background(Spotlight.panel, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("explore-more-" + tab.rawValue)
            }
        }
    }
}

// MARK: Formats and genres

/// The formats in one row to swipe, and the genres people look for most as
/// tiles with a cover from this page. The page behind the link has all of them.
struct PhoneFormatsAndGenres: View {
    let formats: Bool
    let genres: Bool
    /// Looks for a genre in one format only.
    var format: MangaBakaFormat? = nil
    /// Where the tiles' covers come from.
    let series: [MangaBakaSeries]
    @EnvironmentObject private var account: MangaBakaStore
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        VStack(alignment: .leading, spacing: Spotlight.gap) {
            if formats {
                VStack(alignment: .leading, spacing: 14) {
                    HomeWidgetHeader(title: "Formats")
                    HomeShelf {
                        ForEach(MangaBakaFormat.allCases, id: \.self) { format in
                            NavigationLink(value: MangaBakaBrowseRoute(query: .init(format: format))) { SpotlightChip(title: format.label) }.buttonStyle(.plain)
                                .accessibilityHint(format.detail).accessibilityIdentifier("explore-format-" + format.rawValue)
                        }
                    }
                }
            }
            if genres {
                let shown = ReadingFormatsAndGenres.popular(account.catalogGenres, limit: 8), covers = picks(shown)
                VStack(alignment: .leading, spacing: 14) {
                    HomeWidgetHeader(title: "Genres") {
                        PageLink { MangaBakaTaxonomyView() } label: { SpotlightLink(title: "All genres and tags") }.buttonStyle(.plain)
                            .accessibilityLabel("Every genre, tag and content rating").accessibilityIdentifier("explore-all-tags")
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                        ForEach(shown) { genre in
                            NavigationLink(value: MangaBakaBrowseRoute(query: .init(format: format, genres: [genre]))) { PhoneGenreTile(title: genre.label, cover: covers[genre.id]) }
                                .buttonStyle(.plain).accessibilityLabel(genre.label).accessibilityIdentifier("explore-reading-genre-" + genre.value)
                        }
                    }
                }
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-formats-genres")
    }
    /// A different series for each genre, as long as there is one.
    private func picks(_ genres: [MangaBakaGenre]) -> [String: MangaBakaSeries] {
        var used = Set<Int>(), result: [String: MangaBakaSeries] = [:]
        for genre in genres {
            let fitting = series.filter { item in item.coverURL != nil && item.genres.contains { $0.label.caseInsensitiveCompare(genre.label) == .orderedSame } }
            guard let pick = fitting.first(where: { !used.contains($0.id) }) ?? fitting.first else { continue }
            used.insert(pick.id); result[genre.id] = pick
        }
        return result
    }
}
private struct PhoneGenreTile: View {
    let title: String
    let cover: MangaBakaSeries?
    var body: some View {
        Text(title).font(.headline.weight(.bold)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
            .padding(.leading, 14).padding(.trailing, 60).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
            .background(alignment: .bottomTrailing) {
                if let cover {
                    MangaBakaCover(series: cover, width: 58, cornerRadius: 6).rotationEffect(.degrees(14))
                        .shadow(color: .black.opacity(0.35), radius: 7, y: 4).offset(x: 6, y: 14)
                }
            }
            .background(GenreColor.tile(title)).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// One row of the card that ends a page.
struct PhoneFootRow: View {
    let title: String
    var value: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }.padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
    }
}
/// The end of Manga and Novels: two settings, and who the catalog is from.
struct PhoneReadingFoot: View {
    let customize: () -> Void
    @State private var credits = false
    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                Button(action: customize) { PhoneFootRow(title: "Customize this page") }.buttonStyle(.plain)
                    .accessibilityLabel("Customize Explore").accessibilityIdentifier("explore-customize-page")
                Rectangle().fill(Spotlight.line).frame(height: 1).padding(.leading, 16).accessibilityHidden(true)
                MangaBakaContentButton(title: "Content ratings", row: true)
            }.background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button { credits = true } label: {
                Text("Catalog from MangaBaka, CC BY-NC-SA 4.0 · Credits").font(.footnote).foregroundStyle(.secondary).minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("explore-credits")
        }
        .sheet(isPresented: $credits) {
            AppNavigationStack {
                Form { Section { MangaBakaAttribution(large: true).padding(.vertical, 6) }.listRowBackground(Theme.surface) }
                    .scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
                    .navigationTitle("Credits").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { credits = false }.accessibilityIdentifier("explore-credits-done") } }
            }.presentationDetents([.medium, .large])
        }
    }
}

// MARK: Novels

/// The lists behind Explore's Novels page, kept while the page is.
@MainActor final class PhoneNovelsModel: ObservableObject {
    static let shelves: [MangaBakaShelf] = [.trending, .rising, .popular]
    @Published private(set) var items: [MangaBakaShelf: [MangaBakaSeries]] = [:]
    @Published private(set) var errors: [MangaBakaShelf: String] = [:]
    @Published private(set) var loading = false
    private var filter: MangaBakaContentFilter?
    private var loadedAt: Date?
    static func query(_ shelf: MangaBakaShelf) -> MangaBakaQuery { .init(shelf: shelf, format: .novel) }
    func load(api: MangaBakaClient, contentFilter: MangaBakaContentFilter, refresh: Bool = false, now: Date = Date()) async {
        if !refresh, filter == contentFilter, errors.isEmpty, let loadedAt, now.timeIntervalSince(loadedAt) < 300 { return }
        if filter != contentFilter { items = [:] }
        filter = contentFilter; loading = true; errors = [:]
        defer { if filter == contentFilter { loading = false } }
        await withTaskGroup(of: (MangaBakaShelf, [MangaBakaSeries]?, String?).self) { group in
            for shelf in Self.shelves {
                group.addTask {
                    do { return (shelf, try await api.browse(Self.query(shelf), limit: 16, contentFilter: contentFilter, refresh: refresh).items, nil) }
                    catch { return (shelf, nil, error is CancellationError ? nil : error.localizedDescription) }
                }
            }
            for await (shelf, records, error) in group {
                guard filter == contentFilter, !Task.isCancelled else { continue }
                if let records { items[shelf] = records }
                if let error { errors[shelf] = error }
            }
        }
        if filter == contentFilter, errors.isEmpty, items.count == Self.shelves.count { loadedAt = now }
    }
}
