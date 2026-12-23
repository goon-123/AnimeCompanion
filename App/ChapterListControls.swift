import SwiftUI
import AnimeCore

/// The coordinate space a scroll view names so `StickyListHeader` can follow it.
enum StickyListSpace { static let name = "sticky-list-scroll" }

/// Keeps a list's toolbar in view while the list scrolls under it. The scroll view
/// (or a parent that starts where the visible area starts) names its coordinate
/// space `StickyListSpace.name`.
struct StickyListHeader<Header: View, Content: View>: View {
    var topInset: CGFloat = 0
    @ViewBuilder let header: (_ stuck: Bool) -> Header
    @ViewBuilder let content: () -> Content
    @State private var headerHeight: CGFloat = 0

    var body: some View {
        content()
            .padding(.top, headerHeight)
            .overlay(alignment: .top) {
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .named(StickyListSpace.name))
                    // How far the list's top has gone under the visible top, held
                    // back at the list's end so the bar leaves with the last row.
                    let shift = min(max(0, topInset - frame.minY), max(0, frame.height - headerHeight))
                    header(shift > 0.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: proxy.size.width)
                        .background(GeometryReader { bar in
                            Color.clear.preference(key: StickyHeaderHeightKey.self, value: bar.size.height)
                        })
                        .offset(y: shift)
                }
            }
            .onPreferenceChange(StickyHeaderHeightKey.self) { headerHeight = $0 }
    }
}

extension View {
    /// Names the space `StickyListHeader` measures against: this view's frame, which
    /// starts below the navigation bar even when the scroll view inside runs under it.
    func stickyListSpace() -> some View { ZStack { self }.coordinateSpace(.named(StickyListSpace.name)) }
}

private struct StickyHeaderHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The compact bar above a chapter or episode list: counts on the left, then
/// search, the sort direction and filters.
struct ChapterListToolbar: View {
    var noun = ("chapter", "chapters")
    let total: Int
    var groups = 0
    /// How many rows are shown, when a filter or search narrows the list.
    var matching: Int?
    /// The sort in use, for the arrow's spoken label. Nil for a plain newest/oldest list.
    var sort: ChapterSortKey?
    let descending: Bool
    var filterCount = 0
    let searching: Bool
    var stuck = false
    var accent: Color = MangaStyle.accent
    /// Shown on the second line when known: unread chapters, when the newest
    /// arrived, and the group every chapter is from.
    var unread: Int?
    var updated: Date?
    var onlyGroup: String?
    /// Bulk actions, behind a fourth button.
    var menu: AnyView?
    let toggleSearch: () -> Void
    let flip: () -> Void
    let openFilters: () -> Void

    private var directionLabel: String {
        sort?.label(descending: descending) ?? (descending ? "Newest first" : "Oldest first")
    }

    private var countText: String { "\(total.formatted()) \(total == 1 ? noun.0 : noun.1)" }
    private var facts: [String] {
        var parts: [String] = []
        if let unread { parts.append(unread == 0 ? "All read" : "\(unread.formatted()) unread") }
        if groups > 1 { parts.append("\(groups) groups") }
        if let updated { parts.append("Updated " + updated.formatted(.relative(presentation: .named))) }
        if let onlyGroup { parts.append(onlyGroup) }
        if parts.isEmpty, matching == nil, let sort { parts.append(sort.title) }
        return parts
    }

    var body: some View {
        HStack(spacing: menu == nil ? 10 : 2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(countText)
                    .font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1)
                    .contentTransition(.numericText())
                (Text(matching.map { "\($0.formatted()) shown" } ?? "").foregroundStyle(accent)
                    + Text((matching != nil && !facts.isEmpty ? " · " : "") + facts.joined(separator: " · ")).foregroundStyle(.secondary))
                    .font(.caption).lineLimit(1).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(([countText] + (matching.map { ["\($0.formatted()) shown"] } ?? []) + facts).joined(separator: ", "))
            .accessibilityIdentifier("chapter-toolbar-counts")
            control(searching ? "xmark" : "magnifyingglass", active: searching,
                    label: searching ? "Close search" : "Search \(noun.1)", id: "chapter-search-button", action: toggleSearch)
            Button(action: flip) {
                Image(systemName: descending ? "arrow.down" : "arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace.downUp))
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().stroke(Theme.border))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(accent)
                .accessibilityLabel("Reverse order")
                .accessibilityValue(directionLabel)
                .accessibilityHint("Flips the list without changing how it's sorted")
                .accessibilityIdentifier("chapter-sort-direction")
                .sensoryFeedback(.selection, trigger: descending)
            Button(action: openFilters) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(filterCount > 0 ? accent.opacity(0.16) : Theme.surface, in: Circle())
                    .overlay(Circle().stroke(filterCount > 0 ? accent.opacity(0.45) : Theme.border))
                    .overlay(alignment: .topTrailing) {
                        if filterCount > 0 {
                            Circle().fill(accent).frame(width: 9, height: 9)
                                .overlay(Circle().stroke(Theme.background, lineWidth: 2)).offset(x: 1, y: -1)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(filterCount > 0 ? accent : .primary)
                .accessibilityLabel("Sort and filter")
                .accessibilityValue(filterCount > 0 ? "\(filterCount) \(filterCount == 1 ? "filter" : "filters") on" : "No filters")
                .accessibilityIdentifier("chapter-filter-button")
            if let menu {
                Menu { menu } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40).background(Theme.surface, in: Circle()).overlay(Circle().stroke(Theme.border))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.primary)
                    .accessibilityLabel("Chapter actions").accessibilityIdentifier("manga-chapter-actions")
            }
        }
        .padding(.vertical, 6)
        .modifier(StuckBarBackground(stuck: stuck))
        .animation(.snappy(duration: 0.2), value: filterCount)
        .animation(.snappy(duration: 0.2), value: matching)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chapter-toolbar")
    }

    private func control(_ symbol: String, active: Bool, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 40, height: 40)
                .background(active ? accent.opacity(0.16) : Theme.surface, in: Circle())
                .overlay(Circle().stroke(active ? accent.opacity(0.45) : Theme.border))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(active ? accent : .primary)
            .accessibilityLabel(label).accessibilityIdentifier(id)
    }
}

/// Sorting and filtering for one series' chapters. Every change applies at once.
struct ChapterListOptionsSheet: View {
    enum Tab: String, CaseIterable, Identifiable { case filter = "Filter", sort = "Sort"; var id: String { rawValue } }
    @Environment(\.dismiss) private var dismiss
    @Binding var options: ChapterListOptions
    let groups: [ChapterGroupCount]
    let defaults: ChapterListOptions
    let hasOwnSettings: Bool
    /// Back to the defaults for this series.
    let reset: () -> Void
    let saveAsDefault: () -> Void
    let applyEverywhere: () -> Void
    var accent: Color = MangaStyle.accent
    @State private var tab: Tab = .filter
    @State private var confirmEverywhere = false
    @State private var saved = 0

    var body: some View {
        AppNavigationStack {
            List {
                Section {
                    Picker("Options", selection: $tab) {
                        ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                        .accessibilityIdentifier("chapter-options-tab")
                }
                switch tab {
                case .filter: filterTab
                case .sort: sortTab
                }
                defaultsSection
            }
            .environment(\.editMode, .constant(tab == .filter && options.groupMode == .priority && groups.count > 1 ? .active : .inactive))
            .navigationTitle("Chapters").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if options != defaults || hasOwnSettings {
                        Button("Reset") { withAnimation { reset() } }.accessibilityIdentifier("chapter-options-reset")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
            .confirmationDialog("Use these settings for every series?", isPresented: $confirmEverywhere, titleVisibility: .visible) {
                Button("Apply to all series") { applyEverywhere(); saved += 1 }
            } message: {
                Text("Sorting and read, bookmark and download filters change for every series. Each series keeps its own scanlation group choices.")
            }
            .sensoryFeedback(.selection, trigger: options)
            .sensoryFeedback(.success, trigger: saved)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .tint(accent)
    }

    // MARK: Filter

    @ViewBuilder private var filterTab: some View {
        Section("Read status") {
            Picker("Read status", selection: $options.read) {
                ForEach(ChapterReadFilter.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).accessibilityIdentifier("chapter-filter-read")
        }
        Section {
            triState("Bookmarked", systemImage: "bookmark", value: $options.bookmarked, id: "chapter-filter-bookmarked")
            triState("Downloaded", systemImage: "arrow.down.circle", value: $options.downloaded, id: "chapter-filter-downloaded")
                .disabled(options.downloaded == .any)
        } footer: {
            Text("Tap to cycle: show only, hide, or don't filter. AniNext doesn't save manga chapters for offline reading yet, so Downloaded has nothing to filter.")
        }
        groupSection
    }

    private func triState(_ title: String, systemImage: String, value: Binding<ChapterTriState>, id: String) -> some View {
        Button {
            let all = ChapterTriState.allCases
            value.wrappedValue = all[(all.firstIndex(of: value.wrappedValue)! + 1) % all.count]
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol(value.wrappedValue))
                    .font(.title3).foregroundStyle(value.wrappedValue == .any ? Color.secondary : accent)
                    .contentTransition(.symbolEffect(.replace)).frame(width: 28)
                Label(title, systemImage: systemImage).labelStyle(.titleOnly)
                Spacer()
                Text(stateText(value.wrappedValue)).font(.subheadline).foregroundStyle(.secondary)
            }.contentShape(Rectangle()).frame(minHeight: 44)
        }.buttonStyle(.plain)
            .accessibilityLabel(title).accessibilityValue(stateText(value.wrappedValue))
            .accessibilityHint("Changes between show only, hide and any")
            .accessibilityIdentifier(id)
    }
    private func symbol(_ state: ChapterTriState) -> String {
        switch state { case .any: return "square"; case .only: return "checkmark.square.fill"; case .hide: return "xmark.square.fill" }
    }
    private func stateText(_ state: ChapterTriState) -> String {
        switch state { case .any: return "Any"; case .only: return "Only these"; case .hide: return "Hidden" }
    }

    @ViewBuilder private var groupSection: some View {
        if groups.count > 1 {
            Section {
                Picker("Group mode", selection: $options.groupMode) {
                    ForEach(ChapterGroupMode.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("chapter-group-mode")
                if options.groupMode == .filter {
                    ForEach(groups) { group in
                        let shown = !options.hiddenGroups.contains(group.name)
                        Button {
                            if shown { options.hiddenGroups.append(group.name) } else { options.hiddenGroups.removeAll { $0 == group.name } }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: shown ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(shown ? accent : Color.secondary)
                                    .contentTransition(.symbolEffect(.replace))
                                Text(group.name).lineLimit(1)
                                Spacer()
                                Text(group.count.formatted()).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                            }.contentShape(Rectangle()).frame(minHeight: 44)
                        }.buttonStyle(.plain)
                            .accessibilityLabel("\(group.name), \(group.count) chapters").accessibilityValue(shown ? "Shown" : "Hidden")
                            .accessibilityIdentifier("chapter-group-" + group.name)
                    }
                    if !options.hiddenGroups.isEmpty {
                        Button("Show every group") { options.hiddenGroups = [] }
                    }
                } else {
                    ForEach(Array(ChapterList.ranked(groups, priority: options.groupPriority).enumerated()), id: \.element.id) { index, group in
                        HStack(spacing: 12) {
                            Text("\(index + 1)").font(.caption.weight(.bold)).monospacedDigit()
                                .frame(width: 24, height: 24).background(index == 0 ? accent.opacity(0.2) : Theme.surface, in: Circle())
                                .foregroundStyle(index == 0 ? accent : Color.secondary)
                            Text(group.name).lineLimit(1)
                            Spacer()
                            Text(group.count.formatted()).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        }.frame(minHeight: 40)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Rank \(index + 1), \(group.name), \(group.count) chapters")
                            .accessibilityAction(named: "Move up") { moveGroup(at: index, by: -1) }
                            .accessibilityAction(named: "Move down") { moveGroup(at: index, by: 1) }
                            .accessibilityIdentifier("chapter-priority-" + group.name)
                    }.onMove { offsets, destination in
                        var ranked = ChapterList.ranked(groups, priority: options.groupPriority).map(\.name)
                        let moving = offsets.map { ranked[$0] }
                        ranked = ranked.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
                        ranked.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
                        options.groupPriority = ranked
                    }
                }
            } header: {
                Text("Scanlation groups")
            } footer: {
                Text(options.groupMode == .filter
                     ? "Turn off a group to hide its chapters."
                     : "Drag to rank groups. Each chapter shows once, from the highest group that has it; if that group skipped a chapter, the next group fills in. Other versions stay one tap away on the chapter.")
            }
        } else if let only = groups.first, only.name != ChapterList.noGroup {
            Section("Scanlation groups") {
                Text("Every chapter is from \(only.name).").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
    private func moveGroup(at index: Int, by offset: Int) {
        var ranked = ChapterList.ranked(groups, priority: options.groupPriority).map(\.name)
        guard ranked.indices.contains(index + offset) else { return }
        ranked.swapAt(index, index + offset)
        options.groupPriority = ranked
    }

    // MARK: Sort

    @ViewBuilder private var sortTab: some View {
        Section {
            ForEach(ChapterSortKey.allCases) { key in
                Button {
                    // Picking the current sort again flips it, as the arrow does.
                    if options.sort == key { options.descending.toggle() } else { options.sort = key }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: key.symbol).frame(width: 26).foregroundStyle(options.sort == key ? accent : Color.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(key.title)
                            if options.sort == key {
                                Text(key.label(descending: options.descending)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if options.sort == key {
                            Image(systemName: options.descending ? "arrow.down" : "arrow.up")
                                .font(.body.weight(.semibold)).foregroundStyle(accent)
                                .contentTransition(.symbolEffect(.replace.downUp))
                        }
                    }.contentShape(Rectangle()).frame(minHeight: 44)
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(options.sort == key ? .isSelected : [])
                    .accessibilityValue(options.sort == key ? key.label(descending: options.descending) : "")
                    .accessibilityIdentifier("chapter-sort-" + key.rawValue)
            }
        } header: { Text("Sort by") } footer: {
            Text("Tap the selected sort, or the arrow above the list, to reverse it.")
        }
        Section("Direction") {
            Picker("Direction", selection: $options.descending) {
                Label(options.sort.label(descending: false), systemImage: "arrow.up").tag(false)
                Label(options.sort.label(descending: true), systemImage: "arrow.down").tag(true)
            }.pickerStyle(.inline).labelsHidden().accessibilityIdentifier("chapter-sort-direction-picker")
        }
    }

    // MARK: Defaults

    private var defaultsSection: some View {
        Section {
            // Borderless: these rows stay tappable while the list is in edit mode
            // for ranking groups.
            Button("Use as default for new series", systemImage: "star") { saveAsDefault(); saved += 1 }
                .buttonStyle(.borderless)
                .disabled(options.general == defaults)
                .accessibilityIdentifier("chapter-options-save-default")
            Button("Apply to all series", systemImage: "square.stack.3d.up") { confirmEverywhere = true }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("chapter-options-apply-all")
            if options != defaults || hasOwnSettings {
                Button("Reset this series", systemImage: "arrow.counterclockwise", role: .destructive) { withAnimation { reset() } }
                    .buttonStyle(.borderless)
            }
        } header: { Text("Defaults") } footer: {
            Text(hasOwnSettings ? "This series has its own settings. They're remembered on this device and in backups."
                 : "This series uses your defaults: \(defaults.sort.title.lowercased()), \(defaults.sort.label(descending: defaults.descending).lowercased()).")
        }
    }
}
