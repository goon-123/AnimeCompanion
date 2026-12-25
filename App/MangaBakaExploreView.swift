import SwiftUI
import AnimeCore

struct MangaBakaSeriesRoute: Hashable { let series: MangaBakaSeries }
struct MangaBakaBrowseRoute: Hashable { let query: MangaBakaQuery }
struct ExploreSearchRoute: Hashable { var scope: StorySearchScope = .catalogs }

private struct MangaBakaNavigation: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: MangaBakaSeriesRoute.self) { route in
            MangaBakaDetailView(series: route.series).id(route.series.id).toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: MangaBakaBrowseRoute.self) { route in
            Group {
                if route.query.shelf == .recommended { MangaBakaRecommendationsView() }
                else { MangaBakaBrowseView(initial: route.query).id(route.query) }
            }.toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: DiscoveryFeedRoute.self) { route in
            DiscoveryFeedView(id: route.id).id(route.id).toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: DiscoveryFeedManagerRoute.self) { _ in
            DiscoveryFeedManagerView().toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: MangaBakaStacksRoute.self) { route in
            MangaBakaStacksView(initial: route.shelf).toolbar(.visible, for: .navigationBar)
        }.navigationDestination(for: MangaBakaStackRoute.self) { route in
            MangaBakaStackView(stack: route.stack).id(route.stack.id).toolbar(.visible, for: .navigationBar)
        }
    }
}
extension View { func mangaBakaNavigation() -> some View { modifier(MangaBakaNavigation()) } }

/// My Library's sections. Local holds what is saved on this device from
/// installed sources; the others follow AniList and MangaBaka.
enum LibrarySection: String, CaseIterable, Identifiable {
    case all, anime, written, saved
    static let storageKey = "library.mediaSection"
    var id: String { rawValue }
    var title: String {
        switch self { case .all: return "All"; case .anime: return "Anime"; case .written: return "Manga & Novels"; case .saved: return "Local" }
    }
    /// For narrow screens and large text.
    var shortTitle: String { self == .written ? "Manga" : title }
}

struct MediaLibraryView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var navigation: AppNavigationStore
    @AppStorage(LibrarySection.storageKey) private var mode = LibrarySection.all.rawValue
    var body: some View {
        Group {
            switch LibrarySection(rawValue: mode) ?? .all {
            case .written: MangaBakaLibraryView()
            case .anime: LibraryView()
            case .saved: MangaHubView(destination: .saved, inLibrary: true)
            case .all: CombinedLibraryView()
            }
        }.safeAreaInset(edge: .top, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                picker(short: false)
                picker(short: true)
            }.padding(.horizontal, 16).padding(.vertical, 8)
        }.background(Theme.background)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .topBarLeading) { AccountSwitcherButton() } }
            .onChange(of: mode) { _, value in
                if let account = TrackingAccount.allCases.first(where: { $0.librarySection == value }) {
                    UserDefaults.standard.set(account.rawValue, forKey: TrackingAccount.storageKey)
                }
                let state = navigation.library
                state.path = NavigationPath(); state.detailPath = NavigationPath()
                state.animeID = nil; state.column = .sidebar; state.visibility = .all
            }
    }
    private func picker(short: Bool) -> some View {
        Picker("Library section", selection: $mode) {
            ForEach(LibrarySection.allCases) { section in
                Text(short ? section.shortTitle : section.title).tag(section.rawValue)
                    .accessibilityLabel(section == .saved ? "Local, saved on this device" : section.title)
            }
        }.pickerStyle(.segmented)
            .accessibilityIdentifier("library-media-picker")
    }
}

struct MangaBakaCover: View {
    let series: MangaBakaSeries
    var width: CGFloat = 142
    var cornerRadius: CGFloat = 14
    /// Fill the height offered instead of the 1 : 1.45 cover shape, as in library rows.
    var fillsHeight = false
    var body: some View {
        ArtworkImage(url: series.coverURL, pointSize: width) { image in image.resizable().scaledToFill() } placeholder: {
            ZStack {
                LinearGradient(colors: [Color.teal.opacity(0.3), Theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: series.type == "novel" ? "text.book.closed" : "book.closed").font(.largeTitle).foregroundStyle(.white.opacity(0.3))
            }
        }.frame(width: width, height: fillsHeight ? nil : width * 1.45).frame(maxHeight: fillsHeight ? .infinity : nil)
            .clipped().clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
    }
}

struct MangaBakaCard: View {
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    let series: MangaBakaSeries
    var width: CGFloat = 142
    var body: some View {
        let series = details.complete(self.series)
        VStack(alignment: .leading, spacing: 8) {
            MangaBakaCover(series: series, width: width)
                .overlay(alignment: .bottomLeading) {
                    Text(series.formatLabel).font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 5)
                        .background(.black.opacity(0.72), in: Capsule()).padding(7)
                }
            Text(series.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(2).frame(minHeight: 40, alignment: .topLeading)
            MangaBakaSeriesFacts(series: series)
            HStack(spacing: 5) {
                if let year = series.year { Text(String(year)) }
                if let chapters = series.totalChapters { Text(chapters.formatted() + " ch.") }
                if let rating = series.contentRating, !rating.isEmpty { Text(rating.capitalized) }
            }.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }.frame(width: width, alignment: .leading).contentShape(Rectangle())
            .onAppear { account.needDetails(self.series) }
    }
}

/// A series' MangaBaka score and publication status, wherever it is listed.
/// Lists fill in slim records as they scroll, so a missing value is left out
/// here; a series page, which has the full record, says "Unknown".
struct MangaBakaSeriesFacts: View {
    let series: MangaBakaSeries
    /// Off where the cover already shows the score.
    var showsRating = true
    var body: some View {
        HStack(spacing: 8) {
            if showsRating, let rating = series.rating, rating > 0 {
                Label(rating.formatted(.number.precision(.fractionLength(0))) + "%", systemImage: "star.fill")
                    .foregroundStyle(.yellow).monospacedDigit()
            }
            if series.publicationStatus.isKnown { PublicationStatusLabel(status: series.publicationStatus) }
        }
        .font(.caption).lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
final class MangaBakaHomeModel: ObservableObject {
    static let shelves: [MangaBakaShelf] = [.trending, .rising, .hiddenGems, .popular, .topRated, .newReleases, .recentlyAdded]
    struct State {
        var items: [MangaBakaShelf: [MangaBakaSeries]] = [:]
        var errors: [MangaBakaShelf: String] = [:]
        var loading = Set<MangaBakaShelf>()
    }
    @Published private(set) var state = State()
    var items: [MangaBakaShelf: [MangaBakaSeries]] { state.items }
    var errors: [MangaBakaShelf: String] { state.errors }
    var loading: Set<MangaBakaShelf> { state.loading }
    private var generation = UUID()
    private var contentFilter: MangaBakaContentFilter?
    private var loadedAt: Date?
    private var flight: (id: UUID, filter: MangaBakaContentFilter, task: Task<Void, Never>)?
    func cancel() {
        generation = UUID(); flight?.task.cancel(); flight = nil
        state = State(); contentFilter = nil; loadedAt = nil
    }
    func load(api: MangaBakaClient, contentFilter: MangaBakaContentFilter, refresh: Bool = false, now: Date = Date()) async {
        guard !Task.isCancelled else { return }
        if !refresh, let pending = flight, pending.filter == contentFilter {
            await pending.task.value; return
        }
        if !refresh, self.contentFilter == contentFilter, errors.isEmpty,
           let loadedAt, now.timeIntervalSince(loadedAt) < 300 { return }
        flight?.task.cancel()
        let attempt = UUID()
        // The session owns the request. Disappearing UI may stop awaiting it,
        // but it must not leave a partially loaded shared catalog stuck forever.
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.fetch(api: api, contentFilter: contentFilter, refresh: refresh, now: now, attempt: attempt)
        }
        flight = (attempt, contentFilter, task)
        await task.value
        if flight?.id == attempt { flight = nil }
    }
    private func fetch(api: MangaBakaClient, contentFilter: MangaBakaContentFilter, refresh: Bool, now: Date, attempt: UUID) async {
        guard !Task.isCancelled else { return }
        let sameFilter = self.contentFilter == contentFilter
        generation = attempt
        if !sameFilter { state = State(); loadedAt = nil }
        self.contentFilter = contentFilter
        // The saved rows first, then whatever the network has that's newer.
        await restoreCached(api: api, contentFilter: contentFilter)
        guard generation == attempt, !Task.isCancelled else { return }
        var initial = state; initial.loading = Set(Self.shelves); initial.errors = [:]; state = initial
        defer { if generation == attempt, !state.loading.isEmpty { var final = state; final.loading = []; state = final } }
        await withTaskGroup(of: (MangaBakaShelf, [MangaBakaSeries]?, String?).self) { group in
            for shelf in Self.shelves {
                group.addTask {
                    do {
                        let page = try await api.browse(.init(shelf: shelf), limit: 16, contentFilter: contentFilter, refresh: refresh)
                        return (shelf, page.items.filter { $0.isVisible(contentFilter: contentFilter) }, nil)
                    } catch { return (shelf, nil, error is CancellationError ? nil : error.localizedDescription) }
                }
            }
            for await (shelf, records, error) in group {
                guard generation == attempt, !Task.isCancelled else { continue }
                // One publication per completed rail, not three whole-page updates.
                // A rail that came back the same keeps its rows as they are.
                var next = state
                if let records, next.items[shelf] != records { next.items[shelf] = records }
                next.errors[shelf] = error; next.loading.remove(shelf); state = next
            }
        }
        guard generation == attempt, !Task.isCancelled, errors.isEmpty, Self.shelves.allSatisfy({ items[$0] != nil }) else { return }
        loadedAt = now
        // MangaBakaClient already persists public response bytes off-main.
        // This session keeps the decoded, filtered rows for instant revisits.
    }
    /// Fills empty rows from MangaBaka's saved responses, without a request.
    /// The launch screen calls this, so Manga Explore opens with its rows drawn.
    func restoreCached(api: MangaBakaClient, contentFilter: MangaBakaContentFilter) async {
        guard self.contentFilter == nil || self.contentFilter == contentFilter else { return }
        var restored: [MangaBakaShelf: [MangaBakaSeries]] = [:]
        for shelf in Self.shelves where state.items[shelf] == nil {
            if let page = await api.cachedBrowse(.init(shelf: shelf), limit: 16, contentFilter: contentFilter) {
                restored[shelf] = page.items.filter { $0.isVisible(contentFilter: contentFilter) }
            }
        }
        guard !restored.isEmpty, self.contentFilter == nil || self.contentFilter == contentFilter else { return }
        var next = state
        for (shelf, items) in restored where next.items[shelf] == nil { next.items[shelf] = items }
        state = next
    }
}

struct MangaBakaAttribution: View {
    var providers: [String] = []
    /// At the end of a page that centers its last lines.
    var centered = false
    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 5) {
            Link("Catalog & tracking by MangaBaka ↗", destination: URL(string: "https://mangabaka.org/data/api")!)
            Text(providers.isEmpty ? "With metadata from AniList, Anime-Planet, Kitsu, MangaUpdates, MyAnimeList and Shikimori. Artwork belongs to its respective owners." : "Underlying metadata: " + providers.joined(separator: ", ") + ". Artwork belongs to its respective owners.")
            Text("MangaBaka-original data · CC BY-NC-SA 4.0")
        }.font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(centered ? .center : .leading)
    }
}
