import Foundation

public enum AnimeSeriesStyle: String, CaseIterable, Identifiable, Sendable {
    case cinematic, classic
    public static let storageKey = "series.appearance.style.v1"
    public var id: String { rawValue }
    public var title: String { self == .cinematic ? "Cinematic" : "Classic AniList" }
    public init(preference: String) { self = Self(rawValue: preference) ?? .cinematic }
}

/// Artwork choices never change the series layout or account metadata.
public struct SeriesArtworkPreferences: Equatable, Sendable {
    public static let logoKey = "series.artwork.anilist-logo-fallback.v1"
    public static let bannerKey = "series.artwork.anilist-banner-fallback.v1"
    public static let posterKey = "series.artwork.anilist-poster-fallback.v1"
    public var logo: Bool
    public var banner: Bool
    public var poster: Bool
    public init(logo: Bool = false, banner: Bool = false, poster: Bool = false) {
        self.logo = logo; self.banner = banner; self.poster = poster
    }
    public func bannerURL(artwork: SeriesArtwork, anime: Anime) -> URL? {
        artwork.backdrop ?? (banner ? anime.bannerImage.flatMap(URL.init(string:)) ?? anime.coverURL : nil)
    }
    public func posterURL(artwork: SeriesArtwork, anime: Anime) -> URL? {
        artwork.poster ?? (poster ? anime.coverURL : nil)
    }
    public func spotlightURL(artwork: SeriesArtwork, anime: Anime, landscape: Bool) -> URL? {
        // Ordinary posters may have a title printed into their pixels. Keep
        // them for series cards; Spotlight uses a separate textless collection.
        let clean = landscape ? artwork.spotlightBackdrop ?? artwork.spotlightPoster : artwork.spotlightPoster ?? artwork.spotlightBackdrop
        let repaired = artwork.poster.flatMap { original -> URL? in
            let replacement = SeriesArtworkQuality.spotlight(original)
            return replacement != original && replacement?.host == "image.tmdb.org" ? replacement : nil
        }
        let resolved = clean ?? repaired ?? artwork.backdrop
        let cover = poster ? anime.coverURL : nil
        let backdrop = banner ? anime.bannerImage.flatMap(URL.init(string:)) : nil
        return SeriesArtworkQuality.spotlight(resolved ?? (landscape ? backdrop ?? cover : cover ?? backdrop))
    }
}

/// Only confirmed missing cinematic assets use the series cover/title treatment.
/// Existing banners/logos and the independent source preferences stay intact.
public struct CinematicArtworkPresentation: Equatable, Sendable {
    public let banner: URL?
    public let poster: URL?
    public let blurredCover: Bool
    public let textTitle: Bool
    public init(artwork: SeriesArtwork, anime: Anime, preferences: SeriesArtworkPreferences = .init(), resolved: Bool = true) {
        let existingBanner = preferences.bannerURL(artwork: artwork, anime: anime)
        let missingAssets = resolved && (artwork.backdrop == nil || artwork.logo == nil)
        let cover = artwork.poster ?? anime.coverURL
        blurredCover = resolved && existingBanner == nil && cover != nil
        banner = existingBanner ?? (blurredCover ? cover : nil)
        poster = preferences.posterURL(artwork: artwork, anime: anime) ?? (missingAssets ? cover : nil)
        textTitle = resolved && artwork.logo == nil
    }
}

public struct SeriesMoreInfoPreferences: Equatable, Sendable {
    public static let storageKey = "series.more-info.layout.v1"
    public static let defaults: [SeriesDetailSection] = [.information, .related, .news, .artwork, .links]
    public static let sections = defaults + [.reviews, .trailer]
    private struct Saved: Codable { let order: [String]; let hidden: [String] }
    public private(set) var order: [SeriesDetailSection]
    public private(set) var hidden: Set<SeriesDetailSection>
    public var visible: [SeriesDetailSection] { order.filter { !hidden.contains($0) } }
    public init(saved: String = "") {
        let data = Data(saved.utf8.prefix(16_385))
        let value = data.count <= 16_384 ? (try? JSONDecoder().decode(Saved.self, from: data)) : nil
        var seen = Set<SeriesDetailSection>()
        order = (value?.order ?? []).compactMap(SeriesDetailSection.init(rawValue:)).filter {
            Self.sections.contains($0) && seen.insert($0).inserted
        }
        order += Self.sections.filter { seen.insert($0).inserted }
        hidden = value.map { Set($0.hidden.compactMap(SeriesDetailSection.init(rawValue:))).intersection(Self.sections) } ?? [.reviews, .trailer]
    }
    public var saved: String {
        let value = Saved(order: order.map(\.rawValue), hidden: hidden.map(\.rawValue).sorted())
        return (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
    public mutating func setVisible(_ section: SeriesDetailSection, _ visible: Bool) {
        guard order.contains(section) else { return }
        if visible { hidden.remove(section) } else { hidden.insert(section) }
    }
    public mutating func move(fromOffsets offsets: IndexSet, toOffset target: Int) {
        guard !offsets.isEmpty, offsets.allSatisfy({ order.indices.contains($0) }), (0...order.count).contains(target) else { return }
        let moving = offsets.map { order[$0] }
        var rest = order.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: target - offsets.filter { $0 < target }.count)
        order = rest
    }
}

/// Titles per row in My Library's grids (All, Anime, Manga & Novels).
/// A preferred count of 0 is Automatic: as many covers as the Grid cover size fits.
public enum LibraryGridLayout {
    public static let spacing = 14.0
    public static let compactRange = 2...5
    public static let regularRange = 3...10
    /// The narrowest cover a chosen count may shrink to; larger text sizes keep wider covers.
    public static func smallestCard(accessible: Bool) -> Double { accessible ? 150 : 64 }

    public static func range(regular: Bool) -> ClosedRange<Int> { regular ? regularRange : compactRange }

    /// The same count SwiftUI's adaptive grid gave before columns could be chosen.
    public static func automatic(width: Double, minimum: Double, accessible: Bool) -> Int {
        let target = LibraryArtworkSizing.gridMinimum(preferred: minimum, accessible: accessible)
        return max(1, Int(((width + spacing) / (target + spacing)).rounded(.down)))
    }

    public static func columns(width: Double, preferred: Int, regular: Bool, minimum: Double = 140, accessible: Bool = false) -> Int {
        guard width.isFinite, width > 0 else { return regular ? 4 : 2 }
        guard preferred > 0 else { return automatic(width: width, minimum: minimum, accessible: accessible) }
        let range = range(regular: regular)
        let chosen = min(max(preferred, range.lowerBound), range.upperBound)
        let fits = max(1, Int(((width + spacing) / (smallestCard(accessible: accessible) + spacing)).rounded(.down)))
        return min(chosen, fits)
    }

    public static func cardWidth(width: Double, columns: Int) -> Double {
        let count = Double(max(1, columns))
        return max(1, (width - spacing * (count - 1)) / count)
    }

    /// One step per pinch: spreading fingers shows fewer, larger covers.
    public static func pinched(from columns: Int, magnification: Double, regular: Bool) -> Int? {
        let next = magnification > 1.15 ? columns - 1 : magnification < 0.87 ? columns + 1 : columns
        guard next != columns, range(regular: regular).contains(next) else { return nil }
        return next
    }
}

public enum LibraryArtworkSizing {
    public static func gridMinimum(preferred: Double = 140, accessible: Bool) -> Double {
        let value = preferred.isFinite ? min(260, max(100, preferred)) : 140
        return accessible ? max(190, value) : value
    }
    public static func listWidth(preferred: Double, availableWidth: Double, accessible: Bool) -> Double {
        PosterLayout.listWidth(preferred: accessible ? min(100, preferred) : preferred, availableWidth: availableWidth)
    }
}
