import SwiftUI
import AnimeCore

// Manga, manhwa and novel cards for discovery pages: Manga Discovery, feeds,
// recommendations and Stacks. The same shell as My Library's cards.

/// A MangaBaka series in a discovery grid.
struct MangaBakaGridCard: View {
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    let series: MangaBakaSeries
    var body: some View {
        let full = details.complete(series)
        VStack(alignment: .leading, spacing: 0) {
            SeriesCardCover {
                GeometryReader { geometry in
                    MangaBakaCover(series: series, width: geometry.size.width, cornerRadius: 0, fillsHeight: true)
                }
            }
            .overlay(alignment: .topLeading) { SeriesFormatBadge(title: full.formatLabel) }
            .overlay { if let rating = full.rating, rating > 0 { SeriesScoreBadge(score: rating, identifier: "mangabaka-rating-\(series.id)") } }
            .overlay { SeriesCoverProgress(value: progress, tint: .mint) }
            SeriesCardInfo(title: full.displayTitle) { detail in
                MangaBakaStatusLine(series: full)
                if detail.detailLines > 1 { MangaBakaFactsLine(series: full) }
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
    }
    private var progress: Double? {
        guard let entry = account.entries[series.id], let total = details.complete(series).totalChapters, total > 0 else { return nil }
        return min(1, max(0, (entry.chapter ?? 0) / total))
    }
}

/// A MangaBaka series in a discovery list: the same row shape as My Library's.
struct MangaBakaListRow: View {
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    let series: MangaBakaSeries
    var posterWidth: CGFloat = 100
    /// A stack curator's note, shown in place of the synopsis.
    var note: String? = nil
    /// The series' place in a stack.
    var rank: Int? = nil
    var body: some View {
        let full = details.complete(series)
        SeriesListRow(posterWidth: posterWidth) {
            SeriesRowContent(title: full.displayTitle, posterWidth: posterWidth) {
                MangaBakaCover(series: series, width: posterWidth, cornerRadius: 0, fillsHeight: true)
                    .overlay(alignment: .topLeading) { SeriesFormatBadge(title: full.formatLabel) }
                    .overlay(alignment: .bottomLeading) {
                        if let rank {
                            Text("#\(rank)").font(.caption2.weight(.heavy)).monospacedDigit().foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.7), in: Capsule()).padding(6)
                                .accessibilityLabel("Number \(rank) in this stack")
                        }
                    }
            } details: {
                MangaBakaStatusLine(series: full)
                MangaBakaFactsLine(series: full)
                if let note {
                    Label { Text(note).italic() } icon: { Image(systemName: "quote.opening") }
                        .font(.caption).foregroundStyle(.secondary).accessibilityLabel("Curator's note: " + note)
                } else if full.synopsis.isEmpty { Text(" ") } else {
                    Text(full.synopsis).font(.caption).foregroundStyle(.secondary)
                }
            }
        } footer: {
            SeriesTagRow {
                MangaSourceLinkBadge(series: series)
                ForEach(full.genres.prefix(5), id: \.self) { SeriesTagChip(title: $0.label) }
            }
        }
        .contentShape(Rectangle())
        .onAppear { account.needDetails(series) }
    }
}

/// Your MangaBaka status when the series is in your library; otherwise its
/// score and publication status.
struct MangaBakaStatusLine: View {
    @EnvironmentObject private var account: MangaBakaStore
    let series: MangaBakaSeries
    var body: some View {
        if let entry = account.entries[series.id] {
            HStack(spacing: 4) {
                ReadingStatusLabel(state: entry.state)
                if let chapter = entry.chapter, chapter > 0 {
                    Text("· Ch. " + chapter.formatted()).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.accessibilityIdentifier("mangabaka-library-status-\(series.id)")
        } else {
            MangaBakaSeriesFacts(series: series)
        }
    }
}

/// Year, chapters and content rating on one line, leaving out what isn't known.
struct MangaBakaFactsLine: View {
    let series: MangaBakaSeries
    var body: some View {
        let parts = [series.year.map(String.init), series.totalChapters.map { $0.formatted() + " ch." },
                     series.contentRating.flatMap { $0.isEmpty ? nil : $0.capitalized }].compactMap { $0 }
        Text(parts.isEmpty ? " " : parts.joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
    }
}

/// The list-row cover width for a page, from My Library's display options.
extension PosterPreferences {
    func seriesRowWidth(in available: CGFloat, accessible: Bool) -> CGFloat {
        CGFloat(LibraryArtworkSizing.listWidth(preferred: listWidth, availableWidth: Double(max(0, available)), accessible: accessible))
    }
}

// MARK: Anime inside a link

/// An anime card whose whole surface is one link (search, mixed Explore grids).
/// Genres are labels here; Explore's own anime grid keeps them as buttons.
struct AnimeGridCard: View {
    let anime: Anime
    var badgeStyle: AnimePosterBadgeStyle = .tile
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SeriesCardCover { AnimePoster(anime: anime, cornerRadius: 0, badgeStyle: badgeStyle) }
            SeriesCardInfo(title: anime.displayTitle) { detail in
                DiscoveryLibraryBadge(anime: anime)
                if detail.detailLines > 1 { AnimeFactsLine(anime: anime) }
            }
            SeriesCardChips {
                SeriesTagRow { ForEach((anime.genres ?? []).prefix(4), id: \.self) { SeriesTagChip(title: $0) } }
            }
        }
        .seriesCardChrome()
    }
}

/// An anime list row whose whole surface is one link.
struct AnimeListRowContent: View {
    let anime: Anime
    var posterWidth: CGFloat = 100
    var body: some View {
        SeriesListRow(posterWidth: posterWidth) {
            SeriesRowContent(title: anime.displayTitle, posterWidth: posterWidth) {
                AnimePoster(anime: anime, cornerRadius: 0)
            } details: {
                DiscoveryLibraryBadge(anime: anime)
                AnimeFactsLine(anime: anime)
            }
        } footer: {
            SeriesTagRow { ForEach((anime.genres ?? []).prefix(5), id: \.self) { SeriesTagChip(title: $0) } }
        }
    }
}

// MARK: Installed sources

extension SourceManga {
    /// The extension's genres, split from its comma-separated list.
    var genreNames: [String] {
        genre.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var creditLine: String? {
        let names = [author, artist].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let unique = names.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return unique.isEmpty ? nil : unique.joined(separator: ", ")
    }
}

/// A title from an installed source in a grid, with the title under the cover
/// like every other card.
struct MangaTitleCard: View {
    let title: MangaTitleReference
    let saved: Bool
    var linked = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SeriesCardCover { GeometryReader { MangaCover(title: title, width: $0.size.width) } }
                .overlay(alignment: .topLeading) { SavedMark(saved: saved, linked: linked).padding(7) }
            SeriesCardInfo(title: title.manga.title) { detail in
                SourceStatusLine(source: title.source.name, status: title.manga.publicationStatus)
                if detail.detailLines > 1 {
                    Text(title.manga.creditLine ?? " ").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .seriesCardChrome()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.manga.title + (saved ? ", saved" : "") + (linked ? ", linked to MangaBaka" : ""))
        .accessibilityValue("\(title.source.name), publication status: \(title.manga.publicationStatus.label)")
    }
}

/// A title from an installed source in a list.
struct MangaTitleRow: View {
    let title: MangaTitleReference
    let saved: Bool
    var linked = false
    var posterWidth: CGFloat = 100
    var body: some View {
        SeriesListRow(posterWidth: posterWidth) {
            SeriesRowContent(title: title.manga.title, posterWidth: posterWidth, reservesFooter: false) {
                MangaCover(title: title, width: posterWidth)
                    .overlay(alignment: .topLeading) { SavedMark(saved: saved, linked: linked).padding(6) }
            } details: {
                SourceStatusLine(source: title.source.name, status: title.manga.publicationStatus)
                Text(title.manga.creditLine ?? " ").font(.caption).foregroundStyle(.secondary)
                Text(title.manga.genreNames.prefix(4).joined(separator: " · ").ifEmpty(" "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.manga.title + (saved ? ", saved" : "") + (linked ? ", linked to MangaBaka" : ""))
        .accessibilityValue("\(title.source.name), publication status: \(title.manga.publicationStatus.label)")
    }
}

/// Marks a title saved on this device, and beside it one linked to MangaBaka,
/// in the colour every other link cue has.
struct SavedMark: View {
    let saved: Bool
    var linked = false
    var body: some View {
        HStack(spacing: 4) {
            if saved { mark("bookmark.fill", MangaStyle.accent) }
            if linked { mark("link", LinkStyle.tint) }
        }.accessibilityHidden(true)
    }
    private func mark(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
            .frame(width: 24, height: 24).background(color, in: Circle()).shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
