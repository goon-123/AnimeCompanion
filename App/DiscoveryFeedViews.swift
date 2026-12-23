import SwiftUI
import AnimeCore

/// A feed's icon on its accent: the mark that makes each feed feel like its own channel.
struct DiscoveryFeedIcon: View {
    let feed: DiscoveryFeed
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: feed.symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [feed.accent.color, feed.accent.color.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .shadow(color: feed.accent.color.opacity(0.35), radius: size * 0.12, y: size * 0.06)
            .accessibilityHidden(true)
    }
}

/// Compact genre and tag indicators.
struct DiscoveryFeedChips: View {
    let feed: DiscoveryFeed
    var limit = 3
    var body: some View {
        let chips = feed.query.chips
        HStack(spacing: 5) {
            ForEach(Array(chips.prefix(limit).enumerated()), id: \.offset) { _, chip in
                Text(chip).font(.caption2.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .foregroundStyle(chip.hasPrefix("Not ") ? Color.secondary : feed.accent.color)
                    .background((chip.hasPrefix("Not ") ? Color.secondary : feed.accent.color).opacity(0.13), in: Capsule())
            }
            if chips.count > limit {
                Text("+\(chips.count - limit)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            if chips.isEmpty { Text(feed.query.sortLabel).font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
        }.accessibilityElement(children: .ignore).accessibilityLabel(chips.isEmpty ? feed.query.sortLabel : chips.joined(separator: ", "))
    }
}

/// Up to four covers fanned out, built from the feed's own results.
struct DiscoveryFeedCollage: View {
    let series: [MangaBakaSeries]
    let accent: Color
    var height: CGFloat = 150
    var body: some View {
        let width = height / 1.45
        let shown = Array(series.prefix(4))
        ZStack {
            if shown.isEmpty {
                ForEach(0..<3, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 12).fill(accent.opacity(0.18 + Double(index) * 0.08))
                        .frame(width: width, height: height)
                        .rotationEffect(.degrees(Double(index - 1) * 9)).offset(x: CGFloat(index - 1) * width * 0.42)
                }
            }
            ForEach(Array(shown.enumerated().reversed()), id: \.element.id) { index, item in
                let spread = CGFloat(index) - CGFloat(shown.count - 1) / 2
                MangaBakaCover(series: item, width: width, cornerRadius: 12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.18)))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
                    .rotationEffect(.degrees(Double(spread) * 8))
                    .offset(x: spread * width * 0.42, y: abs(spread) * 6)
                    .zIndex(Double(shown.count - index))
            }
        }.frame(height: height + 20).accessibilityHidden(true)
    }
}

/// A pinned feed on Home or Explore, in the feed's own display style.
struct DiscoveryFeedSection: View {
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    /// This feed's results only: another feed loading doesn't redraw this one.
    @ObservedObject private var slot: DiscoveryFeedLoader.Slot
    private var loader: DiscoveryFeedLoader { .shared }
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.homeShelfInset) private var shelfInset
    @Environment(\.homeVisuals) private var visuals
    /// Home pads its widgets; covers still slide in from the screen's edge.
    private var bleed: CGFloat { inset == 0 ? shelfInset : 0 }
    let feed: DiscoveryFeed
    var inset: CGFloat
    /// Results for the editor's live preview, instead of the feed's saved ones.
    var preview: [MangaBakaSeries]?
    /// Home and Explore give the feed a menu of their own that includes `DiscoveryFeedMenu`.
    var hostMenu: Bool
    @State private var editor: DiscoveryFeedEditorRequest?
    init(feed: DiscoveryFeed, inset: CGFloat = 20, preview: [MangaBakaSeries]? = nil, hostMenu: Bool = false) {
        self.feed = feed; self.inset = inset; self.preview = preview; self.hostMenu = hostMenu
        _slot = ObservedObject(wrappedValue: DiscoveryFeedLoader.shared.slot(feed.id))
    }
    private var state: DiscoveryFeedLoader.State? { preview == nil ? slot.state : nil }
    private var items: [MangaBakaSeries] {
        let library = feed.excludeLibrary ? DiscoveryFeedLibrary.make(account: account, reading: reading, links: links) : DiscoveryLibrary()
        return DiscoveryFeedResults.visible((preview ?? state?.items ?? []).map(details.complete), feed: feed,
                                            contentFilter: preferences.mangaBakaContent, library: library)
    }
    var body: some View {
        let items = self.items
        Group {
            switch feed.style {
            case .carousel: carousel(items)
            case .shelf: shelf(items)
            case .grid: grid(items)
            case .featured: featured(items)
            case .compact: compact(items)
            }
        }
        .task(id: "\(feed.query.signature(contentFilter: preferences.mangaBakaContent, limit: DiscoveryFeedLoader.pageLimit))") {
            guard preview == nil else { return }
            await loader.load(feed, api: account.api, contentFilter: preferences.mangaBakaContent)
        }
        .contextMenu { if preview == nil && !hostMenu { DiscoveryFeedMenu(feed: feed) { editor = .edit(feed) } } }
        .discoveryFeedEditor($editor)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("discovery-feed-" + feed.name)
    }


    private func header(_ items: [MangaBakaSeries], large: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 12) {
            DiscoveryFeedIcon(feed: feed, size: large ? 44 : 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(feed.name).font(large ? .title2.bold() : .title3.bold()).lineLimit(1)
                    if let fresh = freshCount(items), fresh > 0 { DiscoveryFreshBadge(count: fresh, accent: feed.accent.color) }
                }
                DiscoveryFeedChips(feed: feed)
            }
            Spacer(minLength: 6)
            if state?.loading == true && !items.isEmpty { ProgressView().controlSize(.small) }
            NavigationLink(value: DiscoveryFeedRoute(id: feed.id)) {
                HStack(spacing: 3) { Text("View All"); Image(systemName: "chevron.right").font(.caption.weight(.bold)) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(feed.accent.color)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("View all of " + feed.name)
                .accessibilityIdentifier("discovery-feed-view-all")
        }
    }
    private func freshCount(_ items: [MangaBakaSeries]) -> Int? {
        guard let fresh = state?.fresh, !fresh.isEmpty else { return nil }
        return items.filter { fresh.contains($0.id) }.count
    }

    @ViewBuilder private func status(_ items: [MangaBakaSeries]) -> some View {
        if items.isEmpty {
            if state == nil || state?.loading == true || (state?.updated == nil && state?.error == nil) {
                EmptyView()
            } else if let error = state?.error {
                NoticeView(message: error) { refresh() }
            } else {
                Label(feed.excludeLibrary ? "Nothing new here: everything that matches is already in your library." : "No series match this feed right now.",
                      systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else if let error = state?.error {
            Button { refresh() } label: {
                Label("Showing saved results. Couldn't refresh: \(error)", systemImage: "arrow.clockwise")
                    .font(.caption).foregroundStyle(.orange).multilineTextAlignment(.leading)
            }.buttonStyle(.plain)
        }
    }
    private func refresh() { Task { await loader.load(feed, api: account.api, contentFilter: preferences.mangaBakaContent, refresh: true) } }
    private var loadingPlaceholders: Bool {
        if let preview { return preview.isEmpty }
        return (state?.items ?? []).isEmpty && state?.error == nil && (state == nil || state?.loading == true || state?.updated == nil)
    }

    private func carousel(_ items: [MangaBakaSeries]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header(items).padding(.horizontal, inset)
            if !items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(items.prefix(DiscoveryFeedResults.previewLimit)) { series in
                            NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
                                MangaBakaCard(series: series, width: 128).overlay(alignment: .topTrailing) { newMark(series) }
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, inset + bleed)
                }.padding(.horizontal, -bleed)
            } else if loadingPlaceholders {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: 14).fill(feed.accent.color.opacity(0.10)).frame(width: 128, height: 186) }
                    }.padding(.horizontal, inset)
                }.disabled(true).accessibilityLabel("Loading " + feed.name)
            }
            status(items).padding(.horizontal, inset)
        }
    }

    /// Covers only, in the space of one line of a carousel.
    private func shelf(_ items: [MangaBakaSeries]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(items).padding(.horizontal, inset)
            if !items.isEmpty || loadingPlaceholders {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        if items.isEmpty {
                            ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: 9).fill(feed.accent.color.opacity(0.10)).frame(width: 74, height: 107) }
                        }
                        ForEach(items.prefix(DiscoveryFeedResults.previewLimit)) { series in
                            NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
                                MangaBakaCover(series: series, width: 74, cornerRadius: 9).overlay(alignment: .topTrailing) { newMark(series) }
                            }.buttonStyle(.plain).accessibilityLabel(series.displayTitle)
                        }
                    }.padding(.horizontal, inset + bleed)
                }.frame(height: 108).padding(.horizontal, -bleed)
            }
            status(items).padding(.horizontal, inset)
        }
    }

    private func grid(_ items: [MangaBakaSeries]) -> some View {
        let columns = visuals.width > 0 ? (visuals.width >= 640 ? 6 : 3) : (sizeClass == .regular ? 6 : 3)
        return VStack(alignment: .leading, spacing: 12) {
            header(items)
            if !items.isEmpty || loadingPlaceholders {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), alignment: .leading, spacing: 12) {
                    if items.isEmpty {
                        ForEach(0..<columns * 2, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 10).fill(feed.accent.color.opacity(0.10)).aspectRatio(1 / 1.45, contentMode: .fit)
                        }
                    }
                    ForEach(items.prefix(columns * 2)) { series in
                        NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
                            VStack(alignment: .leading, spacing: 5) {
                                Color.clear.aspectRatio(1 / 1.45, contentMode: .fit)
                                    .overlay { ArtworkImage(url: series.coverURL, pointSize: 120) { $0.resizable().scaledToFill() } placeholder: { feed.accent.color.opacity(0.12) } }
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(alignment: .topTrailing) { newMark(series) }
                                Text(series.displayTitle).font(.caption.weight(.semibold)).lineLimit(2, reservesSpace: true)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(series.displayTitle)
                    }
                }
            }
            status(items)
        }.padding(14).background(feed.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(feed.accent.color.opacity(0.18)))
            .padding(.horizontal, inset)
    }

    private func featured(_ items: [MangaBakaSeries]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: DiscoveryFeedRoute(id: feed.id)) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        DiscoveryFeedIcon(feed: feed, size: 44)
                        Text(feed.name).font(.title2.bold()).lineLimit(2).multilineTextAlignment(.leading)
                        DiscoveryFeedChips(feed: feed, limit: 3)
                        HStack(spacing: 6) {
                            if let fresh = freshCount(items), fresh > 0 { DiscoveryFreshBadge(count: fresh, accent: feed.accent.color) }
                            Text(summary(items)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Label("View All", systemImage: "arrow.right").font(.subheadline.weight(.semibold)).foregroundStyle(feed.accent.color)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    DiscoveryFeedCollage(series: items, accent: feed.accent.color, height: 136).frame(width: 150)
                }.padding(18)
                    .background {
                        ZStack {
                            Theme.surface
                            feed.gradient
                            RadialGradient(colors: [feed.accent.color.opacity(0.35), .clear], center: .topTrailing, startRadius: 4, endRadius: 260)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(feed.accent.color.opacity(0.22)))
                    .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityLabel(feed.name + ", " + summary(items))
                .accessibilityHint("Opens the feed").accessibilityIdentifier("discovery-feed-card")
            status(items)
        }.padding(.horizontal, inset)
    }

    private func compact(_ items: [MangaBakaSeries]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: DiscoveryFeedRoute(id: feed.id)) {
                HStack(spacing: 12) {
                    DiscoveryFeedIcon(feed: feed, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(feed.name).font(.headline).lineLimit(1)
                            if let fresh = freshCount(items), fresh > 0 { DiscoveryFreshBadge(count: fresh, accent: feed.accent.color) }
                        }
                        DiscoveryFeedChips(feed: feed, limit: 2)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: -16) {
                        ForEach(Array(items.prefix(3).enumerated()), id: \.element.id) { index, series in
                            MangaBakaCover(series: series, width: 34, cornerRadius: 6)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.background, lineWidth: 2))
                                .zIndex(Double(3 - index))
                        }
                    }
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                }.padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(feed.accent.color.opacity(0.2)))
                    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityLabel(feed.name + ", " + summary(items))
                .accessibilityIdentifier("discovery-feed-card")
            status(items)
        }.padding(.horizontal, inset)
    }

    private func summary(_ items: [MangaBakaSeries]) -> String {
        if items.isEmpty { return state?.loading == true || state == nil ? "Loading…" : "No series yet" }
        let count = items.count >= DiscoveryFeedLoader.pageLimit ? "\(items.count)+ series" : "\(items.count) series"
        guard let updated = state?.updated else { return count }
        return count + " · updated " + updated.formatted(.relative(presentation: .named))
    }
    @ViewBuilder private func newMark(_ series: MangaBakaSeries) -> some View {
        if state?.fresh.contains(series.id) == true {
            Text("NEW").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 3).background(feed.accent.color, in: Capsule()).padding(6)
                .accessibilityLabel("New in this feed")
        }
    }
}

struct DiscoveryFreshBadge: View {
    let count: Int
    let accent: Color
    var body: some View {
        Text("\(count) new").font(.caption2.weight(.bold)).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3).background(accent, in: Capsule())
            .accessibilityLabel("\(count) new series")
    }
}

/// The whole feed, with its saved filters and sort already applied.
struct DiscoveryFeedView: View {
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @ObservedObject private var slot: DiscoveryFeedLoader.Slot
    private var loader: DiscoveryFeedLoader { .shared }
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @AppStorage(HomePreferences.storageKey) private var home = ""
    @AppStorage("explore.layout.reading.v1") private var explore = ""
    private var layoutChoice = SeriesLayoutChoice(.feeds)
    private var layout: String { layoutChoice.mode.rawValue }
    private var posters = PosterPreferences(.library)
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    init(id: UUID) {
        self.id = id
        _slot = ObservedObject(wrappedValue: DiscoveryFeedLoader.shared.slot(id))
    }
    @State private var editor: DiscoveryFeedEditorRequest?
    @State private var more: [MangaBakaSeries] = []
    @State private var shownSignature: String?
    @State private var page = 1
    @State private var hasMore = true
    @State private var loadingMore = false
    @State private var moreError: String?
    @State private var confirmDelete = false
    private var feed: DiscoveryFeed? { DiscoveryFeeds(saved: savedFeeds)[id] }

    var body: some View {
        Group {
            if let feed { content(feed) }
            else { ContentUnavailableView("Feed deleted", systemImage: "rectangle.stack.badge.minus", description: Text("This discovery feed no longer exists.")) }
        }.background(Theme.background).navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ feed: DiscoveryFeed) -> some View {
        let state = slot.state
        let library = feed.excludeLibrary ? DiscoveryFeedLibrary.make(account: account, reading: reading, links: links) : DiscoveryLibrary()
        let items = DiscoveryFeedResults.visible(((state?.items ?? []) + more).map(details.complete), feed: feed,
                                                 contentFilter: preferences.mangaBakaContent, library: library)
        return GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hero(feed, items: items, state: state)
                    if let error = state?.error {
                        NoticeView(message: items.isEmpty ? error : "Showing saved results. Couldn't refresh: " + error) {
                            Task { await reload(feed) }
                        }
                    }
                    if items.isEmpty, let state, !state.loading, state.updated != nil, state.error == nil {
                        ContentUnavailableView {
                            Label("No series yet", systemImage: "sparkle.magnifyingglass")
                        } description: {
                            Text(feed.excludeLibrary ? "Everything that matches is already in your library. Turn off “Leave out my library” to see it." : "Nothing matches these filters right now. New series appear here as they're added.")
                        } actions: { Button("Edit feed") { editor = .edit(feed) }.buttonStyle(.borderedProminent).tint(feed.accent.color) }
                    }
                    if !items.isEmpty {
                        SeriesControlsRow(.feeds, identifier: "discovery-feed-layout", columnsIdentifier: "discovery-feed-columns") {
                            Text("\(items.count.formatted()) series").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    results(items, feed: feed, state: state, width: geometry.size.width)
                    if loadingMore || (items.isEmpty && (state == nil || state?.loading == true)) {
                        ProgressView("Loading stories…").frame(maxWidth: .infinity).padding()
                    }
                    if let moreError { NoticeView(message: moreError) { Task { await next(feed) } } }
                    AutomaticPageFooter(cursor: "\(feed.id)-\(page)", ready: hasMore && !loadingMore && moreError == nil && state?.updated != nil && !(state?.items.isEmpty ?? true)) {
                        await next(feed)
                    }
                    MangaBakaAttribution().padding(.top, 8)
                }.padding(20).frame(maxWidth: 1180).frame(maxWidth: .infinity)
            }.refreshable { await reload(feed) }
        }
        .navigationTitle(feed.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit feed", systemImage: "slider.horizontal.3") { editor = .edit(feed) }
                    NavigationLink(value: MangaBakaBrowseRoute(query: feed.query.query)) {
                        Label("Open in Discovery", systemImage: "magnifyingglass")
                    }
                    Toggle(isOn: Binding(get: { DiscoveryFeedPins.home(feed.id, saved: home) }, set: { DiscoveryFeedPins.setHome(feed.id, $0) })) {
                        Label("Pin to Home", systemImage: "house")
                    }
                    Toggle(isOn: Binding(get: { DiscoveryFeedPins.explore(feed.id, saved: explore) }, set: { DiscoveryFeedPins.setExplore(feed.id, $0) })) {
                        Label("Pin to Explore", systemImage: "safari")
                    }
                    Toggle(isOn: Binding(get: { feed.favorite }, set: { on in DiscoveryFeedActions.update { $0.setFavorite(feed.id, on) } })) {
                        Label("Favorite", systemImage: "star")
                    }
                    Divider()
                    Button("Delete feed", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Feed options").accessibilityIdentifier("discovery-feed-options")
            }
        }
        .discoveryFeedEditor($editor)
        .confirmationDialog("Delete “\(feed.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete feed", role: .destructive) { DiscoveryFeedActions.delete(feed.id); dismiss() }
        } message: { Text("The feed is removed from Home and Explore. Your library isn't changed.") }
        .task(id: feed.query.signature(contentFilter: preferences.mangaBakaContent, limit: DiscoveryFeedLoader.pageLimit)) {
            // Runs again on every return to this page: only a changed feed starts over.
            let signature = feed.query.signature(contentFilter: preferences.mangaBakaContent, limit: DiscoveryFeedLoader.pageLimit)
            if shownSignature != signature {
                shownSignature = signature
                more = []; page = 1; hasMore = true; moreError = nil
            }
            await loader.load(feed, api: account.api, contentFilter: preferences.mangaBakaContent)
        }
        .onDisappear { loader.markSeen(feed.id) }
    }

    private func hero(_ feed: DiscoveryFeed, items: [MangaBakaSeries], state: DiscoveryFeedLoader.State?) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                DiscoveryFeedIcon(feed: feed, size: 52)
                Text(feed.name).font(.largeTitle.bold()).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("discovery-feed-title")
                DiscoveryFeedChips(feed: feed, limit: 6)
                HStack(spacing: 6) {
                    Label(feed.query.sortLabel, systemImage: "arrow.up.arrow.down")
                    if feed.excludeLibrary { Label("Not in my library", systemImage: "books.vertical") }
                }.font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
                if let updated = state?.updated {
                    HStack(spacing: 4) {
                        if state?.loading == true { ProgressView().controlSize(.mini) }
                        Text("Updated " + updated.formatted(.relative(presentation: .named)))
                    }.font(.caption2).foregroundStyle(.tertiary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            DiscoveryFeedCollage(series: items, accent: feed.accent.color, height: 150).frame(width: 160)
        }.padding(20)
            .background { ZStack { Theme.surface; feed.gradient } }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(feed.accent.color.opacity(0.22)))
    }

    @ViewBuilder private func results(_ items: [MangaBakaSeries], feed: DiscoveryFeed, state: DiscoveryFeedLoader.State?, width: CGFloat) -> some View {
        if layout == "list" {
            let cover = posters.seriesRowWidth(in: min(1180, width) - 40, accessible: textSize.isAccessibilitySize)
            SeriesList(items: items, identifier: "discovery-feed-list") { series in
                NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
                    MangaBakaListRow(series: series, posterWidth: cover).overlay(alignment: .topTrailing) { newMark(series, feed: feed, state: state) }
                }.buttonStyle(.plain)
            }
        } else {
            SeriesGrid(items, collection: .feeds, identifier: "discovery-feed-grid") { series in
                NavigationLink(value: MangaBakaSeriesRoute(series: series)) {
                    MangaBakaGridCard(series: series).overlay(alignment: .topTrailing) { newMark(series, feed: feed, state: state) }
                }.buttonStyle(.plain)
            }
        }
    }
    @ViewBuilder private func newMark(_ series: MangaBakaSeries, feed: DiscoveryFeed, state: DiscoveryFeedLoader.State?) -> some View {
        if state?.fresh.contains(series.id) == true {
            Text("NEW").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 3).background(feed.accent.color, in: Capsule()).padding(6)
                .accessibilityLabel("New in this feed")
        }
    }

    private func reload(_ feed: DiscoveryFeed) async {
        more = []; page = 1; hasMore = true; moreError = nil
        await loader.load(feed, api: account.api, contentFilter: preferences.mangaBakaContent, refresh: true)
    }
    private func next(_ feed: DiscoveryFeed) async {
        guard !loadingMore, hasMore else { return }
        loadingMore = true; moreError = nil
        defer { loadingMore = false }
        do {
            let response = try await account.api.browse(feed.query.query, page: page + 1, limit: DiscoveryFeedLoader.pageLimit,
                                                        contentFilter: preferences.mangaBakaContent)
            var known = Set(((loader.state(feed.id)?.items ?? []) + more).map(\.id))
            more += response.items.filter { known.insert($0.id).inserted }
            page += 1; hasMore = response.hasNext && !response.items.isEmpty
        } catch is CancellationError {} catch { moreError = error.localizedDescription }
    }
}

/// A feed's own actions, for its menu and for the Home and Explore menus that host it.
struct DiscoveryFeedMenu: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    let feed: DiscoveryFeed
    let edit: () -> Void
    var body: some View {
        NavigationLink(value: DiscoveryFeedRoute(id: feed.id)) { Label("View all", systemImage: "square.grid.2x2") }
        Button("Edit feed", systemImage: "slider.horizontal.3") { edit() }
        Button("Refresh", systemImage: "arrow.clockwise") {
            Task { await DiscoveryFeedLoader.shared.load(feed, api: account.api, contentFilter: preferences.mangaBakaContent, refresh: true) }
        }
        DiscoveryFeedStylePicker(feed: feed)
        NavigationLink(value: DiscoveryFeedManagerRoute()) { Label("All feeds", systemImage: "rectangle.stack") }
    }
}
