import SwiftUI

/// A section enters once, not every time its artwork finishes or a refresh updates it.
struct CatalogEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var delay = 0.0
    @State private var revealed = false

    func body(content: Content) -> some View {
        content.opacity(revealed ? 1 : 0)
            .task {
                guard !revealed else { return }
                // Give the initial hidden position a rendered frame before entering.
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(AppMotion.content(reduceMotion).delay(reduceMotion ? 0 : min(delay, 0.12))) {
                    revealed = true
                }
            }
    }
}

/// A shelf's cards while its catalog loads: the same cover, title and genre
/// rows as `AnimeCard`, so the page keeps its shape when the cards arrive.
struct AnimeShelfPlaceholder: View {
    let posterWidth: CGFloat
    @ScaledMetric(relativeTo: .subheadline) private var titleLine: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var genreRow: CGFloat = 44
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 14).fill(Theme.surface).frame(width: posterWidth, height: posterWidth * 1.45)
                        RoundedRectangle(cornerRadius: 5).fill(Theme.surface).frame(width: posterWidth * 0.85, height: titleLine * 0.7)
                            .frame(height: titleLine * 2, alignment: .top)
                        Capsule().fill(Theme.surface.opacity(0.7)).frame(width: posterWidth * 0.55, height: 22).frame(height: genreRow - 4, alignment: .leading)
                    }.frame(width: posterWidth, alignment: .leading)
                }
            }.padding(.horizontal)
        }.scrollDisabled(true).allowsHitTesting(false)
            .accessibilityElement(children: .ignore).accessibilityLabel("Loading")
    }
}

struct ExploreLoadingSkeleton: View {
    let featuredHeight: CGFloat
    let availableWidth: CGFloat
    let posterWidth: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Theme.surface, Theme.background], startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(alignment: .leading, spacing: 14) {
                    RoundedRectangle(cornerRadius: 8).frame(width: 220, height: 30)
                    RoundedRectangle(cornerRadius: 6).frame(width: 150, height: 16)
                    RoundedRectangle(cornerRadius: 24).frame(width: 120, height: 48)
                }.foregroundStyle(.white.opacity(0.06)).padding(24).padding(.bottom, 40)
            }.frame(width: availableWidth, height: featuredHeight + 40)
            ForEach(0..<3) { _ in
                VStack(alignment: .leading, spacing: 14) {
                    RoundedRectangle(cornerRadius: 6).frame(width: 140, height: 22)
                    HStack(spacing: 14) {
                        ForEach(0..<6) { _ in RoundedRectangle(cornerRadius: 14).frame(width: posterWidth, height: posterWidth * 1.45) }
                    }.frame(width: max(0, availableWidth - 32), alignment: .leading).clipped()
                }.foregroundStyle(.white.opacity(0.06)).padding(.horizontal)
            }
        }.frame(width: availableWidth, alignment: .leading).clipped().accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading anime catalogs")
            .accessibilityIdentifier("explore-loading")
    }
}
