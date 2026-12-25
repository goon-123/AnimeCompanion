import SwiftUI
import AnimeCore

extension HomeShortcut {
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
        Image(systemName: shortcut.symbol).font(.system(size: size * 0.38, weight: .medium)).foregroundStyle(.primary)
            .frame(width: size, height: size).background(Color.primary.opacity(0.12), in: Circle()).accessibilityHidden(true)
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
        switch layout { case .compact: return visuals.value(48, 54); case .poster: return visuals.value(58, 66); case .banner: return visuals.value(68, 80) }
    }
    var body: some View {
        Group {
            if shortcuts.isEmpty {
                SpotlightFootButton(title: "Choose shortcuts", symbol: "plus") { customize?() }.accessibilityIdentifier("home-edit-shortcuts")
            } else if style == .list || textSize.isAccessibilitySize {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 260 : 150), spacing: 10)], spacing: 10) {
                    ForEach(shortcuts) { shortcut in link(shortcut) { row(shortcut) } }
                }
            } else if style == .carousel {
                HomeShelf(spacing: 6) { ForEach(shortcuts) { shortcut in link(shortcut) { icon(shortcut) } } }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size + (labels ? 18 : 10), maximum: 130), spacing: 4, alignment: .top)], spacing: 16) {
                    ForEach(shortcuts) { shortcut in link(shortcut) { icon(shortcut) } }
                }
            }
        }.appSettingsSheet(isPresented: $settings)
    }
    private func icon(_ shortcut: HomeShortcut) -> some View {
        VStack(spacing: 8) {
            HomeShortcutIcon(shortcut: shortcut, size: size)
            if labels { Text(shortcut.title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(.primary) }
        }.frame(width: style == .carousel ? size + (labels ? 18 : 8) : nil).frame(maxWidth: style == .carousel ? nil : .infinity, minHeight: 44).contentShape(Rectangle())
    }
    private func row(_ shortcut: HomeShortcut) -> some View {
        HStack(spacing: 11) {
            HomeShortcutIcon(shortcut: shortcut, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(shortcut.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(shortcut.detail).font(.footnote).foregroundStyle(.secondary)
            }.lineLimit(1).minimumScaleFactor(0.85)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(9).panelBackground(18).contentShape(Rectangle())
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
