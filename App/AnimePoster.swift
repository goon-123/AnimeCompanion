import SwiftUI
import AnimeCore

enum AnimePosterBadgeStyle: Equatable {
    case standard, compact, none
    /// Grid cards: standard badges, or compact on cards narrower than
    /// LibraryCard's compact width. My Library and Explore grids share it.
    case tile
    /// iPhone's plain covers: the rating and Dub side by side, on the left.
    case line
}

/// All listing artwork shares the Library badge layout. The parent owns sizing,
/// navigation and context menus; this view never starts its own metadata request.
struct AnimePoster: View {
    let anime: Anime
    var dub: LibraryDubProgress? = nil
    var identifierPrefix = "explore"
    var cornerRadius: CGFloat = 14
    var artworkIdentifierPrefix: String? = nil
    var badgeStyle: AnimePosterBadgeStyle = .compact

    var body: some View {
        AnimeRowArtwork(anime: anime, identifierPrefix: artworkIdentifierPrefix ?? identifierPrefix)
            .overlay {
                if badgeStyle != .none {
                    AnimePosterBadges(anime: anime, dub: dub, identifierPrefix: identifierPrefix, style: badgeStyle)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .contentShape(Rectangle())
    }
}

/// Also used on the featured artwork, which can be a landscape banner. All
/// overlays ignore touches so poster taps and long presses reach their owner.
struct AnimePosterBadges: View {
    @EnvironmentObject private var dubs: ExploreDubStore
    let anime: Anime
    var dub: LibraryDubProgress? = nil
    var identifierPrefix = "explore"
    var style: AnimePosterBadgeStyle = .compact
    @Environment(\.seriesTitleOverlaid) private var titleOverlaid

    private var hasDub: Bool { (dubs.progress(for: anime) ?? dub)?.hasAvailableDub == true }

    var body: some View {
        GeometryReader { geometry in
            let metrics = CoverBadgeMetrics(width: geometry.size.width, style: style)
            Color.clear
                .overlay(alignment: .topLeading) {
                    DiscoveryAiringDot(anime: anime, overArtwork: true, identifierPrefix: identifierPrefix,
                        symbolSize: metrics.dotSize, artworkPadding: metrics.dotPadding)
                        .padding(metrics.airingInset)
                }
                .overlay(alignment: style == .line ? .bottomLeading : titleOverlaid ? .topTrailing : .bottomTrailing) {
                    let stack = style == .line ? AnyLayout(PosterBadgeLine(spacing: metrics.spacing)) : AnyLayout(VStackLayout(alignment: .trailing, spacing: metrics.spacing))
                    stack {
                        if hasDub {
                            Text("DUB").font(.system(size: metrics.dubSize, weight: .heavy))
                                .tracking(metrics.letterSpacing).foregroundStyle(Color.mint)
                                .padding(.horizontal, metrics.horizontalPadding).padding(.vertical, metrics.verticalPadding)
                                .background(.black.opacity(0.80), in: RoundedRectangle(cornerRadius: metrics.radius))
                                .accessibilityLabel("English dub available")
                                .accessibilityHint("Open series details for dubbed episode counts and schedules")
                                .accessibilityIdentifier("\(identifierPrefix)-dub-\(anime.id)")
                        }
                        if let score = anime.averageScore {
                            HStack(spacing: metrics.spacing) {
                                Image(systemName: "star.fill").foregroundStyle(Color.yellow)
                                Text("\(Double(score) / 10, specifier: "%.1f")").foregroundStyle(Color.white)
                            }.font(.system(size: metrics.ratingSize, weight: .semibold)).monospacedDigit()
                                .padding(.horizontal, metrics.horizontalPadding).padding(.vertical, metrics.verticalPadding)
                                .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: metrics.radius))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text("AniList rating \(Double(score) / 10, specifier: "%.1f") out of 10"))
                                .accessibilityIdentifier("\(identifierPrefix)-rating-\(anime.id)")
                        }
                    }.fixedSize().padding(metrics.inset)
                }
        }.allowsHitTesting(false)
    }
}

/// Badges side by side with the last one first: the rating, then Dub.
private struct PosterBadgeLine: Layout {
    let spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1)), height: sizes.map(\.height).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for view in subviews.reversed() {
            let size = view.sizeThatFits(.unspecified)
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
            x += size.width + spacing
        }
    }
}

/// Badge sizes on a cover, shared by anime, manga and novel cards. Library grids
/// retain their reference sizes. Other listings use less artwork
/// for rating/dub metadata; schedule artwork omits the overlay altogether.
struct CoverBadgeMetrics {
    let width: CGFloat
    let style: AnimePosterBadgeStyle
    private var miniature: Bool { width < 60 }
    private var narrow: Bool { width < 115 }
    private var compact: Bool { style == .compact || (style == .tile && LibraryCard.isCompact(width)) }
    var airingInset: CGFloat { miniature ? 3 : narrow ? 6 : 8 }
    var inset: CGFloat { miniature ? 3 : compact ? 5 : airingInset }
    var spacing: CGFloat { miniature ? 2 : compact ? 3 : narrow ? 4 : 6 }
    var horizontalPadding: CGFloat { miniature ? 3 : compact ? 4 : narrow ? 5 : 7 }
    var verticalPadding: CGFloat { miniature ? 3 : compact ? 2.5 : 5 }
    var radius: CGFloat { miniature ? 4 : compact ? 5 : 6 }
    var dubSize: CGFloat { miniature ? 7 : compact ? 8 : narrow ? 9 : 10 }
    var ratingSize: CGFloat { miniature ? 8 : compact ? 9 : narrow ? 10 : 12 }
    var letterSpacing: CGFloat { miniature ? 0.4 : compact ? 0.5 : 0.8 }
    var dotSize: CGFloat { miniature ? 6 : 9 }
    var dotPadding: CGFloat { miniature ? 3 : 5 }
}
