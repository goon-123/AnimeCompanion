import SwiftUI
import UIKit
import AnimeCore

/// Shares the same live preference as Home and the inline editing controls.
struct HomeCustomizationView: View {
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    @AppStorage(HomeArtworkSize.storageKey) private var artworkSize = HomeArtworkSize.large.rawValue
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @State private var confirmReset = false
    @State private var pickingFeeds = false
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    /// Widgets and pinned feeds in Home's order, leaving out feeds that were deleted.
    private var slots: [HomeSlot] {
        let feeds = DiscoveryFeeds(saved: savedFeeds)
        return preferences.slots.filter { $0.feedID.map { feeds[$0] != nil } ?? true }
    }

    var body: some View {
        List {
            if UIDevice.current.userInterfaceIdiom == .pad {
                Section {
                    Picker("Artwork size", selection: $artworkSize) {
                        ForEach(HomeArtworkSize.allCases) { size in Text(size.title).tag(size.rawValue) }
                    }.accessibilityIdentifier("home-ipad-artwork-size")
                } header: { Text("iPad appearance") }
                footer: { Text("Large is the default. Changes apply immediately to Home posters, thumbnails, banners and icons. Narrow Split View windows adapt to fit.") }
            }
            Section {
                ForEach(slots) { slot in
                    if let section = slot.section { sectionRow(section) } else if let id = slot.feedID, let feed = DiscoveryFeeds(saved: savedFeeds)[id] { feedRow(feed) }
                }.onMove { offsets, destination in
                    // The list leaves out deleted feeds; map back to the saved order.
                    let shown = slots, all = preferences.slots
                    let from = IndexSet(offsets.compactMap { all.firstIndex(of: shown[$0]) })
                    let to = destination < shown.count ? (all.firstIndex(of: shown[destination]) ?? all.count) : all.count
                    update { $0.moveSlots(fromOffsets: from, toOffset: to) }
                }
            } header: { Text("Your widgets") }
            footer: { Text("Changes save immediately. Drag the handles to reorder widgets and pinned feeds together. Every widget can be hidden, including search and shortcuts. Empty libraries appear when you connect an account or add titles.") }
            Section {
                Button { pickingFeeds = true } label: {
                    HStack {
                        Label("Pin a discovery feed", systemImage: "rectangle.stack.badge.plus")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }.foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("home-add-feeds")
            } footer: { Text("Feeds are your saved Manga Discovery searches. They update as MangaBaka adds series.") }
            Section {
                Button("Show all widgets") { update { $0.setAllVisible(true) } }
                Button("Hide all widgets") { update { $0.setAllVisible(false) } }.accessibilityIdentifier("home-hide-all")
                Button("Restore Home layout") { confirmReset = true }
            }
        }.environment(\.editMode, .constant(.active))
            .navigationTitle("Customize Home").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $pickingFeeds) {
                DiscoveryFeedPinPicker(place: .home).environment(\.editMode, .constant(.inactive))
            }
            .confirmationDialog("Restore the default Home layout?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Restore layout") { saved = HomePreferences().saved }
            } message: { Text("This resets widget order, visibility, preview sizes and quick-access shortcuts, and unpins feeds from Home.") }
    }
    private func feedRow(_ feed: DiscoveryFeed) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { true }, set: { if !$0 { update { $0.unpinFeed(feed.id) } } })) {
                HStack(spacing: 10) {
                    DiscoveryFeedIcon(feed: feed, size: 26)
                    Text(feed.name).font(.subheadline.weight(.semibold))
                }
            }.accessibilityIdentifier("home-visible-feed-" + feed.name)
            DiscoveryFeedChips(feed: feed, limit: 3)
            DiscoveryFeedStylePicker(feed: feed)
        }.padding(.vertical, 4)
    }
    private func sectionRow(_ section: HomeSection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { !preferences.hidden.contains(section) }, set: { shown in
                update { $0.setVisible(section, shown) }
            })) {
                Label(section.title, systemImage: section.symbol).font(.subheadline.weight(.semibold))
            }.accessibilityIdentifier("home-visible-" + section.rawValue)
            Text(section.detail).font(.caption).foregroundStyle(.secondary)
            if section == .featureLinks {
                NavigationLink("Customize the three shortcuts") { HomeShortcutCustomizationView() }
                    .font(.caption).accessibilityIdentifier("home-manage-shortcuts")
            }
            if section.supportsLayout && !preferences.hidden.contains(section) {
                Picker("Widget layout", selection: Binding(get: { preferences.layout(for: section) }, set: { layout in
                    update { $0.setLayout(layout, for: section) }
                })) {
                    ForEach(HomeWidgetLayout.allCases) { layout in Text(layout.title).tag(layout) }
                }.accessibilityIdentifier("home-layout-" + section.rawValue)
            }
            if section.supportsItemLimit && !preferences.hidden.contains(section) {
                Picker("Preview items", selection: Binding(get: { preferences.size(for: section) }, set: { size in
                    update { $0.setSize(size, for: section) }
                })) {
                    ForEach(HomeWidgetSize.allCases) { size in Text("\(size.title) · \(size.itemLimit)").tag(size) }
                }.font(.caption).accessibilityIdentifier("home-size-" + section.rawValue)
            }
        }.padding(.vertical, 4)
    }
    private func update(_ change: (inout HomePreferences) -> Void) { var value = preferences; change(&value); saved = value.saved }
}

struct HomeWidgetPicker: View {
    @Environment(\.homeVisuals) private var visuals
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var creatingFeed = false
    private var feedMatches: [DiscoveryFeed] {
        DiscoveryFeeds(saved: savedFeeds).arranged.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    private var matches: [HomeSection] {
        preferences.order.filter { query.isEmpty || ($0.title + " " + $0.detail).localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        List {
            Section {
                Text("Add a widget, then drag its handle on Home to place it. Everything saves as you go.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(matches) { section in
                HStack(spacing: 14) {
                    Image(systemName: section.symbol).font(visuals.circleIconFont).foregroundStyle(Theme.accent).frame(width: visuals.value(30, 44))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(section.title).font(.subheadline.weight(.semibold))
                        Text(section.detail).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if preferences.hidden.contains(section) {
                        Button {
                            var value = preferences; value.setVisible(section, true); saved = value.saved
                        } label: { Image(systemName: "plus.circle.fill").font(visuals.circleIconFont).frame(minWidth: 44, minHeight: 44) }
                            .buttonStyle(.borderless).accessibilityLabel("Add \(section.title)")
                            .accessibilityIdentifier("home-add-" + section.rawValue)
                    } else {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                            .frame(width: 44).accessibilityLabel("Already on Home")
                    }
                }.padding(.vertical, 6)
            }
            if matches.isEmpty && feedMatches.isEmpty { Text("No widgets match your search.").foregroundStyle(.secondary) }
            Section {
                ForEach(feedMatches) { feed in
                    HStack(spacing: 14) {
                        DiscoveryFeedIcon(feed: feed, size: visuals.value(30, 44))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(feed.name).font(.subheadline.weight(.semibold))
                            DiscoveryFeedChips(feed: feed, limit: 3)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if preferences.feeds.contains(feed.id) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(feed.accent.color)
                                .frame(width: 44).accessibilityLabel("Already on Home")
                        } else {
                            Button {
                                var value = preferences; value.pinFeed(feed.id); saved = value.saved
                            } label: { Image(systemName: "plus.circle.fill").font(visuals.circleIconFont).foregroundStyle(feed.accent.color).frame(minWidth: 44, minHeight: 44) }
                                .buttonStyle(.borderless).accessibilityLabel("Add \(feed.name)")
                                .accessibilityIdentifier("home-add-feed-" + feed.name)
                        }
                    }.padding(.vertical, 6)
                }
                if query.isEmpty {
                    Button { creatingFeed = true } label: { Label("New discovery feed", systemImage: "rectangle.stack.badge.plus") }
                        .frame(minHeight: 44).disabled(DiscoveryFeeds(saved: savedFeeds).isFull).accessibilityIdentifier("home-new-feed")
                }
            } header: { Text("Discovery feeds") } footer: {
                if query.isEmpty { Text("Your saved Manga Discovery searches, kept up to date. Pinned feeds sit among your widgets.") }
            }
        }.searchable(text: $query, prompt: "Find a widget")
            .sheet(isPresented: $creatingFeed) { DiscoveryFeedEditor(query: MangaBakaQuery(), pinHome: true, pinExplore: false) }
            .navigationTitle("Add widgets").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

struct HomeShortcutCustomizationView: View {
    var savedOverride: Binding<String>? = nil
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    private var preferences: HomePreferences { HomePreferences(saved: savedOverride?.wrappedValue ?? saved) }
    private func save(_ value: HomePreferences) {
        if let savedOverride { savedOverride.wrappedValue = value.saved } else { saved = value.saved }
    }
    var body: some View {
        Form {
            Section {
                ForEach(0..<3, id: \.self) { index in
                    Picker("Slot \(index + 1)", selection: Binding<HomeShortcut?>(get: { preferences.shortcuts[index] }, set: { shortcut in
                        var value = preferences; value.setShortcut(shortcut, at: index); save(value)
                    })) {
                        Text("Hidden").tag(Optional<HomeShortcut>.none)
                        ForEach(HomeShortcut.allCases) { item in Label(item.title, systemImage: item.symbol).tag(Optional(item)) }
                    }.accessibilityIdentifier("home-shortcut-slot-\(index)")
                }
            } header: { Text("Quick access") }
            footer: { Text("Replace any section instantly. Choosing a shortcut already in another slot swaps them. Hidden slots stay hidden after relaunch.") }
            Section {
                Button("Restore Calendar, Catch up & News") {
                    var value = preferences
                    for (index, shortcut) in [HomeShortcut.calendar, .catchUp, .news].enumerated() { value.setShortcut(shortcut, at: index) }
                    save(value)
                }
            }
        }.navigationTitle("Customize shortcuts").navigationBarTitleDisplayMode(.inline)
    }
}
