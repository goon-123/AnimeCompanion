import SwiftUI
import AnimeCore

/// One Home widget or pinned discovery feed. Touching and holding it changes
/// its look, moves it or takes it off Home.
struct HomeWidgetFrame<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    let slot: HomeSlot
    @Binding var saved: String
    /// Opens Edit Home.
    let edit: () -> Void
    /// Opens this widget's own choices.
    let configure: () -> Void
    @State private var editor: DiscoveryFeedEditorRequest?
    let content: Content
    init(slot: HomeSlot, saved: Binding<String>, edit: @escaping () -> Void, configure: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.slot = slot; _saved = saved; self.edit = edit; self.configure = configure; self.content = content()
    }
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    private var feeds: DiscoveryFeeds { DiscoveryFeeds(saved: savedFeeds) }
    private var feed: DiscoveryFeed? { slot.feedID.flatMap { feeds[$0] } }
    private var feedIDs: Set<UUID> { Set(feeds.items.map(\.id)) }
    private var hideTitle: String { slot.feedID == nil ? "Remove widget" : "Unpin from Home" }

    var body: some View {
        content.frame(maxWidth: .infinity, alignment: .topLeading).contentShape(Rectangle())
            .contextMenu {
                if let feed { DiscoveryFeedMenu(feed: feed) { editor = .edit(feed) }; Divider() }
                Button("Edit widget", systemImage: "slider.horizontal.3") { configure() }
                layoutMenu
                Menu("Move widget", systemImage: "arrow.up.arrow.down") { moveActions }
                Button("Edit Home", systemImage: "square.grid.2x2") { edit() }
                Button(hideTitle, systemImage: slot.feedID == nil ? "minus.circle" : "pin.slash", role: .destructive) { hide() }
            }
            .discoveryFeedEditor($editor)
            // Widgets keep their own controls' names; a feed keeps "discovery-feed-…".
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(ifPresent: slot.section.map { "home-widget-" + $0.rawValue })
            .accessibilityAction(named: "Edit widget") { configure() }
            .accessibilityAction(named: "Edit Home") { edit() }
            .accessibilityAction(named: hideTitle) { hide() }
            .accessibilityAction(named: "Move up") { move(by: -1) }
            .accessibilityAction(named: "Move down") { move(by: 1) }
    }
    /// Style and size without leaving the page.
    @ViewBuilder private var layoutMenu: some View {
        if let feed { DiscoveryFeedStylePicker(feed: feed) }
        else if let section = slot.section, section.supportsLayout || !section.styles.isEmpty {
            Menu("Change layout", systemImage: "rectangle.3.group") {
                if !section.styles.isEmpty {
                    Picker("Style", selection: Binding(get: { preferences.style(for: section) }, set: { value in update { $0.setStyle(value, for: section) } })) {
                        ForEach(section.styles) { Label(section.title(of: $0), systemImage: section.symbol(of: $0)).tag($0) }
                    }
                }
                if section.supportsLayout {
                    Picker("Size", selection: Binding(get: { preferences.layout(for: section) }, set: { value in update { $0.setLayout(value, for: section) } })) {
                        ForEach(HomeWidgetLayout.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
        }
    }
    @ViewBuilder private var moveActions: some View {
        let page = preferences.pageSlots(feeds: feedIDs)
        Button("Move to top", systemImage: "arrow.up.to.line") { move(to: 0) }.disabled(page.first == slot)
        Button("Move up", systemImage: "arrow.up") { move(by: -1) }.disabled(page.first == slot)
        Button("Move down", systemImage: "arrow.down") { move(by: 1) }.disabled(page.last == slot)
        Button("Move to bottom", systemImage: "arrow.down.to.line") { move(to: page.count - 1) }.disabled(page.last == slot)
    }
    private func hide() {
        switch slot {
        case .section(let section): update { $0.setVisible(section, false) }
        case .feed(let id): update { $0.unpinFeed(id) }
        }
    }
    private func move(by offset: Int) {
        guard let index = preferences.pageSlots(feeds: feedIDs).firstIndex(of: slot) else { return }
        move(to: index + offset)
    }
    private func move(to index: Int) {
        let ids = feedIDs, page = preferences.pageSlots(feeds: ids)
        guard let from = page.firstIndex(of: slot), page.indices.contains(index), from != index else { return }
        update { $0.movePage(feeds: ids, fromOffsets: IndexSet(integer: from), toOffset: index > from ? index + 1 : index) }
    }
    private func update(_ change: (inout HomePreferences) -> Void) {
        var value = preferences; change(&value)
        withAnimation(AppMotion.content(reduceMotion)) { saved = value.saved }
    }
}
