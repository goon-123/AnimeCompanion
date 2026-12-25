import SwiftUI
import AnimeCore

/// Covers already on this device, for showing what a widget holds. Nothing is
/// requested to browse the gallery.
struct HomeSampleCovers {
    var watching: [HomeArtwork] = []
    var airing: [HomeArtwork] = []
    var planned: [HomeArtwork] = []
    var finished: [HomeArtwork] = []
    var books: [HomeArtwork] = []
    @MainActor static func gather(_ store: AppStore, _ reading: MangaReadingStore, _ library: MangaBakaStore) -> HomeSampleCovers {
        func shows(_ entries: [LibraryEntry]) -> [Anime] { HomeLibraryContent.unique(entries).compactMap(\.media).filter { store.isVisible($0) } }
        let entries = store.visibleEntries, watching = shows(store.watching)
        let mature = store.mangaBakaContent.allowsMatureSources
        let recent = reading.state.records.filter { ($0.lastReadAt != nil || $0.saved) && (mature || !$0.title.source.adult) }
            .sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }.prefix(6).map { HomeArtwork.source($0.title) }
        let tracked = library.library.lazy.compactMap(\.series).filter { $0.isVisible(contentFilter: store.mangaBakaContent) }.prefix(6).map(HomeArtwork.series)
        return HomeSampleCovers(watching: watching.prefix(8).map(HomeArtwork.anime),
            airing: watching.filter { ($0.nextAiringEpisode?.date ?? .distantPast) > .now }
                .sorted { ($0.nextAiringEpisode?.date ?? .distantFuture) < ($1.nextAiringEpisode?.date ?? .distantFuture) }.prefix(8).map(HomeArtwork.anime),
            planned: shows(entries.filter { $0.status == .planning }).prefix(8).map(HomeArtwork.anime),
            finished: shows(entries.filter { $0.status == .completed }).prefix(8).map(HomeArtwork.anime),
            books: recent + Array(tracked))
    }
    private var anime: [HomeArtwork] { [watching, planned, finished].first { !$0.isEmpty } ?? [] }
    /// The titles a widget would show, or close to them.
    func artwork(for section: HomeSection) -> [HomeArtwork] {
        let own: [HomeArtwork]
        switch section {
        case .reading, .newChapters: own = books
        case .weekly, .nextEpisode, .airing, .today: own = airing
        case .planned, .tonightPick, .randomPick, .nextSeason, .returningSeries, .seasonCountdown: own = planned
        case .hallOfFame: own = finished
        default: own = watching
        }
        return own.isEmpty ? (section.category == .reading || anime.isEmpty ? books : anime) : own
    }
    func cover(_ index: Int, for section: HomeSection) -> HomeArtwork? {
        let pool = artwork(for: section)
        return pool.isEmpty ? nil : pool[index % pool.count]
    }
}
private struct HomeSamplesKey: EnvironmentKey { static let defaultValue: HomeSampleCovers? = nil }
extension EnvironmentValues {
    /// Set by a page showing many widgets, so its library is read once.
    var homeSamples: HomeSampleCovers? {
        get { self[HomeSamplesKey.self] }
        set { self[HomeSamplesKey.self] = newValue }
    }
}

/// A widget drawn small, in a given style and size, with the person's own covers.
struct HomeWidgetMiniature: View {
    let section: HomeSection
    let style: HomeWidgetStyle
    let layout: HomeWidgetLayout
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var library: MangaBakaStore
    @Environment(\.homeSamples) private var given
    @State private var gathered: HomeSampleCovers?
    private var covers: HomeSampleCovers { given ?? gathered ?? HomeSampleCovers() }
    private var scale: CGFloat { layout == .compact ? 0.8 : (layout == .poster ? 1 : 1.2) }
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.panelBackground(0)
            if isPicture { hero(0, height: nil) } else { drawing.padding(10) }
        }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { if given == nil && gathered == nil { gathered = .gather(store, reading, library) } }
    }
    /// Widgets that are one picture fill the drawing with it.
    private var isPicture: Bool {
        switch section {
        case .seasonCountdown, .nextEpisode, .tonightPick: return true
        case .watching, .reading: return style == .featured
        default: return false
        }
    }
    @ViewBuilder private var drawing: some View {
        switch section {
        case .greeting:
            VStack(alignment: .leading, spacing: 6) { Text("Good evening").font(.footnote.bold()); line(50) }
        case .search:
            HStack(spacing: 6) { Image(systemName: "magnifyingglass").font(.caption2).foregroundStyle(Theme.accent); line(70); Spacer(minLength: 0) }
                .padding(8).background(Spotlight.panel, in: Capsule())
        case .featureLinks, .shortcuts:
            let count = style == .grid ? 8 : 4
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: style == .list ? 1 : 4), spacing: 6) {
                ForEach(HomeShortcut.defaults.prefix(style == .list ? 3 : count)) { item in
                    HStack(spacing: 6) { HomeShortcutIcon(shortcut: item, size: style == .list ? 17 : 22 * min(1.1, scale)); if style == .list { line(50); Spacer(minLength: 0) } }
                }
            }
        case .weekly where style != .grid:
            VStack(spacing: 7) {
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { day in
                        VStack(spacing: 3) {
                            Circle().fill(day == 3 ? Theme.accent : Color.secondary.opacity(0.22)).frame(width: 12, height: 12)
                            Circle().fill(day % 3 == 1 ? Color.clear : Color.secondary.opacity(0.6)).frame(width: 3, height: 3)
                        }.frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<2) { index in
                    HStack(spacing: 6) {
                        cover(index, width: 14); VStack(alignment: .leading, spacing: 3) { line(index == 0 ? 58 : 44); line(28).opacity(0.6) }
                        Spacer(minLength: 0); Capsule().fill(Theme.accent.opacity(0.3)).frame(width: 14, height: 6)
                    }
                }
            }
        case .weekly:
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<7, id: \.self) { day in
                    VStack(spacing: 4) {
                        Capsule().fill(day == 3 ? Theme.accent : Color.secondary.opacity(0.4)).frame(width: 9, height: 3)
                        if day % 3 != 1 { fill(day).overlay { if day == 3 { RoundedRectangle(cornerRadius: 4).stroke(Theme.accent, lineWidth: 1.5) } } }
                        else { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2, 2])).aspectRatio(1 / 1.45, contentMode: .fit) }
                    }
                }
            }.padding(.top, 8)
        case .activity, .libraryStats:
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array([0.4, 0.8, 0.3, 1, 0.6, 0.2, 0.7].enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: 3).fill(index % 2 == 0 ? Spotlight.episodes : Spotlight.chapters).frame(height: 54 * value)
                }
            }.frame(maxHeight: .infinity, alignment: .bottom)
        case .news, .community, .savedNews: articles
        case .welcome, .syncStatus:
            VStack(alignment: .leading, spacing: 7) { Image(systemName: section.symbol).foregroundStyle(Theme.accent); line(90); line(60) }
        case .seasonSpotlight, .watchlistBanners, .nextSeason, .returningSeries, .hallOfFame:
            if style == .list { list } else { HStack(spacing: 6) { hero(0, height: 56 * min(1.1, scale)).frame(width: 98); hero(1, height: 56 * min(1.1, scale)).frame(width: 98) } }
        default: titles
        }
    }
    @ViewBuilder private var titles: some View {
        switch style {
        case .featured:
            VStack(spacing: 6) { hero(0, height: 38); HStack(spacing: 6) { ForEach(1..<4) { tile($0) } } }
        case .carousel:
            HStack(alignment: .top, spacing: 6) { ForEach(0..<5) { index in VStack(alignment: .leading, spacing: 4) { tile(index); line(20) } } }
        case .grid:
            let across = layout == .compact ? 5 : (layout == .poster ? 4 : 3)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: across), spacing: 5) { ForEach(0..<across * 2, id: \.self) { fill($0) } }
        case .list: list
        }
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(0..<3) { index in
                HStack(spacing: 7) {
                    cover(index, width: 13)
                    VStack(alignment: .leading, spacing: 3) { line(index == 1 ? 52 : 68); line(34).opacity(0.6) }
                    Spacer(minLength: 0)
                    Capsule().fill(Theme.accent.opacity(0.3)).frame(width: 14, height: 6)
                }
            }
        }
    }
    @ViewBuilder private var articles: some View {
        switch style {
        case .list:
            VStack(alignment: .leading, spacing: 7) {
                ForEach(0..<3) { index in
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 4).fill(Theme.accent.opacity(0.25 + Double(index) * 0.1)).frame(width: 24, height: 17)
                        VStack(alignment: .leading, spacing: 3) { line(66); line(36).opacity(0.6) }; Spacer(minLength: 0)
                    }
                }
            }
        case .featured: VStack(alignment: .leading, spacing: 7) { hero(2, height: 38); line(90); line(64) }
        default: HStack(spacing: 6) { hero(2, height: 58).frame(width: 96); hero(3, height: 58).frame(width: 96) }
        }
    }
    private func tile(_ index: Int) -> some View { cover(index, width: 26 * scale) }
    private func line(_ width: CGFloat) -> some View { Capsule().fill(Color.secondary.opacity(0.35)).frame(width: width, height: 4) }
    @ViewBuilder private func cover(_ index: Int, width: CGFloat) -> some View {
        if let artwork = covers.cover(index, for: section) { HomeCover(artwork: artwork, width: width, cornerRadius: 4) }
        else { blank(index).frame(width: width, height: width * 1.45) }
    }
    private func fill(_ index: Int) -> some View {
        Color.clear.aspectRatio(1 / 1.45, contentMode: .fit).overlay { GeometryReader { geometry in if geometry.size.width > 0 { cover(index, width: geometry.size.width) } } }
    }
    private func blank(_ index: Int) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [Theme.accent.opacity(0.55), Theme.accent.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .hueRotation(.degrees(Double(index % 5) * 28))
    }
    private func hero(_ index: Int, height: CGFloat?) -> some View {
        GeometryReader { geometry in
            Group {
                if let artwork = covers.cover(index, for: section) { HomeSamplePicture(artwork: artwork, size: geometry.size) } else { blank(index) }
            }.frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }.frame(height: height)
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Capsule().fill(.white.opacity(0.9)).frame(width: height == nil ? 64 : 42, height: height == nil ? 6 : 4)
                    if height == nil { Capsule().fill(.white.opacity(0.5)).frame(width: 40, height: 4) }
                }.padding(height == nil ? 12 : 7)
            }
            .clipShape(RoundedRectangle(cornerRadius: height == nil ? 0 : 8, style: .continuous))
    }
}

/// A title's widest picture, filling a space of any shape.
struct HomeSamplePicture: View {
    let artwork: HomeArtwork
    let size: CGSize
    var body: some View {
        switch artwork {
        case .anime(let anime): HomeWideArtwork(anime: anime, size: size)
        default:
            // Covers are tall: the top of one shows more than its middle.
            Color.clear.frame(width: size.width, height: size.height)
                .overlay(alignment: .top) { HomeCover(artwork: artwork, width: max(1, size.width, size.height / 1.45), cornerRadius: 0) }.clipped()
        }
    }
}

/// One widget on offer: how it looks, what it does, and a button that adds it.
struct HomeWidgetCard: View {
    let section: HomeSection
    let preferences: HomePreferences
    let open: () -> Void
    let add: () -> Void
    var body: some View {
        let shown = !preferences.hidden.contains(section)
        HomeOfferCard(title: section.title, detail: section.detail, shown: shown, identifier: section.rawValue, open: open, add: add) {
            HomeWidgetMiniature(section: section, style: preferences.style(for: section), layout: preferences.layout(for: section))
        }.accessibilityElement(children: .contain)
    }
}

/// A pinned search on offer, with its covers.
struct HomeFeedCard: View {
    let feed: DiscoveryFeed
    let shown: Bool
    let open: () -> Void
    let add: () -> Void
    @ObservedObject private var slot: DiscoveryFeedLoader.Slot
    init(feed: DiscoveryFeed, shown: Bool, open: @escaping () -> Void, add: @escaping () -> Void) {
        self.feed = feed; self.shown = shown; self.open = open; self.add = add
        _slot = ObservedObject(wrappedValue: DiscoveryFeedLoader.shared.slot(feed.id))
    }
    var body: some View {
        let chips = feed.query.chips
        HomeOfferCard(title: feed.name, detail: chips.isEmpty ? feed.query.sortLabel : chips.prefix(3).joined(separator: ", "), shown: shown,
                      identifier: "feed-" + feed.name, open: open, add: add) {
            ZStack {
                feed.gradient
                DiscoveryFeedCollage(series: slot.state?.items ?? [], accent: feed.accent.color, height: 78).padding(.trailing, 30)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }.accessibilityElement(children: .contain)
    }
}

private struct HomeOfferCard<Picture: View>: View {
    let title: String
    let detail: String
    let shown: Bool
    let identifier: String
    let open: () -> Void
    let add: () -> Void
    @ViewBuilder let picture: () -> Picture
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 9) {
                // A drawing wider than its card must not push the card over its neighbor.
                Color.clear.frame(height: 104).overlay { picture() }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.bold)).lineLimit(2)
                    Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                }.multilineTextAlignment(.leading)
            }.foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .topLeading).opacity(shown ? 0.55 : 1).contentShape(Rectangle())
        }.buttonStyle(SheetTapStyle()).accessibilityLabel(title + (shown ? ", on Home" : "")).accessibilityValue(detail).accessibilityHint("Shows it with its styles and sizes")
            .accessibilityIdentifier("home-gallery-" + identifier)
            .overlay(alignment: .topTrailing) {
                ZStack(alignment: .bottomTrailing) {
                    Color.clear.allowsHitTesting(false)
                    if shown {
                        Text("On Home").font(.footnote.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 11).frame(height: 28)
                            .background(.black.opacity(0.6), in: Capsule()).allowsHitTesting(false).accessibilityHidden(true)
                    } else {
                        Button(action: add) {
                            Image(systemName: "plus").font(.body.weight(.bold)).foregroundStyle(Theme.onAccent).frame(width: 44, height: 44).background(Theme.accent, in: Circle())
                                .contentShape(Circle())
                        }.buttonStyle(SheetTapStyle()).accessibilityLabel("Add " + title).accessibilityIdentifier("home-add-" + identifier)
                    }
                }.padding(8).frame(maxWidth: .infinity).frame(height: 104)
            }
    }
}

/// Every widget Home can show, drawn as it looks, with a search. Tap one to
/// choose its style and size first, or add it straight away.
struct HomeWidgetGallery: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var library: MangaBakaStore
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Opened as a sheet of its own, it closes with Done.
    var closes = true
    @State private var query = ""
    @State private var editor: DiscoveryFeedEditorRequest?
    @State private var samples: HomeSampleCovers?
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 280 : 158, maximum: 260), spacing: 14, alignment: .top)] }
    var body: some View {
        let preferences = HomePreferences(saved: saved), feeds = DiscoveryFeeds(saved: savedFeeds)
        let feedMatches = feeds.arranged.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        let groups = HomeWidgetCategory.allCases.map { category in (category, category.sections.filter(matches)) }.filter { !$0.1.isEmpty }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(groups, id: \.0) { category, sections in
                    group(category.title) {
                        ForEach(sections) { section in
                            HomeWidgetCard(section: section, preferences: preferences) { navigator?.open { HomeGalleryDetail(section: section) } }
                                add: { update { $0.setVisible(section, true) } }
                        }
                    }
                }
                if groups.isEmpty && feedMatches.isEmpty { ContentUnavailableView.search(text: query) }
                if !feedMatches.isEmpty {
                    group("Your feeds") {
                        ForEach(feedMatches) { feed in
                            HomeFeedCard(feed: feed, shown: preferences.feeds.contains(feed.id)) { navigator?.open(DiscoveryFeedRoute(id: feed.id)) }
                                add: { update { $0.pinFeed(feed.id) } }
                        }
                    }
                }
                if query.isEmpty {
                    Button { editor = .new(home: true, explore: false) } label: { SpotlightChip(title: "New feed", symbol: "plus") }
                        .buttonStyle(SheetTapStyle()).disabled(feeds.isFull).accessibilityIdentifier("home-new-feed")
                }
            }.padding(20)
        }.background(Theme.background).searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a widget")
            .environment(\.homeSamples, samples ?? HomeSampleCovers())
            .onAppear { if samples == nil { samples = .gather(store, reading, library) } }
            .discoveryFeedEditor($editor)
            .navigationTitle("Add widgets").navigationBarTitleDisplayMode(.inline)
            .toolbar { if closes { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
            .accessibilityIdentifier("home-widget-gallery")
    }
    private func group<Cards: View>(_ title: String, @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).wideText(20).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) { cards() }
        }
    }
    private func matches(_ section: HomeSection) -> Bool {
        query.isEmpty || (section.title + " " + section.detail + " " + section.category.title).localizedCaseInsensitiveContains(query)
    }
    private func update(_ change: (inout HomePreferences) -> Void) {
        var value = HomePreferences(saved: saved); change(&value)
        withAnimation(AppMotion.content(reduceMotion)) { saved = value.saved }
    }
}

/// Try a widget before it goes on Home. Nothing is saved until it is added;
/// one that is already there changes as you choose.
struct HomeGalleryDetail: View {
    let section: HomeSection
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    @State private var draft: String?
    private var shown: Bool { !HomePreferences(saved: saved).hidden.contains(section) }
    private var options: Binding<String> {
        Binding(get: { shown ? saved : (draft ?? saved) }, set: { if shown { saved = $0 } else { draft = $0 } })
    }
    var body: some View {
        Form {
            Section {
                HomeWidgetLivePreview(slot: .section(section), saved: options.wrappedValue).listRowBackground(Theme.background)
            } footer: { Text(section.detail) }
            HomeWidgetOptions(slot: .section(section), saved: options)
        }.safeAreaInset(edge: .bottom) {
            Group {
                if shown {
                    Label("On your Home", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.accent).frame(maxWidth: .infinity, minHeight: 50)
                } else {
                    Button { add() } label: { SpotlightPill(title: "Add to Home", symbol: "plus") }.buttonStyle(.plain).accessibilityIdentifier("home-gallery-add")
                }
            }.padding(.horizontal, 20).padding(.vertical, 10).background(.bar)
        }.navigationTitle(section.title).navigationBarTitleDisplayMode(.inline)
    }
    private func add() {
        // Only this widget's choices: the rest of Home may have changed since.
        var value = HomePreferences(saved: saved)
        if let draft { value.copyOptions(section, from: HomePreferences(saved: draft)); value.setWidth(HomePreferences(saved: draft).width(for: .section(section)), for: .section(section)) }
        value.setVisible(section, true); saved = value.saved; draft = nil
    }
}
