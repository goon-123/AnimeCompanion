import SwiftUI
import UIKit
import AnimeCore

/// Shares the same live preference as Home and the inline editing controls.
struct HomeCustomizationView: View {
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    @AppStorage(HomeArtworkSize.storageKey) private var artworkSize = HomeArtworkSize.large.rawValue
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @State private var confirmReset = false
    @AppStorage(HomeColumns.storageKey) private var columns = HomeColumns.automatic.rawValue
    @AppStorage(HomeHeaderBackdrop.storageKey) private var headerColor = true
    @State private var pickingFeeds = false
    @Environment(\.stackNavigator) private var navigator
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    /// Widgets and pinned feeds in Home's order, leaving out feeds that were deleted.
    private var slots: [HomeSlot] {
        let feeds = DiscoveryFeeds(saved: savedFeeds)
        return preferences.slots.filter { $0.feedID.map { feeds[$0] != nil } ?? true }
    }

    var body: some View {
        List {
            Section {
                pageButton("Add widgets", "plus.square.on.square", "home-gallery-open") { navigator?.open { HomeWidgetGallery() } }
                pageButton("Pin a discovery feed", "rectangle.stack.badge.plus", "home-add-feeds") { pickingFeeds = true }
            } footer: { Text("The gallery shows every widget with its styles and sizes. Feeds are your saved Manga Discovery searches.") }
            Section {
                Toggle("Header color from artwork", isOn: $headerColor).settingsAnchor(.homeHeader).accessibilityIdentifier("home-header-color")
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Picker("Columns", selection: $columns) { ForEach(HomeColumns.allCases) { Text($0.title).tag($0.rawValue) } }
                        .settingsAnchor(.homeColumns).accessibilityIdentifier("home-columns")
                    Picker("Artwork size", selection: $artworkSize) {
                        ForEach(HomeArtworkSize.allCases) { size in Text(size.title).tag(size.rawValue) }
                    }.accessibilityIdentifier("home-ipad-artwork-size")
                }
            } header: { Text("Appearance") }
            footer: { Text(UIDevice.current.userInterfaceIdiom == .pad ? "Side by side pairs smaller widgets when the window is wide enough. Narrow Split View windows always use one column." : "Tints the top of Home with the series you last watched or read.") }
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
            footer: { Text("Drag the handles to reorder widgets and pinned feeds together. The gear holds each widget’s style, size and number of titles. Changes save immediately.") }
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
            } message: { Text("This resets the order, visibility, sizes and styles of every widget and your shortcuts, and unpins feeds from Home.") }
    }
    private func pageButton(_ title: String, _ symbol: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }.foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
    }
    private func feedRow(_ feed: DiscoveryFeed) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { true }, set: { if !$0 { update { $0.unpinFeed(feed.id) } } })) {
                HStack(spacing: 10) {
                    DiscoveryFeedIcon(feed: feed, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(feed.name).font(.subheadline.weight(.semibold))
                        Text(feed.style.title).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.accessibilityIdentifier("home-visible-feed-" + feed.name)
            settingsButton(.feed(feed.id), title: feed.name)
        }.padding(.vertical, 2)
    }
    private func sectionRow(_ section: HomeSection) -> some View {
        let shown = !preferences.hidden.contains(section)
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { shown }, set: { value in update { $0.setVisible(section, value) } })) {
                HStack(spacing: 10) {
                    Image(systemName: section.symbol).foregroundStyle(shown ? Theme.accent : Color.secondary).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title).font(.subheadline.weight(.semibold))
                        Text(shown ? summary(section) : section.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }.accessibilityIdentifier("home-visible-" + section.rawValue)
            if shown { settingsButton(.section(section), title: section.title) }
        }.padding(.vertical, 2)
    }
    /// "Carousel · Medium · up to 6", or what the widget is when it has no choices.
    private func summary(_ section: HomeSection) -> String {
        let parts = [section.styles.isEmpty ? nil : section.title(of: preferences.style(for: section)), section.supportsLayout ? preferences.layout(for: section).title : nil,
                     section.supportsItemLimit ? "up to \(preferences.count(for: section))" : nil].compactMap { $0 }
        return parts.isEmpty ? section.detail : parts.joined(separator: " · ")
    }
    // List edit mode disables links, so the page opens from a button.
    private func settingsButton(_ slot: HomeSlot, title: String) -> some View {
        Button { navigator?.open { HomeWidgetSettingsView(slot: slot) } } label: { Image(systemName: "gearshape").foregroundStyle(Theme.accent).frame(width: 36, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.borderless).accessibilityLabel("Settings for " + title).accessibilityIdentifier("home-settings-" + slot.id)
    }
    private func update(_ change: (inout HomePreferences) -> Void) { var value = preferences; change(&value); saved = value.saved }
}
