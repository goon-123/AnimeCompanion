import SwiftUI
import AnimeCore

// What the designs of a source's own page are made of. `MangaSourceBrowseView`
// puts them together.

/// The strongest color of a source's icon, looked up once.
@MainActor enum SourceIconColor {
    private static var known: [String: PosterAccent] = [:]
    static func remembered(_ source: MangaSourceReference) -> PosterAccent? { known[source.extensionID] }
    static func find(_ source: MangaSourceReference, extensions: MangaExtensionStore) async -> PosterAccent? {
        if let color = known[source.extensionID] { return color }
        guard let entry = extensions.installed(source.extensionID)?.descriptor, let url = entry.iconURL,
              let bitmap = try? await MangaExtensionIcon.pipeline(for: entry).image(at: url, pixels: 128),
              let color = PosterColor.dominant(bitmap.image) else { return nil }
        known[source.extensionID] = color
        return color
    }
}

/// How far down the search bar stands. Read only by the bar, so scrolling
/// doesn't draw the whole catalog again.
@MainActor final class SourceBarPlace: ObservableObject {
    @Published var y: CGFloat?
}
/// Holds the bar at its place in the page, and at the top once that has scrolled away.
struct SourceBarHolder<Bar: View>: View {
    @ObservedObject var place: SourceBarPlace
    @ViewBuilder let bar: () -> Bar
    var body: some View { bar().offset(y: place.y ?? 0).opacity(place.y == nil ? 0 : 1) }
}
/// The gap the bar stands in.
struct SourceBarGap: View {
    static let space = "source-page"
    let place: SourceBarPlace
    @Binding var stuck: Bool
    var body: some View {
        // The bar's own height, with the space around it.
        Color.clear.frame(height: 56).accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self) { max(0, $0.frame(in: .named(Self.space)).minY.rounded()) } action: { value in
                if place.y != value { place.y = value }
                if stuck != (value <= 0) { withAnimation(.easeOut(duration: 0.18)) { stuck = value <= 0 } }
            }
    }
}

/// The source's icon and name, with its four buttons.
struct SourcePageHeader: View {
    let source: MangaSourceReference
    let activeFilters: Int
    let filters: () -> Void
    let website: () -> Void
    let settings: () -> Void
    @EnvironmentObject private var reading: MangaReadingStore
    @Environment(\.dynamicTypeSize) private var textSize
    private var detail: String {
        let read = reading.state.records.lazy.filter { $0.title.source.id == source.id }.compactMap(\.lastReadAt).max()
        return [MangaInstalledSourcesView.languageLabel(source.language), source.adult ? "18+" : nil,
                read.map { "last read " + $0.formatted(.relative(presentation: .named)) }].compactMap { $0 }.joined(separator: " · ")
    }
    var body: some View {
        let pinned = reading.state.pinnedSources.contains(source.id)
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                PhoneSourceIcon(source: source, size: 68, cornerRadius: 17)
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.name).wideText(27, relativeTo: .title).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    Text(detail).font(.subheadline).foregroundStyle(.primary.opacity(0.82)).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .top, spacing: 0) {
                button(activeFilters == 0 ? "Filters" : "Filters · \(activeFilters)", "line.3.horizontal.decrease", on: activeFilters > 0, "manga-source-filters", filters)
                    .accessibilityLabel(activeFilters == 0 ? "Filters" : "Filters, \(activeFilters) active")
                button("Website", "globe", "manga-source-website", website).accessibilityLabel("Source website session")
                button("Settings", "gearshape", "manga-source-settings", settings).accessibilityLabel("Source settings")
                button(pinned ? "Unpin" : "Pin", pinned ? "pin.fill" : "pin", on: pinned, "manga-source-pin") { Task { await reading.pin(source) } }
                    .accessibilityLabel(pinned ? "Unpin source" : "Pin source")
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("manga-source-header")
    }
    private func button(_ title: String, _ symbol: String, on: Bool = false, _ identifier: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(on ? Theme.onAccent : Color.primary)
                    .frame(width: 52, height: 52).background(on ? Theme.accent : Spotlight.panel, in: Circle())
                Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.accessibility2).accessibilityIdentifier(identifier)
    }
}

/// The source's color behind the top of its page, all the way under the status bar.
struct SourcePageTint: View {
    let accent: PosterAccent?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let color = accent.map { $0.headerTint(dark: scheme == .dark).color } ?? Theme.background
        LinearGradient(stops: [.init(color: color, location: 0), .init(color: color, location: 0.6), .init(color: color.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: 760).padding(.top, -480).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Popular, Latest and the search, as large words.
struct SourceModeWords: View {
    let modes: [(name: String, value: String)]
    @Binding var mode: String
    var body: some View {
        ViewThatFits(in: .horizontal) { row(22, 22); row(19, 16); row(16, 12) }
    }
    private func row(_ size: CGFloat, _ spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(modes, id: \.value) { item in
                Button { mode = item.value } label: {
                    Text(item.name).wideText(size).foregroundStyle(.primary.opacity(mode == item.value ? 1 : 0.55)).lineLimit(1).fixedSize()
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(mode == item.value ? .isSelected : []).accessibilityIdentifier("manga-source-mode-" + item.value)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The search field in a bar of its own page.
struct SourceSearchField: View {
    @Binding var text: String
    let prompt: String
    let submit: () -> Void
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).focused($focused).submitLabel(.search).autocorrectionDisabled()
                .onSubmit { submit(); focused = false }.accessibilityIdentifier("floating-search-field")
            if !text.isEmpty || focused {
                Button { if text.isEmpty { focused = false } else { text = "" } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 30, height: 38).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(text.isEmpty ? "Close search" : "Clear search").accessibilityIdentifier("floating-search-clear")
            }
        }.font(.body).padding(.leading, 12).padding(.trailing, text.isEmpty && !focused ? 12 : 3).frame(height: 38).frame(maxWidth: .infinity)
            .background(MangaStyle.surface, in: Capsule()).contentShape(Capsule()).onTapGesture { focused = true }
    }
}
