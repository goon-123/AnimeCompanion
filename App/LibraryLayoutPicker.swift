import SwiftUI
import AnimeCore

/// A reading-library entry in the grid: the shared card shell, the same size
/// as an anime card beside it in the All tab.
struct MangaBakaLibraryTile: View {
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    let entry: MangaBakaLibraryEntry
    let series: MangaBakaSeries
    var identifier: String?
    var body: some View {
        let full = details.complete(series)
        VStack(alignment: .leading, spacing: 0) {
            SeriesCardCover {
                GeometryReader { geometry in
                    MangaBakaCover(series: series, width: geometry.size.width, cornerRadius: 0, fillsHeight: true)
                }
            }
            .overlay(alignment: .topLeading) { SeriesFormatBadge(title: series.formatLabel) }
            .overlay { if let rating = full.rating, rating > 0 { SeriesScoreBadge(score: rating, identifier: "reading-rating-\(series.id)") } }
            .overlay { SeriesCoverProgress(value: progress(full), tint: .mint) }
            SeriesCardInfo(title: series.displayTitle) { detail in
                HStack(spacing: 4) {
                    ReadingStatusLabel(state: entry.state)
                    Text("· " + chapterText(full)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                if detail.detailLines > 1 { MangaBakaSeriesFacts(series: full, showsRating: false) }
            }
            SeriesCardChips {
                SeriesTagRow {
                    MangaSourceLinkBadge(series: series)
                    ForEach(full.genres.prefix(4), id: \.self) { SeriesTagChip(title: $0.label) }
                }
            }
        }
        .seriesCardChrome()
        .onAppear { account.needDetails(series) }
        .accessibilityIdentifier(identifier ?? "reading-library-title-\(series.id)")
    }
    private func chapterText(_ series: MangaBakaSeries) -> String {
        "Ch. " + (entry.chapter ?? 0).formatted() + (series.totalChapters.map { " / " + $0.formatted() } ?? "")
    }
    private func progress(_ series: MangaBakaSeries) -> Double? {
        guard let total = series.totalChapters, total > 0 else { return nil }
        return min(1, max(0, (entry.chapter ?? 0) / total))
    }
}

/// A reading status in its colour, with its symbol.
struct ReadingStatusLabel: View {
    let state: String
    var body: some View {
        let tone = TrackingStatusTone(reading: state)
        HStack(spacing: 3) {
            Image(systemName: tone.symbol(reading: true)).accessibilityHidden(true)
            Text(MangaBakaReadingStatus(rawValue: state)?.label ?? state.capitalized)
        }.font(.caption).foregroundStyle(tone.color)
    }
}

struct LibraryFormatBadge: View {
    let title: String
    var body: some View {
        Text(title.uppercased()).font(.caption2.bold()).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 5).background(.black.opacity(0.78), in: Capsule())
    }
}
