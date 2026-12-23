import SwiftUI
import AnimeCore

// Shared parts of Home's widgets: headings, shelves, covers, pills and panels.
// Each widget picks the parts that suit what it shows.

private struct HomeWidgetStyleKey: EnvironmentKey { static let defaultValue: HomeWidgetStyle = .carousel }
private struct HomeShelfInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    var homeWidgetStyle: HomeWidgetStyle {
        get { self[HomeWidgetStyleKey.self] }
        set { self[HomeWidgetStyleKey.self] = newValue }
    }
    /// How far a shelf may run past its widget, so covers slide in from the
    /// screen's edge. Zero where another widget sits beside it.
    var homeShelfInset: CGFloat {
        get { self[HomeShelfInsetKey.self] }
        set { self[HomeShelfInsetKey.self] = newValue }
    }
}

/// Artwork a widget can show, whichever catalog the title comes from.
enum HomeArtwork {
    case anime(Anime), source(MangaTitleReference), series(MangaBakaSeries)
    /// The colour this title is known by, when it is already on the device.
    @MainActor var accent: PosterAccent? {
        switch self {
        case .anime(let anime): return PosterAccent(hex: anime.coverImage?.color)
        case .source(let title): return CoverPalette.shared.remembered(title)
        case .series: return nil
        }
    }
}

struct HomeCover: View {
    let artwork: HomeArtwork
    let width: CGFloat
    var cornerRadius: CGFloat = 12
    var body: some View {
        Group {
            switch artwork {
            case .anime(let anime): AnimeCover(anime: anime, width: width, cornerRadius: 0, identifierPrefix: "home", badgeStyle: .none)
            case .source(let title): MangaCover(title: title, width: width)
            case .series(let series): MangaBakaCover(series: series, width: width, cornerRadius: 0)
            }
        }.frame(width: width, height: width * 1.45).clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// A cover filling whatever width a grid gives it.
struct HomeGridCover: View {
    let artwork: HomeArtwork
    var cornerRadius: CGFloat = 12
    var body: some View {
        Color.clear.aspectRatio(1 / 1.45, contentMode: .fit).overlay {
            GeometryReader { geometry in
                if geometry.size.width > 0 { HomeCover(artwork: artwork, width: geometry.size.width, cornerRadius: cornerRadius) }
            }
        }.contentShape(Rectangle())
    }
}

/// A widget's title, with room for one or two small controls.
struct HomeWidgetHeader<Trailing: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.title3.weight(.bold)).lineLimit(2).accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }.frame(minHeight: 36)
    }
}
extension HomeWidgetHeader where Trailing == EmptyView {
    init(title: String, detail: String? = nil) { self.init(title: title, detail: detail) { EmptyView() } }
}

/// The quiet "open the rest" control every widget shares.
struct HomeMoreLabel: View {
    var symbol = "chevron.right"
    var body: some View {
        Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            .frame(width: 30, height: 30).background(Theme.secondarySurface, in: Circle())
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
}
struct HomeMoreButton: View {
    let label: String
    var symbol = "chevron.right"
    let action: () -> Void
    var body: some View {
        Button(action: action) { HomeMoreLabel(symbol: symbol) }.buttonStyle(.plain).padding(.trailing, -7).accessibilityLabel(label)
    }
}

/// A snapping row that runs to the screen's edges where there is room.
struct HomeShelf<Content: View>: View {
    @Environment(\.homeShelfInset) private var inset
    var spacing: CGFloat = 12
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) { content() }.scrollTargetLayout()
        }.contentMargins(.horizontal, inset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .padding(.horizontal, -inset)
    }
}

/// Rows sharing one surface, separated by hairlines instead of a card each.
struct HomeRowPanel<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var tint: Color? = nil
    @ViewBuilder let row: (Item) -> Row
    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item).padding(.horizontal, 12).padding(.vertical, 9)
                if item.id != items.last?.id { Divider().padding(.leading, 12) }
            }
        }.padding(.vertical, 3)
            .background {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.surface)
                if let tint {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay { RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(Theme.border, lineWidth: 1).allowsHitTesting(false) }
    }
}

/// A small label over artwork, or beside text when `onArtwork` is off.
struct HomePill: View {
    let text: String
    var symbol: String? = nil
    var color: Color? = nil
    var onArtwork = true
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text).monospacedDigit().lineLimit(1)
        }.font(.caption2.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 4)
            .foregroundStyle(onArtwork ? Color.white : (color ?? Theme.accent))
            .background(onArtwork ? (color ?? .black).opacity(color == nil ? 0.68 : 0.92) : (color ?? Theme.accent).opacity(0.14), in: Capsule())
    }
}

struct HomeProgressBar: View {
    let value: Double
    var tint: Color = Theme.accent
    var track: Color = .white.opacity(0.32)
    var height: CGFloat = 3
    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(track).overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: geometry.size.width * min(1, max(0, value.isFinite ? value : 0)))
            }
        }.frame(height: height)
    }
}

/// A cover with what matters printed on it, and its title below. The main tile
/// of the reading, catch-up and new-chapter widgets.
struct HomePosterTile: View {
    let artwork: HomeArtwork
    let title: String
    let detail: String
    /// A second, quieter line, such as the source.
    var note: String? = nil
    var progress: Double? = nil
    var badge: String? = nil
    var badgeColor: Color? = nil
    /// Nil fills the space a grid gives it.
    var width: CGFloat? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let width { HomeCover(artwork: artwork, width: width) } else { HomeGridCover(artwork: artwork) }
            }.overlay(alignment: .bottom) {
                if progress != nil {
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom).frame(height: 40)
                        .overlay(alignment: .bottom) { HomeProgressBar(value: progress ?? 0).padding(8) }
                }
            }.overlay(alignment: .topLeading) {
                if let badge { HomePill(text: badge, color: badgeColor).padding(6) }
            }.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.semibold)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                Text(detail).font(.caption2.monospacedDigit()).foregroundStyle(Theme.accent).lineLimit(1)
                if let note { Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(width: width).foregroundStyle(.primary).contentShape(Rectangle())
    }
}

/// A slim row: small cover, two lines, and something at the end.
struct HomeCompactRow<Trailing: View>: View {
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.dynamicTypeSize) private var textSize
    let artwork: HomeArtwork
    let title: String
    let detail: String
    var note: String? = nil
    var progress: Double? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 12) {
            if !textSize.isAccessibilitySize { HomeCover(artwork: artwork, width: visuals.value(36, 48), cornerRadius: 7) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                if let note { Text(note).font(.caption2).foregroundStyle(.tertiary).lineLimit(1) }
                if let progress { HomeProgressBar(value: progress, track: Color.primary.opacity(0.12)).padding(.top, 2) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }.foregroundStyle(.primary).contentShape(Rectangle())
    }
}
extension HomeCompactRow where Trailing == EmptyView {
    init(artwork: HomeArtwork, title: String, detail: String, note: String? = nil, progress: Double? = nil) {
        self.init(artwork: artwork, title: title, detail: detail, note: note, progress: progress) { EmptyView() }
    }
}

/// The round play control that starts an episode without opening its page.
struct HomePlayButton: View {
    var size: CGFloat = 34
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill").font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.black)
                .frame(width: size, height: size).background(.white, in: Circle())
                .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                .frame(width: max(44, size), height: max(44, size)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

extension HomeVisualMetrics {
    /// Cover width for a Small, Medium or Large widget.
    func poster(_ layout: HomeWidgetLayout) -> CGFloat {
        switch layout { case .compact: return value(84, 104); case .poster: return value(106, 136); case .banner: return value(136, 172) }
    }
    /// Width of a 16:9 episode tile.
    func episode(_ layout: HomeWidgetLayout) -> CGFloat {
        switch layout { case .compact: return value(148, 180); case .poster: return value(184, 232); case .banner: return value(228, 288) }
    }
    func gridCount(_ layout: HomeWidgetLayout) -> Int {
        let base = layout == .compact ? 4 : (layout == .poster ? 3 : 2)
        return width >= 640 ? base * 2 : base
    }
    var pageWidth: CGFloat { width > 0 ? width : 340 }
}
/// Columns for a grid of covers.
@MainActor func homeGridColumns(_ visuals: HomeVisualMetrics, _ layout: HomeWidgetLayout) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: visuals.gridCount(layout))
}
