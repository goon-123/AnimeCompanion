import SwiftUI
import AnimeCore

// The rows of Explore's anime page. Home shows some of them as widgets.

struct HomeTrendingAnimeWidget: View {
    let refreshID: Int
    let activationID: Int
    var ranked = true
    var limit = 10
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var dubs: ExploreDubStore
    @EnvironmentObject private var filters: DiscoveryFilterStore
    @State private var items: [Anime] = []
    @State private var loading = false
    @State private var failed = false
    @State private var retry = 0
    @State private var appliedRefresh = 0
    private var visible: [Anime] { Array(items.filter { store.isVisible($0) && filters.includes($0, dubs: dubs, library: store) }.prefix(limit)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if ranked { TopTrendingAnimeWidget(anime: visible) }
            else { PlainTrendingAnimeWidget(anime: visible) }
            if loading { ProgressView().controlSize(.small) }
            if failed {
                HStack { Text(items.isEmpty ? "Trending unavailable" : "Showing saved trending titles").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Retry") { retry += 1 }.font(.caption) }
            }
        }.task(id: "\(store.includeAdult)-\(refreshID)-\(activationID)-\(retry)") { await load() }
            .task { await dubs.load(using: store.dubs) }
    }
    private func load() async {
        let adult = store.includeAdult
        let key = "home-trending-v1-\(adult)"
        let refresh = refreshID != appliedRefresh || retry > 0
        loading = true; failed = false
        defer { if !Task.isCancelled { loading = false } }
        let saved = await store.homeContentCache.load([Anime].self, key: key)
        guard !Task.isCancelled, store.includeAdult == adult else { return }
        items = saved?.value ?? []
        if !refresh, let saved, !saved.needsRefresh() { return }
        do {
            let page = try await store.aniList.browse(DiscoveryFilters(category: .trending), page: 1, refresh: refresh || saved != nil, includeAdult: adult)
            guard !Task.isCancelled, store.includeAdult == adult else { return }
            items = page.media ?? []; appliedRefresh = refreshID
            await store.homeContentCache.save(HomeContentSnapshot(items), key: key)
        } catch is CancellationError {} catch { if !Task.isCancelled { failed = true } }
    }
}

private struct TrendingLink: View {
    let title: String
    var selection = SeasonSelection.current()
    var body: some View {
        NavigationLink(value: DiscoveryRoute(category: .trending, selection: selection)) { SpotlightLink(title: "See all") }
            .buttonStyle(.plain).accessibilityLabel("See all, \(title)")
    }
}

/// What is trending, as covers in a row.
struct PlainTrendingAnimeWidget: View {
    let anime: [Anime]
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "Trending anime") { TrendingLink(title: "Trending anime") }
            if !anime.isEmpty { HomeShelf { ForEach(anime.prefix(10)) { ShowTile(anime: $0, width: visuals.poster(layout)) } } }
            else { Text("Trending titles will appear when the catalog is available.").font(.subheadline).foregroundStyle(.secondary) }
        }.showActionSheets().accessibilityElement(children: .contain).accessibilityIdentifier("plain-trending-anime-widget")
    }
}

/// The ten most talked about shows, each beside its number.
struct TopTrendingAnimeWidget: View {
    let anime: [Anime]
    var selection = SeasonSelection.current()
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "Top 10 this week") {
                TrendingLink(title: "Top 10 this week", selection: selection).accessibilityIdentifier("explore-category-topTen")
            }
            if !anime.isEmpty { TopTenShelf(anime: anime, width: visuals.poster(layout)) }
            else { Text("Trending titles will appear when the catalog is available.").font(.subheadline).foregroundStyle(.secondary) }
        }.showActionSheets().accessibilityElement(children: .contain).accessibilityIdentifier("explore-top-ten-widget")
    }
}

struct TopTenShelf: View {
    let anime: [Anime]
    var width: CGFloat = 116
    var body: some View {
        HomeShelf(spacing: 14) {
            ForEach(Array(anime.prefix(10).enumerated()), id: \.element.id) { index, show in TopTenTile(anime: show, rank: index + 1, width: width) }
        }
    }
}

/// A cover standing half in front of its own number.
private struct TopTenTile: View {
    let anime: Anime
    let rank: Int
    let width: CGFloat
    @EnvironmentObject private var store: AppStore
    private var numeral: CGFloat { width * (rank > 9 ? 0.82 : 0.45) }
    var body: some View {
        AnimeLink(id: anime.id, preview: anime) {
            VStack(alignment: .trailing, spacing: 9) {
                HomeCover(artwork: .anime(anime), width: width).overlay(alignment: .bottomLeading) { status }
                    .shadow(color: .black.opacity(0.4), radius: 9, x: -4).padding(.leading, numeral)
                    // Behind the cover, so the number's own line height moves nothing.
                    .background(alignment: .bottomLeading) {
                        Text("\(rank)").font(.system(size: width * 1.55, weight: .black).width(.condensed)).tracking(rank > 9 ? -width * 0.09 : 0)
                            .foregroundStyle(Color(red: 1, green: 0.62, blue: 0.33)).fixedSize()
                            // Its foot stands on the cover's lower edge.
                            .alignmentGuide(.bottom) { $0[.lastTextBaseline] }
                            .accessibilityHidden(true)
                    }.frame(width: width + numeral)
                SpotlightTileText(title: anime.displayTitle) { ShowFacts(anime: anime) }.frame(width: width)
            }.foregroundStyle(.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { ShowMenu(anime: anime) }
            .accessibilityElement(children: .combine).accessibilityLabel("Number \(rank). \(anime.displayTitle)").accessibilityIdentifier("top-ten-\(anime.id)")
            .overlay(alignment: .topTrailing) { ShowLibraryButton(anime: anime, size: 30, onArtwork: true, identifier: "top-ten-library-\(anime.id)") }
    }
    @ViewBuilder private var status: some View {
        if let entry = store.entry(for: anime.id) {
            Text(entry.status?.label ?? "In library").font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(TrackingStatusTone(entry.status).color).padding(.horizontal, 9).padding(.vertical, 5)
                .background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 8, style: .continuous)).padding(8)
                // Always on dark ground, whatever the page's appearance.
                .environment(\.colorScheme, .dark)
        }
    }
}

/// The season as wide pictures, the next episode to air first.
struct SeasonShelf: View {
    let anime: [Anime]
    var wide = false
    var body: some View {
        let now = ScheduleClock.now
        HomeShelf { ForEach(Self.ordered(Array(anime.prefix(16)), now: now)) { SeasonCard(anime: $0, now: now, wide: wide) } }
    }
    /// What airs next comes first; shows without a date keep their place behind.
    static func ordered(_ values: [Anime], now: Date) -> [Anime] {
        func next(_ show: Anime) -> Date { show.nextAiringEpisode.map(\.date).flatMap { $0 > now ? $0 : nil } ?? .distantFuture }
        return values.enumerated().sorted { next($0.element) == next($1.element) ? $0.offset < $1.offset : next($0.element) < next($1.element) }.map(\.element)
    }
}
private struct SeasonCard: View {
    let anime: Anime
    let now: Date
    let wide: Bool
    @EnvironmentObject private var dubs: ExploreDubStore
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        AnimeLink(id: anime.id, preview: anime) {
            HomePictureCard(height: (wide ? 226 : 188) * (textSize.isAccessibilitySize ? 1.35 : 1), radius: 18) { HomeWideArtwork(anime: anime, size: $0) } content: {
                VStack(alignment: .leading, spacing: 4) {
                    Spacer(minLength: 0)
                    HStack(spacing: 7) {
                        Text(anime.displayTitle).font(.headline).lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                        if dubs.progress(for: anime)?.hasAvailableDub == true { ShowDubTag(onArtwork: true) }
                    }
                    line.font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                }.padding(.horizontal, 16).padding(.bottom, 15).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(width: wide ? 380 : 300)
        }.buttonStyle(.plain).contextMenu { ShowMenu(anime: anime) }.accessibilityElement(children: .combine).accessibilityIdentifier("explore-season-\(anime.id)")
            .overlay(alignment: .topTrailing) { ShowLibraryButton(anime: anime, onArtwork: true, identifier: "explore-season-library-\(anime.id)").padding(10) }
    }
    private var line: Text {
        if let next = anime.nextAiringEpisode, next.date > now {
            return Text(SpotlightDate.airing(next.date, now: now)).fontWeight(.semibold).foregroundStyle(Color(red: 1, green: 0.85, blue: 0.30)) + Text(" · Episode \(next.episode)")
        }
        let genres = anime.genres?.prefix(2).joined(separator: ", ") ?? ""
        guard let score = anime.averageScore else { return Text(genres) }
        return Text(Image(systemName: "star.fill")).font(.caption2).foregroundStyle(Spotlight.star)
            + Text(" \((Double(score) / 10).formatted(.number.precision(.fractionLength(1))))" + (genres.isEmpty ? "" : " · " + genres))
    }
}

/// What starts next, by its date.
struct ComingSoonRows: View {
    let anime: [Anime]
    var columns = 1
    private struct Row: Identifiable { let anime: Anime; let date: Date?; let day: Bool; var id: Int { anime.id } }
    var body: some View {
        let now = ScheduleClock.now, rows = Self.rows(anime, now: now).prefix(columns > 1 ? 6 : 4)
        if columns > 1 {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 28), count: columns), spacing: 0) {
                ForEach(rows) { row in VStack(spacing: 0) { view(row, now: now); HomeLine() } }
            }
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    view(row, now: now)
                    if row.id != rows.last?.id { HomeLine() }
                }
            }.padding(.vertical, -10)
        }
    }
    /// First what has a date, in order, then what only has a month or nothing yet.
    private static func rows(_ values: [Anime], now: Date) -> [Row] {
        let today = Calendar.current.startOfDay(for: now)
        let rows: [Row] = values.map { show in
            if let next = show.nextAiringEpisode, next.episode == 1 { return Row(anime: show, date: next.date, day: true) }
            guard let start = show.startDate, let year = start.year, let month = start.month,
                  let date = Calendar.current.date(from: DateComponents(year: year, month: month, day: start.day ?? 28)) else { return Row(anime: show, date: nil, day: false) }
            return Row(anime: show, date: date, day: start.day != nil)
        }
        return rows.enumerated().filter { ($0.element.date ?? .distantFuture) >= today }.sorted { left, right in
            let first = left.element.date ?? .distantFuture, second = right.element.date ?? .distantFuture
            return first == second ? left.offset < right.offset : first < second
        }.map(\.element)
    }
    private func view(_ row: Row, now: Date) -> some View {
        HStack(spacing: 12) {
            AnimeLink(id: row.anime.id, preview: row.anime) {
                HStack(spacing: 14) {
                    date(row).frame(width: 52)
                    HomeCover(artwork: .anime(row.anime), width: 54, cornerRadius: 9)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.anime.displayTitle).font(.callout.weight(.semibold)).lineLimit(2)
                        Text(format(row.anime)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        if let date = row.date, row.day { Text(SpotlightDate.wait(until: date, now: now)).font(.subheadline).foregroundStyle(Theme.accent).lineLimit(1) }
                    }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }.foregroundStyle(.primary).contentShape(Rectangle())
            }.buttonStyle(.plain).contextMenu { ShowMenu(anime: row.anime) }.accessibilityElement(children: .combine).accessibilityIdentifier("explore-coming-\(row.anime.id)")
            ShowLibraryButton(anime: row.anime, identifier: "explore-coming-library-\(row.anime.id)")
        }.padding(.vertical, 13)
    }
    @ViewBuilder private func date(_ row: Row) -> some View {
        if let date = row.date {
            VStack(spacing: 0) {
                if row.day { Text(date.formatted(.dateTime.day(.twoDigits))).narrowText(42, relativeTo: .largeTitle).lineLimit(1).minimumScaleFactor(0.5) }
                Text(date.formatted(.dateTime.month(.abbreviated))).textCase(.uppercase).font(row.day ? .caption.weight(.semibold) : .headline)
                    .foregroundStyle(row.day ? Color.secondary : Color.primary)
                if !row.day { Text(date.formatted(.dateTime.year())).font(.caption).foregroundStyle(.secondary) }
            }.accessibilityElement(children: .ignore).accessibilityLabel(row.day ? date.formatted(.dateTime.month(.wide).day()) : date.formatted(.dateTime.month(.wide).year()))
        } else { Text("TBA").font(.headline).foregroundStyle(.secondary).accessibilityLabel("Date to be announced") }
    }
    private func format(_ show: Anime) -> String {
        if show.format == "MOVIE" { return "Film" }
        let name = show.format?.replacingOccurrences(of: "_", with: " ") ?? "Anime"
        return [name, show.episodes.map { $0 == 1 ? "1 episode" : "\($0) episodes" }].compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: Studios

/// The studios AniNext features, with a show of each for its picture.
@MainActor final class StudioCatalog: ObservableObject {
    @Published private(set) var collections: [AnimeStudioCollection] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    var studios: [Studio] { collections.isEmpty ? AnimeStudioCollection.featured : collections.map(\.studio) }
    func picture(_ studio: Studio) -> Anime? { collections.first { $0.id == studio.id }?.anime.first }
    func load(_ store: AppStore, refresh: Bool) async {
        let adult = store.includeAdult
        if !adult, collections.contains(where: { $0.anime.contains { $0.isAdult == true } }) {
            collections = collections.map { AnimeStudioCollection(studio: $0.studio, anime: $0.anime.filter { $0.isAdult != true }) }
        }
        loading = true; error = nil
        defer { loading = false }
        let key = "studio-directory-v2-\(adult)"
        if let saved = await store.homeContentCache.load([AnimeStudioCollection].self, key: key) {
            guard !Task.isCancelled, store.includeAdult == adult else { return }
            collections = saved.value
            if !refresh, Date().timeIntervalSince(saved.savedAt) < 3600 { return }
        }
        do {
            let result = try await store.aniList.studioCollections(includeAdult: adult, refresh: refresh)
            guard !Task.isCancelled, store.includeAdult == adult else { return }
            collections = result
            await store.homeContentCache.save(HomeContentSnapshot(result), key: key)
        } catch is CancellationError { } catch { if !Task.isCancelled { self.error = collections.isEmpty ? "Artwork unavailable. Collections still open." : "Showing saved studio artwork." } }
    }
}

struct AnimeStudioCollectionsWidget: View {
    var refreshID = 0
    @EnvironmentObject private var store: AppStore
    @Environment(\.exploreCollectionSize) private var size
    @StateObject private var catalog = StudioCatalog()
    private var width: CGFloat { switch size { case .small: return 178; case .medium: return 218; case .large: return 264 } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "Animation studios") {
                PageLink { StudioDirectoryView() } label: { SpotlightLink(title: "See all") }.buttonStyle(.plain).accessibilityLabel("See all, animation studios")
            }
            HomeShelf {
                ForEach(Array(catalog.studios.enumerated()), id: \.element.id) { index, studio in
                    StudioTile(studio: studio, anime: catalog.picture(studio), index: index).frame(width: width, height: width * 0.52)
                }
            }
            StudioCatalogNotice(catalog: catalog)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-studios-widget")
            .task(id: "\(store.includeAdult)-\(refreshID)") { await catalog.load(store, refresh: refreshID > 0) }
    }
}

private struct StudioCatalogNotice: View {
    @ObservedObject var catalog: StudioCatalog
    @EnvironmentObject private var store: AppStore
    var body: some View {
        if let error = catalog.error {
            HStack {
                Text(error).font(.footnote).foregroundStyle(.secondary); Spacer()
                Button("Retry") { Task { await catalog.load(store, refresh: true) } }.font(.footnote.weight(.semibold)).frame(minHeight: 44)
            }
        }
    }
}

/// A studio's name on its own color, with one of its shows fading in beside it.
private struct StudioTile: View {
    let studio: Studio
    let anime: Anime?
    let index: Int
    private static let colors: [Color] = [Color(red: 0.20, green: 0.25, blue: 0.47), Color(red: 0.47, green: 0.16, blue: 0.24), Color(red: 0.11, green: 0.34, blue: 0.45),
                                          Color(red: 0.36, green: 0.20, blue: 0.47), Color(red: 0.47, green: 0.27, blue: 0.13), Color(red: 0.14, green: 0.36, blue: 0.28),
                                          Color(red: 0.45, green: 0.18, blue: 0.38), Color(red: 0.23, green: 0.30, blue: 0.38)]
    var body: some View {
        let color = anime.flatMap { PosterAccent(hex: $0.coverImage?.color) }?.headerTint(dark: true).color ?? Self.colors[index % Self.colors.count]
        PageLink { StudioAnimeView(studio: studio) } label: {
            GeometryReader { geometry in
                ZStack(alignment: .bottomLeading) {
                    color
                    if let anime {
                        HomeWideArtwork(anime: anime, size: CGSize(width: geometry.size.width * 0.66, height: geometry.size.height))
                            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.62)], startPoint: .leading, endPoint: .trailing) }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    Text(studio.name).wideText(15, weight: .bold, relativeTo: .subheadline).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.45), radius: 4).padding(.horizontal, 14).padding(.bottom, 12)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }.buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel(studio.name + " collection")
            .accessibilityIdentifier("explore-studio-\(studio.id)")
    }
}

/// Every studio at once.
struct StudioDirectoryView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var textSize
    @StateObject private var catalog = StudioCatalog()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 260 : 166), spacing: 12)], spacing: 12) {
                    ForEach(Array(catalog.studios.enumerated()), id: \.element.id) { index, studio in
                        StudioTile(studio: studio, anime: catalog.picture(studio), index: index).aspectRatio(1.7, contentMode: .fit)
                    }
                }
                StudioCatalogNotice(catalog: catalog)
            }.padding(Spotlight.margin).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }.background(Theme.background).navigationTitle("Animation studios").navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .task(id: store.includeAdult) { await catalog.load(store, refresh: false) }
            .refreshable { await catalog.load(store, refresh: true) }
            .accessibilityIdentifier("explore-studio-page")
    }
}

// MARK: Genres

/// Every genre as a word in its own color.
struct AnimeGenreWords: View {
    @Environment(\.exploreCollectionSize) private var size
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeWidgetHeader(title: "Genres")
            MangaBakaFlowLayout(spacing: 8, lineSpacing: 2) {
                ForEach(DiscoveryGenres.all, id: \.self) { genre in
                    NavigationLink(value: DiscoveryRoute(category: .trending, titleOverride: genre, genre: genre)) {
                        SpotlightWord(title: genre, color: GenreColor.color(genre), size: size.word)
                    }.buttonStyle(.plain).accessibilityIdentifier("explore-genre-" + genre)
                }
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-genres-widget")
    }
}
extension ExploreCollectionSize {
    var word: CGFloat { switch self { case .small: return 25; case .medium: return 30; case .large: return 36 } }
}
