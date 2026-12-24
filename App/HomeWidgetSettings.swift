import SwiftUI
import UIKit
import AnimeCore

/// Everything one widget offers: how it looks, how much it shows, and what
/// only it can do. Home, the gallery and Explore all use these rows.
struct HomeWidgetOptions: View {
    let slot: HomeSlot
    @Binding var saved: String
    /// Explore rows are always one per line.
    var offersWidth = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @AppStorage(HomeReadingWidget.sourceKey) private var showsSource = true
    @AppStorage(HomeCommunityWidget.filterKey) private var community = CommunityFilter.season.rawValue
    @State private var editor: DiscoveryFeedEditorRequest?
    private var preferences: HomePreferences { HomePreferences(saved: saved) }

    var body: some View {
        let preferences = self.preferences
        Group {
            if let section = slot.section { rows(section, preferences) }
            else if let id = slot.feedID, let feed = DiscoveryFeeds(saved: savedFeeds)[id] {
                Section("Layout") { DiscoveryFeedStylePicker(feed: feed) }
                Section {
                    Button("Edit feed", systemImage: "slider.horizontal.3") { editor = .edit(feed) }
                } footer: { Text("Change its name, icon, color, filters and sorting.") }
            }
            if offersWidth && UIDevice.current.userInterfaceIdiom == .pad {
                Section {
                    Picker("Width", selection: Binding(get: { preferences.width(for: slot) }, set: { value in update { $0.setWidth(value, for: slot) } })) {
                        ForEach(HomeWidgetWidth.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("home-width-" + slot.id)
                } header: { Text("Width on iPad") }
                footer: { Text("Two half-width widgets next to each other in your order share a line. Automatic lets smaller widgets do that by themselves.") }
            }
        }.discoveryFeedEditor($editor)
    }
    @ViewBuilder private func rows(_ section: HomeSection, _ preferences: HomePreferences) -> some View {
        if !section.styles.isEmpty {
            Section("Style") {
                HomeStyleChooser(section: section, layout: preferences.layout(for: section),
                                 style: Binding(get: { preferences.style(for: section) }, set: { value in update { $0.setStyle(value, for: section) } }))
            }
        }
        if section.supportsLayout || section.supportsItemLimit {
            Section {
                if section.supportsLayout {
                    Picker("Size", selection: Binding(get: { preferences.layout(for: section) }, set: { value in update { $0.setLayout(value, for: section) } })) {
                        ForEach(HomeWidgetLayout.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("home-layout-" + section.rawValue)
                }
                if section.supportsItemLimit {
                    let count = preferences.count(for: section)
                    Stepper(value: Binding(get: { count }, set: { value in update { $0.setCount(value, for: section) } }), in: section.countRange) {
                        HStack { Text("Show up to"); Spacer(); Text(count, format: .number).monospacedDigit().foregroundStyle(.secondary) }
                    }.accessibilityIdentifier("home-count-" + section.rawValue)
                }
            } header: { Text("Size") }
        }
        switch section {
        case .featureLinks:
            Section {
                Toggle("Show names", isOn: Binding(get: { preferences.shortcutLabels }, set: { value in update { $0.shortcutLabels = value } }))
                    .accessibilityIdentifier("home-shortcut-labels")
                PageLink("Choose and arrange shortcuts") { HomeShortcutCustomizationView(saved: $saved) }.accessibilityIdentifier("home-manage-shortcuts")
            } header: { Text("Shortcuts") }
        case .reading:
            Section { Toggle("Show the source", isOn: $showsSource).accessibilityIdentifier("home-reading-shows-source") }
        case .community:
            Section {
                Picker("Discussions", selection: $community) { ForEach(CommunityFilter.feedCases) { Text($0.title).tag($0.rawValue) } }
            } footer: { Text("Titles that could spoil an episode you haven't watched stay hidden.") }
        case .weekly:
            Section { Text("Day by day lists what airs on the day you tap. Classic shows a cover for each of the seven days.").foregroundStyle(.secondary) }
        default: EmptyView()
        }
    }
    private func update(_ change: (inout HomePreferences) -> Void) {
        var value = preferences; change(&value)
        withAnimation(AppMotion.content(reduceMotion)) { saved = value.saved }
    }
}

/// The styles as small drawings of the widget itself.
private struct HomeStyleChooser: View {
    let section: HomeSection
    let layout: HomeWidgetLayout
    @Binding var style: HomeWidgetStyle
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(section.styles) { option in
                    let selected = option == style
                    Button { style = option } label: {
                        VStack(spacing: 7) {
                            HomeWidgetMiniature(section: section, style: option, layout: layout).frame(width: 128, height: 84)
                                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(selected ? Theme.accent : Theme.border, lineWidth: selected ? 2.5 : 1) }
                            Label(section.title(of: option), systemImage: selected ? "checkmark.circle.fill" : section.symbol(of: option)).font(.caption.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? Theme.accent : Color.secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(section.title(of: option)).accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("home-style-" + option.rawValue)
                }
            }.padding(.vertical, 6).padding(.horizontal, 2)
        }
    }
}

/// The widget itself with its current choices, not a picture of it.
struct HomeWidgetLivePreview: View {
    let slot: HomeSlot
    let saved: String
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    var body: some View {
        Group {
            if let section = slot.section { HomeWidgetContent(section: section, saved: .constant(saved), editing: true) }
            else if let id = slot.feedID, let feed = DiscoveryFeeds(saved: savedFeeds)[id] { DiscoveryFeedSection(feed: feed, inset: 0, hostMenu: true) }
        }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .topLeading)
            .environment(\.homeVisuals, HomeVisualMetrics(availableWidth: width)).environment(\.homeShelfInset, 0)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .allowsHitTesting(false)
            .frame(maxHeight: 300, alignment: .top).clipped()
            .animation(AppMotion.content(reduceMotion), value: saved)
            .accessibilityElement(children: .ignore).accessibilityLabel("Preview").accessibilityIdentifier("home-widget-preview")
    }
}

/// One widget's page, opened from its gear, or from Edit widget on a long press.
struct HomeWidgetSettingsView: View {
    let slot: HomeSlot
    @AppStorage(HomePreferences.storageKey) private var saved = ""
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @Environment(\.dismiss) private var dismiss
    private var title: String { slot.section?.title ?? slot.feedID.flatMap { DiscoveryFeeds(saved: savedFeeds)[$0]?.name } ?? "Widget" }
    var body: some View {
        Form {
            Section { HomeWidgetLivePreview(slot: slot, saved: saved).listRowBackground(Theme.background) }
            HomeWidgetOptions(slot: slot, saved: $saved)
            Section {
                if slot.section != nil {
                    Button("Restore this widget's defaults", systemImage: "arrow.counterclockwise") { update { $0.reset(slot) } }
                        .accessibilityIdentifier("home-widget-reset")
                }
                Button(slot.feedID == nil ? "Remove from Home" : "Unpin from Home", systemImage: "minus.circle", role: .destructive) {
                    update { value in
                        if let section = slot.section { value.setVisible(section, false) } else if let id = slot.feedID { value.unpinFeed(id) }
                    }
                    dismiss()
                }.accessibilityIdentifier("home-widget-remove")
            } footer: { Text("Changes save as you make them.") }
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline).accessibilityIdentifier("home-widget-settings")
    }
    private func update(_ change: (inout HomePreferences) -> Void) { var value = HomePreferences(saved: saved); change(&value); saved = value.saved }
}

/// Which destinations Quick access holds, and in what order.
struct HomeShortcutCustomizationView: View {
    /// Home's layout, or an Explore page's own copy. A plain `@Binding`: SwiftUI
    /// doesn't refresh one held in an optional, so changes saved but didn't show.
    @Binding var saved: String
    /// Redraws the page when the binding is computed, as Explore's is.
    @State private var changes = 0
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    private func update(_ change: (inout HomePreferences) -> Void) {
        var value = preferences; change(&value); saved = value.saved
        changes += 1
    }
    var body: some View {
        let _ = changes
        let preferences = self.preferences
        let chosen = preferences.shortcuts, others = HomeShortcut.allCases.filter { !chosen.contains($0) }
        List {
            Section {
                ForEach(chosen) { item in row(item) }
                    .onMove { from, to in update { $0.moveShortcuts(fromOffsets: from, toOffset: to) } }
                    .onDelete { offsets in update { value in for item in offsets.map({ chosen[$0] }) { value.setShortcut(item, false) } } }
                if chosen.isEmpty { Text("No shortcuts yet.").foregroundStyle(.secondary) }
            } header: { Text("In Quick access") } footer: { Text("Drag to arrange. Up to \(HomeShortcut.limit) shortcuts.") }
            if !others.isEmpty {
                Section("More shortcuts") {
                    ForEach(others) { item in
                        Button { update { $0.setShortcut(item, true) } } label: {
                            HStack { row(item); Spacer(); Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.green) }.contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(chosen.count >= HomeShortcut.limit)
                            .accessibilityLabel("Add " + item.title).accessibilityIdentifier("home-shortcut-add-" + item.rawValue)
                    }
                }
            }
            Section {
                Toggle("Show names", isOn: Binding(get: { preferences.shortcutLabels }, set: { value in update { $0.shortcutLabels = value } }))
                Button("Restore default shortcuts") { update { $0.setShortcuts(HomeShortcut.defaults) } }.accessibilityIdentifier("home-shortcut-restore")
            }
        }.environment(\.editMode, .constant(.active)).navigationTitle("Shortcuts").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ item: HomeShortcut) -> some View {
        HStack(spacing: 12) {
            HomeShortcutIcon(shortcut: item, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.subheadline.weight(.semibold))
                Text(item.detail).font(.caption).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine).accessibilityIdentifier("home-shortcut-" + item.rawValue)
    }
}
