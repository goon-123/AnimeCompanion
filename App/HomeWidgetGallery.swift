import SwiftUI
import AnimeCore

/// Covers already on this device, for drawing what a widget looks like.
/// Nothing is requested to browse the gallery.
private struct HomeSampleCovers {
    var anime: [HomeArtwork] = []
    var books: [HomeArtwork] = []
    func cover(_ index: Int, books wantsBooks: Bool) -> HomeArtwork? {
        let pool = wantsBooks ? (books.isEmpty ? anime : books) : (anime.isEmpty ? books : anime)
        return pool.isEmpty ? nil : pool[index % pool.count]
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
    @State private var covers = HomeSampleCovers()
    private var books: Bool { section.category == .reading }
    private var scale: CGFloat { layout == .compact ? 0.8 : (layout == .poster ? 1 : 1.2) }
    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.surface
            drawing.padding(9)
        }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { if covers.anime.isEmpty && covers.books.isEmpty { covers = gather() } }
    }
    private func gather() -> HomeSampleCovers {
        let shows = store.watching.compactMap(\.media) + store.visibleEntries.lazy.compactMap(\.media).prefix(8)
        var seen = Set<Int>()
        let recent = reading.state.records.filter { $0.lastReadAt != nil || $0.saved }.prefix(6).map { HomeArtwork.source($0.title) }
        let tracked = library.library.lazy.compactMap(\.series).filter { $0.isVisible(contentFilter: store.mangaBakaContent) }.prefix(6).map(HomeArtwork.series)
        return HomeSampleCovers(anime: shows.filter { seen.insert($0.id).inserted }.prefix(8).map(HomeArtwork.anime), books: Array(tracked) + recent)
    }
    @ViewBuilder private var drawing: some View {
        switch section {
        case .greeting:
            VStack(alignment: .leading, spacing: 6) { Text("Good evening").font(.footnote.bold()); line(50) }
        case .search:
            HStack(spacing: 6) { Image(systemName: "magnifyingglass").font(.caption2).foregroundStyle(Theme.accent); line(70); Spacer(minLength: 0) }
                .padding(8).background(Theme.secondarySurface, in: Capsule())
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
                    RoundedRectangle(cornerRadius: 3).fill(index % 2 == 0 ? Color.purple : Color.orange).frame(height: 54 * value)
                }
            }.frame(maxHeight: .infinity, alignment: .bottom)
        case .news, .community, .savedNews: articles
        case .welcome, .syncStatus:
            VStack(alignment: .leading, spacing: 7) { Image(systemName: section.symbol).foregroundStyle(Theme.accent); line(90); line(60) }
        case .seasonCountdown, .nextEpisode, .tonightPick: hero(0, height: 60)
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
        if let artwork = covers.cover(index, books: books) { HomeCover(artwork: artwork, width: width, cornerRadius: 4) }
        else { blank(index).frame(width: width, height: width * 1.45) }
    }
    private func fill(_ index: Int) -> some View {
        Color.clear.aspectRatio(1 / 1.45, contentMode: .fit).overlay { GeometryReader { geometry in if geometry.size.width > 0 { cover(index, width: geometry.size.width) } } }
    }
    private func blank(_ index: Int) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [Theme.accent.opacity(0.55), Theme.accent.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .hueRotation(.degrees(Double(index % 5) * 28))
    }
    private func hero(_ index: Int, height: CGFloat) -> some View {
        GeometryReader { geometry in
            Group {
                if case .anime(let anime)? = covers.cover(index, books: books) {
                    ArtworkImage(url: anime.bannerImage.flatMap(URL.init(string:)) ?? anime.coverURL, pointSize: 160) { $0.resizable().scaledToFill() } placeholder: { blank(index) }
                } else if let artwork = covers.cover(index, books: books) { HomeCover(artwork: artwork, width: max(1, geometry.size.width), cornerRadius: 0) }
                else { blank(index) }
            }.frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }.frame(height: height)
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) { Capsule().fill(.white.opacity(0.85)).frame(width: 42, height: 4).padding(7) }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Every widget Home can show, drawn as it looks. Tap one to choose its style
/// and size first, or add it straight away.
struct HomeWidgetGallery: View {
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var editor: DiscoveryFeedEditorRequest?
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 280 : 158, maximum: 260), spacing: 14, alignment: .top)] }
    var body: some View {
        let preferences = HomePreferences(saved: saved), feeds = DiscoveryFeeds(saved: savedFeeds)
        let feedMatches = feeds.arranged.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        let groups = HomeWidgetCategory.allCases.map { category in (category, category.sections.filter(matches)) }.filter { !$0.1.isEmpty }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if query.isEmpty {
                    Text("Tap a widget to try its styles, or add it right away. New widgets keep their place in your order.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(groups, id: \.0) { category, sections in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(category.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) { ForEach(sections) { card($0, preferences) } }
                    }
                }
                if groups.isEmpty && feedMatches.isEmpty { ContentUnavailableView.search(text: query) }
                if query.isEmpty || !feedMatches.isEmpty { feedList(feedMatches, preferences, isFull: feeds.isFull) }
            }.padding(20)
        }.background(Theme.background).searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a widget")
            .discoveryFeedEditor($editor)
            .navigationTitle("Add widgets").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .accessibilityIdentifier("home-widget-gallery")
    }
    private func matches(_ section: HomeSection) -> Bool {
        query.isEmpty || (section.title + " " + section.detail + " " + section.category.title).localizedCaseInsensitiveContains(query)
    }
    private func card(_ section: HomeSection, _ preferences: HomePreferences) -> some View {
        let shown = !preferences.hidden.contains(section)
        return PageLink { HomeGalleryDetail(section: section) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HomeWidgetMiniature(section: section, style: preferences.style(for: section), layout: preferences.layout(for: section))
                    .frame(maxWidth: .infinity).frame(height: 98)
                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(shown ? Theme.accent.opacity(0.6) : Theme.border) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title).font(.footnote.weight(.semibold)).lineLimit(2)
                    Text(section.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                }.multilineTextAlignment(.leading)
            }.foregroundStyle(.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(section.title + (shown ? ", on Home" : "")).accessibilityHint("Preview and choose a style")
            .accessibilityIdentifier("home-gallery-" + section.rawValue)
            .overlay(alignment: .topTrailing) {
                if shown { onHome(Theme.accent) }
                else { addButton(section.title, "home-add-" + section.rawValue, Theme.accent) { update { $0.setVisible(section, true) } } }
            }
    }
    private func feedList(_ feeds: [DiscoveryFeed], _ preferences: HomePreferences, isFull: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Discovery feeds").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text("Your saved searches, kept up to date.").font(.caption).foregroundStyle(.secondary)
            }
            if !feeds.isEmpty {
                HomeRowPanel(items: feeds) { feed in
                    HStack(spacing: 12) {
                        DiscoveryFeedIcon(feed: feed, size: 36)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(feed.name).font(.subheadline.weight(.semibold))
                            DiscoveryFeedChips(feed: feed, limit: 2)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if preferences.feeds.contains(feed.id) { onHome(feed.accent.color) }
                        else { addButton(feed.name, "home-add-feed-" + feed.name, feed.accent.color) { update { $0.pinFeed(feed.id) } } }
                    }
                }
            }
            if query.isEmpty {
                Button { editor = .new(home: true, explore: false) } label: { Label("New discovery feed", systemImage: "rectangle.stack.badge.plus").frame(minHeight: 44) }
                    .disabled(isFull).accessibilityIdentifier("home-new-feed")
            }
        }
    }
    private func onHome(_ color: Color) -> some View {
        Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, color)
            .frame(width: 44, height: 44).accessibilityLabel("Already on Home")
    }
    private func addButton(_ title: String, _ identifier: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, color)
                .shadow(color: .black.opacity(0.25), radius: 3).frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Add " + title).accessibilityIdentifier(identifier)
    }
    private func update(_ change: (inout HomePreferences) -> Void) {
        var value = HomePreferences(saved: saved); change(&value)
        withAnimation(AppMotion.content(reduceMotion)) { saved = value.saved }
    }
}

/// Try a widget before it goes on Home. Nothing is saved until it is added;
/// one that is already there changes as you choose.
private struct HomeGalleryDetail: View {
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
                    Button { add() } label: { Label("Add to Home", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 34) }
                        .buttonStyle(.borderedProminent).foregroundStyle(Theme.background).accessibilityIdentifier("home-gallery-add")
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
