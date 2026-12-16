import SwiftUI
import AnimeCore

/// A reading-library entry in the grid, laid out like the Anime tab's cards.
struct MangaBakaLibraryTile: View {
    @Environment(\.libraryCardWidth) private var cardWidth
    @Environment(\.dynamicTypeSize) private var textSize
    @EnvironmentObject private var account: MangaBakaStore
    let entry: MangaBakaLibraryEntry
    let series: MangaBakaSeries
    var identifier: String?
    var body: some View {
        let compact = LibraryCard.isCompact(cardWidth)
        let full = account.complete(series)
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { geometry in
                MangaBakaCover(series: series, width: geometry.size.width, cornerRadius: 0)
            }.aspectRatio(1 / 1.45, contentMode: .fit)
                .overlay(alignment: .topLeading) { if !compact { LibraryFormatBadge(title: series.formatLabel).padding(7) } }
            VStack(alignment: .leading, spacing: compact ? 6 : 8) {
                Text(series.displayTitle).font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(textSize.isAccessibilitySize ? 4 : 2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !compact {
                    Text(MangaBakaReadingStatus(rawValue: entry.state)?.label ?? entry.state.capitalized)
                        .font(.caption).foregroundStyle(TrackingStatusTone(reading: entry.state).color)
                    Text("Ch. " + (entry.chapter ?? 0).formatted() + (full.totalChapters.map { " / " + $0.formatted() } ?? ""))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                if let total = full.totalChapters, total > 0 {
                    ProgressView(value: min(max(0, entry.chapter ?? 0), total), total: total).tint(.mint)
                }
                if !compact {
                    MangaBakaSeriesFacts(series: full)
                    MangaSourceLinkBadge(series: series)
                }
            }.padding(.horizontal, compact ? 7 : 10).padding(.top, compact ? 8 : 12).padding(.bottom, compact ? 8 : 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1).allowsHitTesting(false) }
        .contentShape(Rectangle())
        .onAppear { account.needDetails(series) }
        .accessibilityIdentifier(identifier ?? "reading-library-title-\(series.id)")
    }
}

struct LibraryFormatBadge: View {
    let title: String
    var body: some View {
        Text(title.uppercased()).font(.caption2.bold()).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 5).background(.black.opacity(0.78), in: Capsule())
    }
}
