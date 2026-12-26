import SwiftUI
import AnimeCore

// Shared parts of Home's widgets: headings, shelves, covers, rows and cards.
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
    var isAnime: Bool { if case .anime = self { return true }; return false }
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
    /// Large enough on the screen to need the original of a MangaBaka cover.
    var full = false
    /// Large enough for a MangaBaka cover's small file to look soft.
    var sharp = false
    var body: some View {
        Group {
            switch artwork {
            case .anime(let anime): AnimeCover(anime: anime, width: width, cornerRadius: 0, identifierPrefix: "home", badgeStyle: .none)
            case .source(let title): MangaCover(title: title, width: width)
            case .series(let series): MangaBakaCover(series: series, width: width, cornerRadius: 0, full: full, sharp: sharp)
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
        HStack(alignment: .lastTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).wideText(21).lineLimit(2).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            // Tall enough to tap, without pushing what is below it away.
            trailing().padding(.vertical, -10)
        }.frame(minHeight: 28)
    }
}
extension HomeWidgetHeader where Trailing == EmptyView {
    init(title: String, detail: String? = nil) { self.init(title: title, detail: detail) { EmptyView() } }
}

/// Opens the rest of what a widget shows: a word, or an icon where there is no
/// page to name.
struct HomeMoreButton: View {
    /// What VoiceOver says.
    let label: String
    var title = "See all"
    var symbol: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            if let symbol {
                Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
            } else { SpotlightLink(title: title) }
        }.buttonStyle(.plain).accessibilityLabel(label)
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

/// Rows straight on the page, with a hairline between them.
struct HomeRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row
    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item).padding(.vertical, 8).frame(minHeight: 60)
                if item.id != items.last?.id { HomeLine() }
            }
        }
    }
}
struct HomeLine: View {
    var body: some View { Spotlight.line.frame(height: 1).accessibilityHidden(true) }
}

/// A picture filling a card, darkened where its text stands: from below, or
/// from the side when the text runs down the whole card.
struct HomePictureCard<Picture: View, Content: View>: View {
    let height: CGFloat
    var fromSide = false
    var radius: CGFloat = 24
    @ViewBuilder let picture: (CGSize) -> Picture
    @ViewBuilder let content: () -> Content
    var body: some View {
        GeometryReader { geometry in
            picture(geometry.size).frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.frame(height: height)
            .overlay {
                if fromSide {
                    LinearGradient(stops: [.init(color: .black.opacity(0.78), location: 0), .init(color: .black.opacity(0.52), location: 0.55), .init(color: .black.opacity(0.18), location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                } else {
                    LinearGradient(stops: [.init(color: .black.opacity(0.06), location: 0), .init(color: .black.opacity(0.22), location: 0.4), .init(color: .black.opacity(0.84), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .overlay { content().foregroundStyle(.white).multilineTextAlignment(.leading) }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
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

/// A title and a line or two under it, always as tall as if the title took two
/// lines, so tiles standing in one row keep the same height.
struct HomeTileText: View {
    let title: String
    let detail: String?
    var note: String? = nil
    var body: some View {
        ZStack(alignment: .topLeading) {
            lines("A\nA", detail == nil ? nil : "A", note == nil ? nil : "A").hidden()
            lines(title, detail, note)
        }.frame(maxWidth: .infinity, alignment: .topLeading)
    }
    private func lines(_ title: String, _ detail: String?, _ note: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            if let detail { Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1) }
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
}

/// A cover with its title and what matters below. The main tile of the reading,
/// catch-up and new-chapter widgets.
struct HomePosterTile: View {
    let artwork: HomeArtwork
    let title: String
    let detail: String
    /// A second line, such as the source.
    var note: String? = nil
    var progress: Double? = nil
    var badge: String? = nil
    var badgeColor: Color? = nil
    /// Nil fills the space a grid gives it.
    var width: CGFloat? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let width { HomeCover(artwork: artwork, width: width) } else { HomeGridCover(artwork: artwork) }
            }.overlay(alignment: .bottom) {
                if progress != nil {
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom).frame(height: 40)
                        .overlay(alignment: .bottom) { HomeProgressBar(value: progress ?? 0, height: 4).padding(8) }
                }
            }.overlay(alignment: .topLeading) {
                if let badge { HomePill(text: badge, color: badgeColor).padding(6) }
            }.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            HomeTileText(title: title, detail: detail, note: note)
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
        HStack(spacing: 14) {
            if !textSize.isAccessibilitySize { HomeCover(artwork: artwork, width: visuals.value(44, 56), cornerRadius: 8) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold)).lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                Text(detail).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                if let progress { HomeProgressBar(value: progress, track: Color.primary.opacity(0.16)).padding(.top, 2) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }.multilineTextAlignment(.leading).foregroundStyle(.primary).contentShape(Rectangle())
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
            Image(systemName: "play.fill").font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(Theme.onAccent)
                .frame(width: size, height: size).background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                .frame(width: max(44, size), height: max(44, size)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

extension HomeVisualMetrics {
    /// Cover width for a Small, Medium or Large widget.
    func poster(_ layout: HomeWidgetLayout) -> CGFloat {
        switch layout { case .compact: return value(92, 112); case .poster: return value(112, 144); case .banner: return value(144, 180) }
    }
    /// Width of a 16:9 episode tile.
    func episode(_ layout: HomeWidgetLayout) -> CGFloat {
        switch layout { case .compact: return value(148, 180); case .poster: return value(190, 240); case .banner: return value(236, 300) }
    }
    /// Height of a card with one large picture.
    func card(_ layout: HomeWidgetLayout) -> CGFloat {
        switch layout { case .compact: return value(176, 210); case .poster: return value(204, 260); case .banner: return value(236, 320) }
    }
    func gridCount(_ layout: HomeWidgetLayout) -> Int {
        let base = layout == .compact ? 4 : (layout == .poster ? 3 : 2)
        return width >= 640 ? base * 2 : base
    }
    var pageWidth: CGFloat { width > 0 ? width : 340 }
}
/// Columns for a grid of covers.
@MainActor func homeGridColumns(_ visuals: HomeVisualMetrics, _ layout: HomeWidgetLayout) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: visuals.gridCount(layout))
}

/// What a widget says while it has nothing to show.
struct HomeWidgetEmpty: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.accent).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4).accessibilityElement(children: .combine)
    }
}
