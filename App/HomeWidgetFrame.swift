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
    let editing: Bool
    @Binding var dragging: HomeSlot?
    let edit: () -> Void
    let configure: () -> Void
    @State private var editor: DiscoveryFeedEditorRequest?
    let content: Content
    init(slot: HomeSlot, saved: Binding<String>, editing: Bool, dragging: Binding<HomeSlot?>, edit: @escaping () -> Void, configure: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.slot = slot; _saved = saved; self.editing = editing; _dragging = dragging; self.edit = edit; self.configure = configure; self.content = content()
    }
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    private var feeds: DiscoveryFeeds { DiscoveryFeeds(saved: savedFeeds) }
    private var feed: DiscoveryFeed? { slot.feedID.flatMap { feeds[$0] } }
    private var visible: [HomeSlot] { preferences.visibleSlots(feeds: Set(feeds.items.map(\.id))) }
    private var title: String { slot.section?.title ?? feed?.name ?? "Discovery feed" }
    private var name: String { slot.section?.rawValue ?? ("feed-" + (feed?.name ?? slot.id)) }
    private var hideTitle: String { slot.feedID == nil ? "Remove widget" : "Unpin from Home" }

    var body: some View {
        VStack(alignment: .leading, spacing: editing ? 8 : 0) {
            if editing { controls }
            content.disabled(editing).allowsHitTesting(!editing).fixedSize(horizontal: false, vertical: editing)
                // A look at the widget is enough to arrange it; the page stays short.
                .frame(maxHeight: editing ? Self.previewHeight : nil, alignment: .top)
                // A plain rectangle clip, which costs nothing while scrolling. Outside
                // editing it leaves room for shadows and shelves that reach the edge.
                .clipShape(Rectangle().inset(by: editing ? 0 : -80))
                .overlay(alignment: .bottom) {
                    if editing {
                        LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .bottom).frame(height: 36).allowsHitTesting(false)
                    }
                }
        }.padding(editing ? 10 : 0)
            .background {
                if editing {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.background)
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                }
            }
            .overlay {
                if editing {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(dragging == slot ? Theme.accent : Theme.accent.opacity(0.3), lineWidth: dragging == slot ? 2 : 1).allowsHitTesting(false)
                }
            }
            .scaleEffect(editing && dragging == slot ? 0.97 : 1)
            .contentShape(Rectangle())
            .contextMenu {
                if let feed { DiscoveryFeedMenu(feed: feed) { editor = .edit(feed) }; Divider() }
                Button("Edit widget", systemImage: "slider.horizontal.3") { configure() }
                layoutMenu
                Menu("Move widget", systemImage: "arrow.up.arrow.down") { moveActions }
                Button("Edit Home", systemImage: "square.grid.2x2") { edit() }
                Button(hideTitle, systemImage: slot.feedID == nil ? "minus.circle" : "pin.slash", role: .destructive) { hide() }
            }
            .discoveryFeedEditor($editor)
            .onDrop(of: [HomeWidgetDrag.type], delegate: HomeWidgetDropDelegate(target: slot, saved: $saved, dragging: $dragging, enabled: editing))
            // Widgets keep their own controls' names; a feed keeps "discovery-feed-…".
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(ifPresent: slot.feedID == nil ? "home-widget-" + name : nil)
            .accessibilityAction(named: "Edit widget") { configure() }
            .accessibilityAction(named: "Edit Home") { edit() }
            .accessibilityAction(named: hideTitle) { hide() }
            .accessibilityAction(named: "Move up") { move(by: -1) }
            .accessibilityAction(named: "Move down") { move(by: 1) }
    }
    private static var previewHeight: CGFloat { 150 }
    private var controls: some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) {
                Button { hide() } label: {
                    Image(systemName: "minus.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .red).frame(width: 40, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(slot.feedID == nil ? "Hide \(title)" : "Unpin \(title)").accessibilityIdentifier("home-hide-" + name)
                Label(title, systemImage: slot.section?.symbol ?? feed?.symbol ?? "rectangle").font(.subheadline.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(feed?.accent.color ?? Color.primary).frame(maxWidth: .infinity, alignment: .leading)
                Button { configure() } label: {
                    Image(systemName: "gearshape.fill").foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Settings for \(title)").accessibilityIdentifier("home-configure-" + name)
                Menu {
                    if let feed { Button("Edit feed", systemImage: "slider.horizontal.3") { editor = .edit(feed) } }
                    layoutMenu
                    moveActions
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 40, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Options for \(title)").accessibilityIdentifier("home-options-" + name)
                Image(systemName: "line.3.horizontal").font(.title3).foregroundStyle(Theme.accent).frame(width: 44, height: 44)
                    .contentShape(Rectangle()).onDrag { dragging = slot; return HomeWidgetDrag.provider(for: slot) }
                    .accessibilityLabel("Reorder \(title)").accessibilityHint("Use Move up or Move down actions, or drag to a new position")
                    .accessibilityIdentifier("home-drag-" + name)
            }.buttonStyle(.plain)
            if let section = slot.section, section.supportsLayout {
                Picker("Size", selection: Binding(get: { preferences.layout(for: section) }, set: { value in update { $0.setLayout(value, for: section) } })) {
                    ForEach(HomeWidgetLayout.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).accessibilityLabel("Size of \(title)").accessibilityIdentifier("home-edit-size-" + name)
            }
        }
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
