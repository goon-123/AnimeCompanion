import SwiftUI
import AnimeCore

// Anime search on iPhone, and every anime list behind "See all": a search field
// with one Filters button, what is picked as chips, then plain covers.
// iPad keeps its row of menus.

/// The names AniList's formats and statuses go by.
enum AnimeFilterNames {
    static let formats: [(id: String, title: String)] = [("TV", "TV show"), ("TV_SHORT", "TV short"), ("MOVIE", "Movie"), ("OVA", "OVA"), ("ONA", "ONA"), ("SPECIAL", "Special"), ("MUSIC", "Music")]
    static let statuses: [(id: String, title: String)] = [("RELEASING", "Releasing"), ("NOT_YET_RELEASED", "Not yet released"), ("FINISHED", "Finished"), ("HIATUS", "On hiatus"), ("CANCELLED", "Cancelled")]
    static let ratings = [50, 60, 70, 80, 90]
    static func rating(_ value: Int) -> String { String(format: "%.1f+", Double(value) / 10) }
    static func several(_ formats: [String]) -> String {
        formats.map { id in Self.formats.first { $0.id == id }?.title ?? id }.joined(separator: " & ")
    }
}

/// One thing that is picked, with the way to take it out again.
struct AnimeActiveFilter: Identifiable {
    let id: String
    let title: String
    let remove: (inout DiscoveryFilters, inout DiscoveryPreferences) -> Void

    /// What is picked on top of what the page opened with: "This season" names its season already.
    static func list(_ filters: DiscoveryFilters, opening: DiscoveryFilters, dub: DiscoveryPreferences) -> [Self] {
        var values: [Self] = []
        if let genre = filters.genre, genre != opening.genre { values.append(.init(id: "genre", title: genre) { value, _ in value.genre = opening.genre }) }
        if let season = filters.season, season != opening.season { values.append(.init(id: "season", title: season.label) { value, _ in value.season = opening.season }) }
        if let year = filters.year, year != opening.year { values.append(.init(id: "year", title: String(year)) { value, _ in value.year = opening.year }) }
        if let format = filters.format, format != opening.format {
            values.append(.init(id: "format", title: AnimeFilterNames.several([format])) { value, _ in value.takeFormats(from: opening) })
        }
        if let status = filters.status, status != opening.status {
            values.append(.init(id: "status", title: AnimeFilterNames.statuses.first { $0.id == status }?.title ?? status) { value, _ in value.status = opening.status })
        }
        if dub.dub != .all { values.append(.init(id: "dub", title: dub.dub.label) { _, dub in dub.dub = .all }) }
        if dub.minimumScore > 0 { values.append(.init(id: "rating", title: "★ " + AnimeFilterNames.rating(dub.minimumScore)) { _, dub in dub.minimumScore = 0 }) }
        if dub.hideCompleted { values.append(.init(id: "completed", title: "Completed hidden") { _, dub in dub.hideCompleted = false }) }
        return values
    }
}

// MARK: The top of the page

struct PhoneAnimeSearchTop: View {
    @Binding var filters: DiscoveryFilters
    let opening: DiscoveryFilters
    let prompt: String
    /// "24 titles", or how many of them match.
    let count: String
    @Binding var layout: SeriesLayoutMode
    var searching: FocusState<Bool>.Binding
    let showFilters: () -> Void
    @EnvironmentObject private var dubFilters: DiscoveryFilterStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var active: [AnimeActiveFilter] { AnimeActiveFilter.list(filters, opening: opening, dub: dubFilters.selection) }

    var body: some View {
        let active = self.active
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                field
                button(active.count)
            }
            if !active.isEmpty { chips(active) }
            HStack(spacing: 8) {
                Text("\(filters.sort.label) · \(count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(2)
                    .accessibilityIdentifier("discovery-count")
                Spacer(minLength: 0)
                Button {
                    withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.28)) { layout = layout == .grid ? .list : .grid }
                } label: {
                    Image(systemName: layout == .grid ? "list.bullet" : "square.grid.2x2").font(.body.weight(.medium)).foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(layout == .grid ? "Show as a list" : "Show as covers").accessibilityValue(layout.title)
                    .accessibilityIdentifier("discovery-layout")
            }.frame(minHeight: 44)
        }
    }
    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $filters.search).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                .focused(searching).onSubmit { searching.wrappedValue = false }.accessibilityIdentifier("discovery-search")
            if !filters.search.isEmpty {
                Button { filters.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 36, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear category search")
            }
        }.padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 48)
            .background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle()).onTapGesture { searching.wrappedValue = true }
    }
    private func button(_ count: Int) -> some View {
        Button { searching.wrappedValue = false; showFilters() } label: {
            Image(systemName: "line.3.horizontal.decrease").font(.title3.weight(.medium)).foregroundStyle(Theme.accent)
                .frame(width: 48, height: 48).background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)").font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(Theme.onAccent)
                            .frame(minWidth: 20, minHeight: 20).background(Theme.accent, in: Capsule()).offset(x: 6, y: -6)
                    }
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel("Filters").accessibilityValue(count == 0 ? "None" : "\(count) picked").accessibilityIdentifier("anime-filters")
    }
    private func chips(_ active: [AnimeActiveFilter]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(active) { item in
                    Button {
                        var value = filters, dub = dubFilters.selection
                        item.remove(&value, &dub)
                        if value != filters { filters = value }
                        if dub != dubFilters.selection { dubFilters.selection = dub }
                    } label: {
                        HStack(spacing: 7) {
                            Text(item.title).lineLimit(1)
                            Image(systemName: "xmark").font(.caption2.weight(.bold)).accessibilityHidden(true)
                        }.font(.subheadline.weight(.semibold)).foregroundStyle(Color(uiColor: .systemBackground)).padding(.horizontal, 14).frame(minHeight: 36)
                            .background(Color.primary, in: Capsule()).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Remove " + item.title).accessibilityIdentifier("anime-filter-active-" + item.id)
                }
            }
        }.contentMargins(.horizontal, Spotlight.margin, for: .scrollContent).padding(.horizontal, -Spotlight.margin)
    }
}

// MARK: The bar

/// The page's name, which is also where the search moves to another catalog.
struct PhoneSearchPlaceMenu: View {
    let title: String
    let open: (StorySearchScope) -> Void
    var body: some View {
        Menu {
            Section("Search in") {
                MenuChoice(title: "Anime", selected: true) {}
                ForEach([StorySearchScope.catalogs, .reading, .all, .sources]) { scope in
                    Button(scope == .reading ? "Manga & novels + sources" : scope == .sources ? "Installed sources" : scope.label) { open(scope) }
                        .accessibilityIdentifier("search-place-" + scope.rawValue)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(title).font(.headline)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }.foregroundStyle(Color.primary).lineLimit(1).frame(minHeight: 44).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).accessibilityLabel(title).accessibilityHint("Search somewhere else").accessibilityIdentifier("search-place")
    }
}

/// How the covers look: how many go across, and where their titles are.
///
/// The list under it draws itself again while covers and dub counts arrive. That
/// must not rebuild this menu, or iPad closes it as soon as a submenu is opened.
struct PhoneAnimeSearchOptions: View, Equatable {
    nonisolated static func == (one: Self, other: Self) -> Bool { one.grid == other.grid }
    private var density = SeriesGridDensity(.animeBrowse)
    private var titles = SeriesTitleStyle()
    private let grid: Bool
    private let display: () -> Void
    init(grid: Bool, display: @escaping () -> Void) { self.grid = grid; self.display = display }
    var body: some View {
        Menu {
            if grid {
                Menu("Covers across", systemImage: "square.grid.3x2") {
                    MenuChoice(title: "Automatic", selected: density.preferred == 0) { density.set(0) }.accessibilityIdentifier("discovery-column-option-0")
                    ForEach(Array(density.choices(width: nil)), id: \.self) { count in
                        MenuChoice(title: "\(count) across", selected: density.preferred == count) { density.set(count) }.accessibilityIdentifier("discovery-column-option-\(count)")
                    }
                }
                Menu("Titles", systemImage: "textformat") {
                    ForEach(SeriesTitlePlacement.allCases, id: \.self) { place in
                        MenuChoice(title: place.title, selected: titles.placement == place) { titles.binding.wrappedValue = place }
                    }
                }
            }
            Button("Display options", systemImage: "slider.horizontal.3", action: display).accessibilityIdentifier("explore-display-options")
        } label: { Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
            .accessibilityLabel("More options").accessibilityIdentifier("discovery-options")
    }
}

// MARK: The Filters page

struct PhoneAnimeFilters: View {
    @Binding var filters: DiscoveryFilters
    let opening: DiscoveryFilters
    let found: Int
    let more: Bool
    let loading: Bool
    @EnvironmentObject private var dubFilters: DiscoveryFilterStore
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    private static let thisYear = SeasonSelection.current().year
    private static let nearYears = Array(((thisYear - 3)...(thisYear + 1)).reversed())
    private var changed: Bool {
        var plain = filters; plain.search = opening.search
        return plain != opening || dubFilters.selection.isActive
    }
    private var show: String {
        if loading { return "Finding titles…" }
        if found == 0 { return more ? "Show titles" : "No titles match" }
        return "Show \(found)\(more ? "+" : "") \(found == 1 && !more ? "title" : "titles")"
    }

    var body: some View {
        AppNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    group("Order") {
                        ForEach(DiscoverySort.allCases, id: \.self) { order in
                            chip(order.label, selected: filters.sort == order, identifier: "sort-" + String(describing: order)) { filters.sort = order }
                        }
                    }
                    dubs
                    group("Genre") {
                        ForEach(DiscoveryGenres.all, id: \.self) { genre in
                            chip(genre, selected: filters.genre == genre, identifier: "genre-" + genre) { filters.genre = filters.genre == genre ? nil : genre }
                        }
                    }
                    group("Season") {
                        ForEach(AnimeSeason.allCases, id: \.self) { season in
                            chip(season.label, selected: filters.season == season, identifier: "season-" + season.label) { filters.season = filters.season == season ? nil : season }
                        }
                    }
                    years
                    group("Format") {
                        ForEach(AnimeFilterNames.formats, id: \.id) { format in
                            // A page can open with a few formats at once; picking one of them narrows it.
                            chip(format.title, selected: filters.format == format.id || filters.formats.contains(format.id), identifier: "format-" + format.id) {
                                filters.format = filters.format == format.id ? nil : format.id
                            }
                        }
                    }
                    group("Status") {
                        ForEach(AnimeFilterNames.statuses, id: \.id) { status in
                            chip(status.title, selected: filters.status == status.id, identifier: "status-" + status.id) { filters.status = filters.status == status.id ? nil : status.id }
                        }
                    }
                    group("AniList rating") {
                        ForEach(AnimeFilterNames.ratings, id: \.self) { value in
                            let selected = dubFilters.selection.minimumScore == value
                            chip("★ " + AnimeFilterNames.rating(value), selected: selected, identifier: "rating-\(value)") { dubFilters.selection.minimumScore = selected ? 0 : value }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        group("Anime you completed") {
                            chip("Hide completed", selected: dubFilters.selection.hideCompleted, identifier: "completed") { dubFilters.selection.hideCompleted.toggle() }
                        }
                        if !store.isSignedIn { note("Connect AniList in Settings to hide titles you have completed.") }
                        else if store.libraryError != nil { note("This uses your last synced library. Refresh My Library to update it.") }
                    }
                    note("Dub, rating and completed also apply to the rows on Explore's anime page.")
                }.padding(.horizontal, Spotlight.margin).padding(.top, 12).padding(.bottom, 28).frame(maxWidth: .infinity, alignment: .leading)
            }.accessibilityIdentifier("anime-filters-page")
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Button { dismiss() } label: { SpotlightPill(title: show) }.buttonStyle(.plain).monospacedDigit()
                        .padding(.horizontal, Spotlight.margin).padding(.top, 10).padding(.bottom, 8)
                        .background { Theme.background.ignoresSafeArea() }.accessibilityIdentifier("anime-filters-show")
                }
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle("Filters").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear") {
                            var value = opening; value.search = filters.search
                            filters = value
                            dubFilters.selection = DiscoveryPreferences()
                        }.disabled(!changed).accessibilityLabel("Clear filters").accessibilityIdentifier("anime-filters-clear")
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
    private var dubs: some View {
        VStack(alignment: .leading, spacing: 10) {
            group("English dub") {
                ForEach(DiscoveryDubFilter.allCases.filter { $0 != .all }, id: \.self) { option in
                    let selected = dubFilters.selection.dub == option
                    chip(option.label, selected: selected, identifier: "dub-" + option.rawValue) { dubFilters.selection.dub = selected ? .all : option }
                }
            }
            if dubFilters.selection.dub != .all { note(dubFilters.selection.dub.explanation) }
        }
    }
    private var years: some View {
        let older = filters.year.map { !Self.nearYears.contains($0) } ?? false
        return group("Year") {
            ForEach(Self.nearYears, id: \.self) { year in
                chip(String(year), selected: filters.year == year, identifier: "year-\(year)") { filters.year = filters.year == year ? nil : year }
            }
            Menu {
                Button("Any year") { filters.year = nil }
                ForEach(Array((1970...Self.thisYear + 2).reversed()), id: \.self) { year in
                    MenuChoice(title: String(year), selected: filters.year == year) { filters.year = year }
                }
            } label: { SpotlightChip(title: older ? String(filters.year ?? 0) : "Other years", selected: older, opensMenu: true) }
                .accessibilityIdentifier("anime-filter-year-other")
        }
    }
    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            MangaBakaFlowLayout(spacing: 8, lineSpacing: 8) { content() }
        }
    }
    private func chip(_ title: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { SpotlightChip(title: title, selected: selected) }.buttonStyle(SheetTap(.plain))
            .accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier("anime-filter-" + identifier)
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Covers

/// A plain cover with its title and facts under it. The list status is there
/// only for what is on a list.
struct PhoneAnimeTile: View {
    let anime: Anime
    @EnvironmentObject private var store: AppStore
    @Environment(\.libraryCardWidth) private var width
    private var titles = SeriesTitleStyle()
    init(anime: Anime) { self.anime = anime }
    private var narrow: Bool { (width ?? .infinity) < 130 }
    var body: some View {
        // Titles on covers is a choice of its own, with its own card.
        if titles.overlaid { DiscoveryAnimeTile(anime: anime) } else { plain }
    }
    private var plain: some View {
        let status = store.isSignedIn ? store.entry(for: anime.id) : nil
        return AnimeLink(id: anime.id, preview: anime) {
            VStack(alignment: .leading, spacing: 3) {
                Color.clear.aspectRatio(SeriesCardStyle.coverRatio, contentMode: .fit)
                    .overlay { AnimePoster(anime: anime, cornerRadius: 12, badgeStyle: .line) }
                    .padding(.bottom, 4)
                Text(anime.displayTitle).font((narrow ? Font.footnote : .subheadline).weight(.semibold)).foregroundStyle(Color.primary)
                    .lineLimit(2).multilineTextAlignment(.leading)
                if !LibraryCard.isCompact(width) {
                    AnimeFactsLine(anime: anime).lineLimit(1).minimumScaleFactor(0.8)
                    if let status {
                        Text(status.status?.label ?? "In library").font(.caption.weight(.semibold)).foregroundStyle(TrackingStatusTone(status.status).color).lineLimit(1)
                            .accessibilityIdentifier("explore-library-\(anime.id)")
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("discovery-entry-\(anime.id)")
    }
}
