import SwiftUI
import AnimeCore

/// The four seasons under "What will you watch?", in the design that was chosen.
struct PhoneSeasonTiles: View {
    let look: SeasonTilesLook
    let tiles: [SeasonTile]
    let covers: [String: HomeArtwork]
    /// What is popular in the season that is on.
    let current: [HomeArtwork]
    @Environment(\.dynamicTypeSize) private var textSize
    private var one: Bool { textSize.isAccessibilitySize }
    var body: some View {
        Group {
            switch look {
            case .currentFirst:
                VStack(spacing: 10) {
                    if let now = tiles.first(where: { $0.place == .now }) {
                        link(now) { CurrentSeasonTile(tile: now, covers: current.isEmpty ? [covers[now.id]].compactMap { $0 } : current) }
                    }
                    grid(tiles.filter { $0.place != .now }, across: 3, spacing: 10) { PhoneKindTile(kind: $0.kind, cover: covers[$0.id], small: true) }
                }
            case .covers: grid(tiles, across: 2, spacing: 12) { PhoneKindTile(kind: $0.kind, cover: covers[$0.id]) }
            case .colors, .hidden: grid(tiles, across: 2, spacing: 12) { SeasonColorTile(tile: $0) }
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-seasons")
    }
    private func grid<Tile: View>(_ tiles: [SeasonTile], across: Int, spacing: CGFloat, @ViewBuilder tile: @escaping (SeasonTile) -> Tile) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: one ? 1 : across), spacing: spacing) {
            ForEach(tiles) { value in link(value) { tile(value) } }
        }
    }
    private func link<Tile: View>(_ tile: SeasonTile, @ViewBuilder label: () -> Tile) -> some View {
        NavigationLink(value: DiscoveryRoute(category: .seasonal, selection: tile.selection, titleOverride: tile.selection.label), label: label).buttonStyle(.plain)
            .accessibilityLabel(tile.selection.season.label + ", " + tile.detail).accessibilityIdentifier("explore-season-" + tile.id)
    }
}

private extension SeasonTile {
    /// The quiet color of a tile with a cover on it.
    var kind: PhoneKind {
        let tint: Color
        switch selection.season {
        case .winter: tint = Color(red: 0.106, green: 0.247, blue: 0.388)
        case .spring: tint = Color(red: 0.361, green: 0.165, blue: 0.278)
        case .summer: tint = Color(red: 0.114, green: 0.290, blue: 0.227)
        case .fall: tint = Color(red: 0.420, green: 0.208, blue: 0.090)
        }
        return PhoneKind(id: id, title: selection.season.label, detail: detail, tint: tint)
    }
}
private extension AnimeSeason {
    /// Bright at the top and deep where the words are.
    var colors: [Color] {
        switch self {
        case .winter: return [Color(red: 0.169, green: 0.431, blue: 0.659), Color(red: 0.071, green: 0.188, blue: 0.310)]
        case .spring: return [Color(red: 0.776, green: 0.357, blue: 0.553), Color(red: 0.353, green: 0.133, blue: 0.275)]
        case .summer: return [Color(red: 0.741, green: 0.435, blue: 0.071), Color(red: 0.478, green: 0.231, blue: 0.047)]
        case .fall: return [Color(red: 0.722, green: 0.314, blue: 0.165), Color(red: 0.302, green: 0.102, blue: 0.071)]
        }
    }
}

/// A season's own color with its sign. The one that is on has a ring.
private struct SeasonColorTile: View {
    let tile: SeasonTile
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous), season = tile.selection.season
        VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Text(season.label).font(.headline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold))
            }
            Text(tile.detail).font(.footnote).foregroundStyle(.white.opacity(0.94)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        .padding(.horizontal, 14).padding(.vertical, 13).frame(maxWidth: .infinity, minHeight: 112, alignment: .bottomLeading)
        .background(alignment: .topTrailing) {
            SeasonSign(season: season).frame(width: 90, height: 90).foregroundStyle(.white.opacity(0.36)).offset(x: 4, y: -4).accessibilityHidden(true)
        }
        .background { LinearGradient(colors: season.colors, startPoint: .topLeading, endPoint: .bottomTrailing) }
        .clipShape(shape).contentShape(shape)
        .overlay { if tile.place == .now { RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2).padding(-4) } }
    }
}
private struct SeasonSign: View {
    let season: AnimeSeason
    var body: some View {
        switch season {
        case .winter: Image(systemName: "snowflake").resizable().scaledToFit().padding(10)
        case .summer: Image(systemName: "sun.max.fill").resizable().scaledToFit().padding(8)
        case .spring: Blossom()
        case .fall: MapleLeaf()
        }
    }
}
/// Five petals, each with a notch.
private struct Blossom: Shape {
    func path(in rect: CGRect) -> Path {
        var petal = Path()
        petal.move(to: CGPoint(x: 50, y: 44))
        petal.addCurve(to: CGPoint(x: 44, y: 10), control1: CGPoint(x: 37, y: 35), control2: CGPoint(x: 36, y: 19))
        petal.addLine(to: CGPoint(x: 50, y: 16)); petal.addLine(to: CGPoint(x: 56, y: 10))
        petal.addCurve(to: CGPoint(x: 50, y: 44), control1: CGPoint(x: 64, y: 19), control2: CGPoint(x: 63, y: 35))
        petal.closeSubpath()
        var flower = Path()
        for step in 0..<5 {
            flower.addPath(petal, transform: CGAffineTransform(translationX: 50, y: 50).rotated(by: CGFloat(step) * 2 * .pi / 5).translatedBy(x: -50, y: -50))
        }
        return flower.fitted(to: rect)
    }
}
private struct MapleLeaf: Shape {
    private static let points: [(CGFloat, CGFloat)] = [(50, 8), (58, 25), (70, 19), (67, 38), (85, 35), (78, 49), (88, 56), (66, 68), (69, 77), (53, 74), (53, 90),
                                                       (47, 90), (47, 74), (31, 77), (34, 68), (12, 56), (22, 49), (15, 35), (33, 38), (30, 19), (42, 25)]
    func path(in rect: CGRect) -> Path {
        var leaf = Path()
        leaf.addLines(Self.points.map { CGPoint(x: $0.0, y: $0.1) }); leaf.closeSubpath()
        return leaf.fitted(to: rect)
    }
}
private extension Path {
    /// Drawn on a 100 by 100 sheet.
    func fitted(to rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 100
        return applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}

/// The season that is on, with three of its shows.
private struct CurrentSeasonTile: View {
    let tile: SeasonTile
    let covers: [HomeArtwork]
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            Text("On now").font(.footnote.weight(.semibold))
            HStack(spacing: 8) {
                Text(tile.selection.label).wideText(23).lineLimit(1).minimumScaleFactor(0.6)
                Image(systemName: "chevron.right").font(.callout.weight(.bold))
            }
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
        .padding(16).frame(maxWidth: .infinity, minHeight: 150, alignment: .bottomLeading)
        .background { LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.62, y: 0.5)) }
        .background(alignment: .trailing) {
            // The first show lies on top, on the left.
            ZStack(alignment: .trailing) {
                ForEach(Array(covers.prefix(3).enumerated().reversed()), id: \.element.key) { index, cover in
                    HomeCover(artwork: cover, width: 82, cornerRadius: 10).shadow(color: .black.opacity(0.4), radius: 9, y: 5)
                        .rotationEffect(.degrees(Double(8 - (2 - index) * 7))).offset(x: CGFloat(-14 - (2 - index) * 56), y: CGFloat((2 - index) * 3))
                }
            }
        }
        .background { LinearGradient(colors: [PhoneKind.ground, tile.kind.tint], startPoint: .topLeading, endPoint: .trailing) }
        .clipShape(shape).contentShape(shape)
    }
}
