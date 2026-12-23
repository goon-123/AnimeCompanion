import SwiftUI
import AnimeCore

extension HomeShortcut {
    /// Each destination keeps its own colour, so it is found without reading.
    var color: Color {
        switch self {
        case .calendar: return .red
        case .catchUp, .airing: return .orange
        case .news: return .blue
        case .community: return .green
        case .library: return .indigo
        case .explore: return .teal
        case .reading: return .brown
        case .savedNews: return .cyan
        case .sourcesPlayback: return .purple
        case .recommendations: return .pink
        case .settings: return .gray
        case .readingHistory: return .mint
        case .savedSeries: return .indigo
        case .feeds: return .orange
        }
    }
    var identifier: String {
        switch self {
        case .calendar: return "home-open-schedule"
        case .sourcesPlayback: return "home-sources"
        case .reading: return "home-open-manga"
        default: return "home-open-" + rawValue
        }
    }
}

struct HomeShortcutIcon: View {
    let shortcut: HomeShortcut
    var size: CGFloat = 46
    var body: some View {
        Image(systemName: shortcut.symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(shortcut.color)
            .frame(width: size, height: size)
            .background(shortcut.color.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(shortcut.color.opacity(0.18)) }
            .accessibilityHidden(true)
    }
}

/// Every shortcut on Home, in one widget.
struct HomeShortcutsWidget: View {
    let shortcuts: [HomeShortcut]
    let labels: Bool
    /// Opens the shortcut list; nil where the set is fixed.
    var customize: (() -> Void)?
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var settings = false
    private var size: CGFloat {
        switch layout { case .compact: return visuals.value(38, 46); case .poster: return visuals.value(46, 56); case .banner: return visuals.value(56, 68) }
    }
    var body: some View {
        Group {
            if shortcuts.isEmpty {
                Button("Choose shortcuts", systemImage: "plus.circle") { customize?() }.frame(maxWidth: .infinity, minHeight: 56).companionPanel(padding: 8)
                    .accessibilityIdentifier("home-edit-shortcuts")
            } else if style == .list || textSize.isAccessibilitySize {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 260 : 150), spacing: 10)], spacing: 10) {
                    ForEach(shortcuts) { shortcut in link(shortcut) { row(shortcut) } }
                }
            } else if style == .carousel {
                HomeShelf(spacing: 14) { ForEach(shortcuts) { shortcut in link(shortcut) { icon(shortcut) } } }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size + (labels ? 24 : 12), maximum: 130), spacing: 4, alignment: .top)], spacing: 12) {
                    ForEach(shortcuts) { shortcut in link(shortcut) { icon(shortcut) } }
                }.padding(.vertical, 12).padding(.horizontal, 6)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.border).allowsHitTesting(false) }
            }
        }.appSettingsSheet(isPresented: $settings)
    }
    private func icon(_ shortcut: HomeShortcut) -> some View {
        VStack(spacing: 5) {
            HomeShortcutIcon(shortcut: shortcut, size: size)
            if labels { Text(shortcut.title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.primary) }
        }.frame(minWidth: 44, maxWidth: style == .carousel ? nil : .infinity, minHeight: 44).contentShape(Rectangle())
    }
    private func row(_ shortcut: HomeShortcut) -> some View {
        HStack(spacing: 10) {
            HomeShortcutIcon(shortcut: shortcut, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(shortcut.title).font(.footnote.weight(.semibold)).foregroundStyle(.primary)
                Text(shortcut.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(9)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border) }.contentShape(Rectangle())
    }
    /// Pages open in the tab's own stack, so Back returns to Home.
    private func link<Label: View>(_ shortcut: HomeShortcut, @ViewBuilder label: @escaping () -> Label) -> some View {
        Group {
            switch shortcut {
            case .community: PageLink { CommunityFeedView() } label: { label() }
            case .sourcesPlayback: PageLink { SourcesSettingsView() } label: { label() }
            case .recommendations: NavigationLink(value: MangaBakaBrowseRoute(query: MangaBakaQuery(shelf: .recommended)), label: label)
            case .feeds: NavigationLink(value: DiscoveryFeedManagerRoute(), label: label)
            default: Button { open(shortcut) } label: { label() }
            }
        }.buttonStyle(.plain).accessibilityLabel(shortcut.title + ", " + shortcut.detail).accessibilityIdentifier(shortcut.identifier)
    }
    private func open(_ shortcut: HomeShortcut) {
        switch shortcut {
        case .calendar: navigation.openSchedule()
        case .airing, .catchUp: navigation.openSchedule(page: .airing)
        case .news: navigation.openNews()
        case .library: navigation.open(.library)
        case .explore: navigation.open(.explore)
        case .reading: navigation.open(.manga)
        case .savedNews: navigation.openNews(.saved)
        case .readingHistory: navigation.openReadingHistory()
        case .savedSeries: navigation.openSavedSeries()
        case .settings: settings = true
        case .community, .sourcesPlayback, .recommendations, .feeds: break // Links above.
        }
    }
}
