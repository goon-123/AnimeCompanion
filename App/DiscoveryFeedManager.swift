import SwiftUI
import AnimeCore

/// Every saved feed in one place: open, edit, rename, duplicate, reorder,
/// favorite, pin and delete.
struct DiscoveryFeedManagerView: View {
    @EnvironmentObject private var account: MangaBakaStore
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @AppStorage(HomePreferences.storageKey) private var home = ""
    @AppStorage("explore.layout.reading.v1") private var explore = ""
    @State private var editing: DiscoveryFeed?
    @State private var creating = false
    @State private var renaming: DiscoveryFeed?
    @State private var newName = ""
    @State private var deleting: DiscoveryFeed?
    @State private var reordering = false
    private var feeds: DiscoveryFeeds { DiscoveryFeeds(saved: savedFeeds) }

    var body: some View {
        List {
            if feeds.items.isEmpty { emptyState }
            if !feeds.favorites.isEmpty {
                Section("Favorites") {
                    ForEach(feeds.favorites) { row($0) }
                        .onMove { from, to in DiscoveryFeedActions.update { $0.move(favorites: true, fromOffsets: from, toOffset: to) } }
                }
            }
            if !feeds.others.isEmpty {
                Section(feeds.favorites.isEmpty ? "Your feeds" : "More feeds") {
                    ForEach(feeds.others) { row($0) }
                        .onMove { from, to in DiscoveryFeedActions.update { $0.move(favorites: false, fromOffsets: from, toOffset: to) } }
                }
            }
            if !feeds.items.isEmpty {
                Section {
                    Button { creating = true } label: { Label("New feed", systemImage: "plus.circle.fill") }
                        .disabled(feeds.isFull).accessibilityIdentifier("discovery-feeds-new")
                } footer: {
                    Text(feeds.isFull ? "You have \(DiscoveryFeeds.limit) feeds, the most AniNext keeps. Delete one to add another."
                         : "Feeds update themselves as MangaBaka adds series. Pin them to Home or Explore and arrange them with the other widgets.")
                }
            }
        }
        .environment(\.editMode, .constant(reordering ? .active : .inactive))
        .navigationTitle("Discovery feeds").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if feeds.items.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(reordering ? "Done" : "Reorder") { withAnimation { reordering.toggle() } }
                        .accessibilityIdentifier("discovery-feeds-reorder")
                }
            }
        }
        .sheet(item: $editing) { DiscoveryFeedEditor(existing: $0) }
        .sheet(isPresented: $creating) { DiscoveryFeedEditor(query: MangaBakaQuery()) }
        .alert("Rename feed", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                if var feed = renaming {
                    feed.name = newName
                    DiscoveryFeedActions.update { $0.update(feed) }
                }
                renaming = nil
            }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete feed", role: .destructive) { if let deleting { DiscoveryFeedActions.delete(deleting.id) }; deleting = nil }
        } message: { Text("The feed is removed from Home and Explore. Your library isn't changed.") }
        .task { await account.loadTaxonomy() }
        .onAppear { DiscoveryFeedCache().prune(keeping: Set(feeds.items.map(\.id))) }
    }

    private func row(_ feed: DiscoveryFeed) -> some View {
        let pinnedHome = DiscoveryFeedPins.home(feed.id, saved: home)
        let pinnedExplore = DiscoveryFeedPins.explore(feed.id, saved: explore)
        return NavigationLink(value: DiscoveryFeedRoute(id: feed.id)) {
            HStack(spacing: 12) {
                DiscoveryFeedIcon(feed: feed, size: 42)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(feed.name).font(.headline).lineLimit(1)
                        if feed.favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel("Favorite") }
                    }
                    DiscoveryFeedChips(feed: feed, limit: 3)
                    HStack(spacing: 10) {
                        Label(feed.style.title, systemImage: feed.style.symbol)
                        if pinnedHome { Label("Home", systemImage: "house.fill") }
                        if pinnedExplore { Label("Explore", systemImage: "safari.fill") }
                    }.font(.caption2).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
                }
            }.padding(.vertical, 4)
        }
        .accessibilityIdentifier("discovery-feed-row-" + feed.name)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { deleting = feed } label: { Label("Delete", systemImage: "trash") }
            Button { DiscoveryFeedActions.duplicate(feed.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }.tint(.indigo)
        }
        .swipeActions(edge: .leading) {
            Button { DiscoveryFeedActions.update { $0.setFavorite(feed.id, !feed.favorite) } } label: {
                Label(feed.favorite ? "Unfavorite" : "Favorite", systemImage: feed.favorite ? "star.slash" : "star")
            }.tint(.yellow)
        }
        .contextMenu {
            Button("Edit", systemImage: "slider.horizontal.3") { editing = feed }
            Button("Rename", systemImage: "pencil") { newName = feed.name; renaming = feed }
            Button("Duplicate", systemImage: "plus.square.on.square") { DiscoveryFeedActions.duplicate(feed.id) }.disabled(feeds.isFull)
            Button(feed.favorite ? "Remove from favorites" : "Add to favorites", systemImage: feed.favorite ? "star.slash" : "star") {
                DiscoveryFeedActions.update { $0.setFavorite(feed.id, !feed.favorite) }
            }
            Button(pinnedHome ? "Unpin from Home" : "Pin to Home", systemImage: pinnedHome ? "pin.slash" : "house") {
                DiscoveryFeedPins.setHome(feed.id, !pinnedHome)
            }
            Button(pinnedExplore ? "Unpin from Explore" : "Pin to Explore", systemImage: pinnedExplore ? "pin.slash" : "safari") {
                DiscoveryFeedPins.setExplore(feed.id, !pinnedExplore)
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = feed }
        }
    }

    @ViewBuilder private var emptyState: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "rectangle.stack.badge.plus").font(.largeTitle).foregroundStyle(Theme.accent)
                Text("Your own discovery channels").font(.title3.bold())
                Text("Pick genres, tags and a sort in Manga Discovery, then tap Save as feed. The feed keeps finding new series for you.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    NavigationLink(value: MangaBakaBrowseRoute(query: .init())) {
                        Label("Open Discovery", systemImage: "magnifyingglass")
                    }.buttonStyle(.borderedProminent)
                    Button { creating = true } label: { Label("Build one here", systemImage: "slider.horizontal.3") }.buttonStyle(.bordered)
                }
            }.padding(.vertical, 8).accessibilityElement(children: .contain).accessibilityIdentifier("discovery-feeds-empty")
        }
        let examples = DiscoveryFeed.examples(genres: account.catalogGenres, tags: account.catalogTags)
        Section {
            ForEach(examples) { example in
                Button {
                    DiscoveryFeedActions.save(DiscoveryFeed(name: example.name, symbol: example.symbol, accent: example.accent,
                        query: example.query, style: example.style), home: false, explore: true)
                } label: {
                    HStack(spacing: 12) {
                        DiscoveryFeedIcon(feed: example, size: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(example.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            DiscoveryFeedChips(feed: example, limit: 3)
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(example.accent.color)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Add " + example.name)
            }
        } header: { Text("Try one") } footer: { Text("Adds the feed to Manga Explore. You can change everything later.") }
    }
}

/// A row of feed shortcuts for the top of Manga Explore.
struct DiscoveryFeedShortcuts: View {
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    var inset: CGFloat = 20
    var body: some View {
        let feeds = DiscoveryFeeds(saved: savedFeeds).arranged
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(feeds) { feed in
                    NavigationLink(value: DiscoveryFeedRoute(id: feed.id)) {
                        HStack(spacing: 6) {
                            Image(systemName: feed.symbol).font(.caption.weight(.bold)).foregroundStyle(feed.accent.color)
                            Text(feed.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }.padding(.horizontal, 13).frame(minHeight: 40)
                            .background(feed.accent.color.opacity(0.13), in: Capsule())
                            .overlay(Capsule().stroke(feed.accent.color.opacity(0.25)))
                    }.buttonStyle(.plain)
                }
                NavigationLink(value: DiscoveryFeedManagerRoute()) {
                    Label(feeds.isEmpty ? "Create a discovery feed" : "Manage feeds", systemImage: feeds.isEmpty ? "plus" : "rectangle.stack")
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 13).frame(minHeight: 40)
                        .foregroundStyle(.secondary).background(Theme.surface, in: Capsule())
                        .overlay(Capsule().stroke(Theme.border))
                }.buttonStyle(.plain).accessibilityIdentifier("discovery-feeds-manage")
            }.padding(.horizontal, inset)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("discovery-feed-shortcuts")
    }
}

/// Where a feed picker pins to.
enum DiscoveryFeedPlace { case home, explore }

/// Pin saved feeds to Home or Explore from their customization screens.
struct DiscoveryFeedPinPicker: View {
    let place: DiscoveryFeedPlace
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @AppStorage(HomePreferences.storageKey) private var home = ""
    @AppStorage("explore.layout.reading.v1") private var explore = ""
    @State private var creating = false
    private func pinned(_ id: UUID) -> Bool {
        place == .home ? DiscoveryFeedPins.home(id, saved: home) : DiscoveryFeedPins.explore(id, saved: explore)
    }
    private func setPinned(_ id: UUID, _ value: Bool) {
        if place == .home { DiscoveryFeedPins.setHome(id, value) } else { DiscoveryFeedPins.setExplore(id, value) }
    }
    var body: some View {
        let feeds = DiscoveryFeeds(saved: savedFeeds)
        List {
            if feeds.items.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No feeds yet").font(.headline)
                        Text("Save a Manga Discovery search as a feed, or build one here. It keeps finding new series for you.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                }
            } else {
                Section {
                    ForEach(feeds.arranged) { feed in
                        Toggle(isOn: Binding(get: { pinned(feed.id) }, set: { setPinned(feed.id, $0) })) {
                            HStack(spacing: 12) {
                                DiscoveryFeedIcon(feed: feed, size: 34)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(feed.name).font(.subheadline.weight(.semibold))
                                    DiscoveryFeedChips(feed: feed, limit: 3)
                                }
                            }
                        }.tint(feed.accent.color).accessibilityIdentifier("feed-pin-" + feed.name)
                    }
                } footer: {
                    Text(place == .home ? "Pinned feeds appear on Home. Drag them among your widgets in Customize Home."
                         : "Pinned feeds appear in Manga Explore and the mixed Explore layouts.")
                }
            }
            Section {
                Button { creating = true } label: { Label("New feed", systemImage: "plus.circle.fill") }
                    .disabled(feeds.isFull).accessibilityIdentifier("feed-pin-new")
            }
        }
        .navigationTitle("Discovery feeds").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $creating) { DiscoveryFeedEditor(query: MangaBakaQuery(), pinHome: place == .home, pinExplore: place == .explore) }
    }
}

/// Change a feed's display style in place.
struct DiscoveryFeedStylePicker: View {
    let feed: DiscoveryFeed
    var body: some View {
        Picker("Display", selection: Binding(get: { feed.style }, set: { style in
            DiscoveryFeedActions.update { feeds in
                guard var value = feeds[feed.id] else { return }
                value.style = style; feeds.update(value)
            }
        })) {
            ForEach(DiscoveryFeedStyle.allCases, id: \.self) { style in Label(style.title, systemImage: style.symbol).tag(style) }
        }.accessibilityIdentifier("feed-style-" + feed.name)
    }
}
