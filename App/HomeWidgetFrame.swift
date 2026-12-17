import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AnimeCore

enum HomeWidgetDrag {
    static let type = UTType(exportedAs: "com.animecompanion.home-widget")
    static func provider(for slot: HomeSlot) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
            completion(Data(slot.id.utf8), nil); return nil
        }
        return provider
    }
}

/// One Home widget or pinned discovery feed, with its edit controls.
struct HomeWidgetFrame<Content: View>: View {
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    let slot: HomeSlot
    @Binding var saved: String
    @Binding var editing: Bool
    @Binding var dragging: HomeSlot?
    @State private var customizingShortcuts = false
    @State private var editingFeed: DiscoveryFeed?
    let content: Content
    init(slot: HomeSlot, saved: Binding<String>, editing: Binding<Bool>, dragging: Binding<HomeSlot?>,
         @ViewBuilder content: () -> Content) {
        self.slot = slot; _saved = saved; _editing = editing; _dragging = dragging; self.content = content()
    }
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    private var feeds: DiscoveryFeeds { DiscoveryFeeds(saved: savedFeeds) }
    private var feed: DiscoveryFeed? { slot.feedID.flatMap { feeds[$0] } }
    private var visible: [HomeSlot] { preferences.visibleSlots(feeds: Set(feeds.items.map(\.id))) }
    private var title: String { slot.section?.title ?? feed?.name ?? "Discovery feed" }
    private var name: String { slot.section?.rawValue ?? ("feed-" + (feed?.name ?? slot.id)) }
    private var hideTitle: String { slot.feedID == nil ? "Hide widget" : "Unpin from Home" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if editing { controls }
            content.environment(\.homeWidgetLayout, slot.section.map(preferences.layout(for:)) ?? .banner).disabled(editing).allowsHitTesting(!editing)
        }.padding(editing ? 12 : 0)
            .overlay {
                if editing {
                    RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .contextMenu {
                if let feed { DiscoveryFeedMenu(feed: feed) { editingFeed = feed }; Divider() }
                Button("Edit Home", systemImage: "slider.horizontal.3") { editing = true }
                shortcutActions
                moveActions
                layoutActions
                sizeActions
                Button(hideTitle, systemImage: slot.feedID == nil ? "minus.circle" : "pin.slash", role: .destructive) { hide() }
            }
            .sheet(isPresented: $customizingShortcuts) {
                AppNavigationStack {
                    HomeShortcutCustomizationView(savedOverride: $saved).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customizingShortcuts = false } } }
                }
            }
            .sheet(item: $editingFeed) { DiscoveryFeedEditor(existing: $0) }
            .onDrop(of: [HomeWidgetDrag.type], delegate: HomeWidgetDropDelegate(target: slot, saved: $saved, dragging: $dragging, enabled: editing))
            // A feed keeps its own "discovery-feed-…" identifier.
            .accessibilityIdentifier(ifPresent: slot.feedID == nil ? "home-widget-" + name : nil)
            .accessibilityAction(named: "Edit Home") { editing = true }
            .accessibilityAction(named: hideTitle) { hide() }
            .accessibilityAction(named: "Move up") { move(by: -1) }
            .accessibilityAction(named: "Move down") { move(by: 1) }
    }
    private var controls: some View {
        HStack(spacing: 8) {
            Button { hide() } label: {
                Image(systemName: "minus.circle.fill").font(visuals.toolbarIconFont).foregroundStyle(.red).frame(width: 44, height: 44)
            }.buttonStyle(.plain).accessibilityLabel(slot.feedID == nil ? "Hide \(title)" : "Unpin \(title)").accessibilityIdentifier("home-hide-" + name)
            if let feed {
                Label(title, systemImage: feed.symbol).font(.caption.weight(.semibold)).foregroundStyle(feed.accent.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(title).font(.caption.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
            }
            Menu {
                if let feed {
                    Button("Edit feed", systemImage: "slider.horizontal.3") { editingFeed = feed }
                    DiscoveryFeedStylePicker(feed: feed)
                }
                shortcutActions; moveActions; layoutActions; sizeActions
            } label: {
                Image(systemName: "ellipsis.circle").font(visuals.toolbarIconFont).frame(width: 44, height: 44)
            }.accessibilityLabel("Options for \(title)").accessibilityIdentifier("home-options-" + name)
            Image(systemName: "line.3.horizontal").font(visuals.toolbarIconFont).foregroundStyle(Theme.accent).frame(width: 44, height: 44)
                .contentShape(Rectangle()).onDrag { dragging = slot; return HomeWidgetDrag.provider(for: slot) }
                .accessibilityLabel("Reorder \(title)").accessibilityHint("Use Move up or Move down actions, or drag to a new position")
                .accessibilityIdentifier("home-drag-" + name)
        }
    }
    @ViewBuilder private var shortcutActions: some View {
        if slot.section == .featureLinks {
            Button("Customize shortcuts", systemImage: "slider.horizontal.3") { customizingShortcuts = true }
        }
    }
    @ViewBuilder private var moveActions: some View {
        let visible = self.visible
        Button("Move to top", systemImage: "arrow.up.to.line") {
            if let first = visible.first { update { $0.move(slot, before: first) } }
        }.disabled(visible.first == slot)
        Button("Move up", systemImage: "arrow.up") { move(by: -1) }.disabled(visible.first == slot)
        Button("Move down", systemImage: "arrow.down") { move(by: 1) }.disabled(visible.last == slot)
        Button("Move to bottom", systemImage: "arrow.down.to.line") {
            if let last = visible.last { update { $0.move(slot, after: last) } }
        }.disabled(visible.last == slot)
    }
    @ViewBuilder private var layoutActions: some View {
        if let section = slot.section, section.supportsLayout {
            Picker("Widget layout", selection: Binding(get: { preferences.layout(for: section) }, set: { layout in update { $0.setLayout(layout, for: section) } })) {
                ForEach(HomeWidgetLayout.allCases) { layout in Text(layout.title).tag(layout) }
            }
        }
    }
    @ViewBuilder private var sizeActions: some View {
        if let section = slot.section, section.supportsItemLimit {
            Menu("Preview items") {
                ForEach(HomeWidgetSize.allCases) { size in
                    Button {
                        update { $0.setSize(size, for: section) }
                    } label: {
                        if preferences.size(for: section) == size { Label("\(size.title) · \(size.itemLimit)", systemImage: "checkmark") }
                        else { Text("\(size.title) · \(size.itemLimit)") }
                    }
                }
            }
        }
    }
    private func hide() {
        switch slot {
        case .section(let section): update { $0.setVisible(section, false) }
        case .feed(let id): update { $0.unpinFeed(id) }
        }
    }
    private func move(by offset: Int) {
        let visible = self.visible
        guard let index = visible.firstIndex(of: slot), visible.indices.contains(index + offset) else { return }
        let target = visible[index + offset]
        update { if offset < 0 { $0.move(slot, before: target) } else { $0.move(slot, after: target) } }
    }
    private func update(_ change: (inout HomePreferences) -> Void) {
        var value = preferences; change(&value)
        withAnimation(AppMotion.content(reduceMotion)) { saved = value.saved }
    }
}

struct HomeWidgetDropDelegate: DropDelegate {
    let target: HomeSlot?
    @Binding var saved: String
    @Binding var dragging: HomeSlot?
    var enabled: Bool
    func validateDrop(info: DropInfo) -> Bool { enabled && dragging != nil && info.hasItemsConforming(to: [HomeWidgetDrag.type]) }
    func dropEntered(info: DropInfo) {
        guard validateDrop(info: info), let source = dragging, let target, source != target else { return }
        var value = HomePreferences(saved: saved)
        guard let from = value.slots.firstIndex(of: source), let to = value.slots.firstIndex(of: target) else { return }
        if from < to { value.move(source, after: target) } else { value.move(source, before: target) }
        withAnimation(AppMotion.content(UIAccessibility.isReduceMotionEnabled)) { saved = value.saved }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { validateDrop(info: info) ? DropProposal(operation: .move) : nil }
    func performDrop(info: DropInfo) -> Bool {
        guard validateDrop(info: info) else { return false }
        dragging = nil; return true
    }
}
