import SwiftUI
import AnimeCore

// Explore in the Spotlight look: what its anime page and its manga page share.

/// What a page tells the header standing over it.
struct ExplorePageState: Equatable {
    var accent: PosterAccent?
    /// The page's text has reached the header.
    var passed = false
    /// One large picture is under the header.
    var hasPicture = false
}

/// The color each page had last, so it opens with it before its catalog is read.
enum ExplorePageColor {
    static let anime = "explore.pageColor.anime.v1", reading = "explore.pageColor.reading.v1"
    static func fill(_ accent: PosterAccent?, remembered: String, takesColor: Bool, dark: Bool) -> Color {
        guard takesColor, let color = accent ?? PosterAccent(hex: remembered) else { return Theme.background }
        return color.pageTint(dark: dark).color
    }
}

/// Explore's two catalogs, named in its header. The one on screen is bright.
struct ExploreCatalogSwitch: View {
    let mode: String
    let change: () -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            words(.title3, reading: "Manga & Novels")
            words(.headline, reading: "Manga & Novels")
            words(.headline, reading: "Manga")
        }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .contain).accessibilityIdentifier("explore-media-switch")
    }
    private func words(_ font: Font, reading: String) -> some View {
        HStack(spacing: 16) {
            word("Anime", value: "anime", font: font)
            word(reading, value: "written", font: font)
        }
    }
    private func word(_ title: String, value: String, font: Font) -> some View {
        let selected = mode == value
        return Button { if !selected { change() } } label: {
            Text(title).font(font.weight(.bold)).foregroundStyle(.primary.opacity(selected ? 1 : 0.6)).lineLimit(1).fixedSize()
                .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(value == "written" ? "Manga & Novels" : title)
            .accessibilityAddTraits(selected ? [.isSelected, .isHeader] : []).accessibilityIdentifier("explore-media-" + value)
    }
}

// MARK: Actions on a show

/// Adding a show to the library and playing it, from anywhere on a page.
struct ShowActions {
    let track: @MainActor (Anime) -> Void
    let watch: @MainActor (Anime) -> Void
}
private struct ShowActionsKey: EnvironmentKey { static let defaultValue: ShowActions? = nil }
extension EnvironmentValues {
    var showActions: ShowActions? {
        get { self[ShowActionsKey.self] }
        set { self[ShowActionsKey.self] = newValue }
    }
}
/// One set of sheets for a whole page, instead of one for every cover on it.
private struct ShowActionSheets: ViewModifier {
    @EnvironmentObject private var store: AppStore
    @State private var tracking: Anime?
    @State private var watching: Anime?
    @State private var settings = false
    func body(content: Content) -> some View {
        content.environment(\.showActions, ShowActions(track: { show in if store.isSignedIn { tracking = show } else { settings = true } }, watch: { watching = $0 }))
            .sheet(item: $tracking) { TrackingEditorView(anime: $0, entry: store.entry(for: $0.id)) }
            .sheet(item: $watching) { WatchAnimeView(anime: $0) }
            .appSettingsSheet(isPresented: $settings)
    }
}
extension View { func showActionSheets() -> some View { modifier(ShowActionSheets()) } }

/// Adds a show to the library, or opens its entry once it is there.
struct ShowLibraryButton: View {
    let anime: Anime
    var size: CGFloat = 44
    var onArtwork = false
    var identifier: String? = nil
    @EnvironmentObject private var store: AppStore
    @Environment(\.showActions) private var actions
    var body: some View {
        let listed = store.entry(for: anime.id) != nil
        Button { actions?.track(anime) } label: {
            SpotlightRound(symbol: listed ? "checkmark" : "plus", size: size, onArtwork: onArtwork)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .disabled((store.isSignedIn && store.loadingLibrary && !listed) || store.savingMedia.contains(anime.id))
            .accessibilityLabel(listed ? "Edit \(anime.displayTitle) in library" : "Add \(anime.displayTitle) to library")
            .accessibilityIdentifier(ifPresent: identifier)
    }
}

/// What a long press on a show offers.
struct ShowMenu: View {
    let anime: Anime
    @EnvironmentObject private var store: AppStore
    @Environment(\.showActions) private var actions
    @Environment(\.stackNavigator) private var navigator
    var body: some View {
        if let actions {
            if !AnimePremiere.defersEpisodes(for: anime) { Button("Watch", systemImage: "play.fill") { actions.watch(anime) } }
            let listed = store.entry(for: anime.id) != nil
            Button(listed ? "Edit in library" : "Add to library", systemImage: listed ? "slider.horizontal.3" : "plus") { actions.track(anime) }
        }
        if let genres = anime.genres, !genres.isEmpty {
            Menu("More like this", systemImage: "theatermasks") {
                ForEach(genres, id: \.self) { genre in Button(genre) { navigator?.openGenre(genre) } }
            }
        }
    }
}

// MARK: Shows

/// English audio is out for this show.
struct ShowDubTag: View {
    var onArtwork = false
    var body: some View {
        Text("DUB").font(.system(size: 11, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 2.5)
            .foregroundStyle(onArtwork ? Color.white : Color.primary)
            .background((onArtwork ? Color.white : Color.primary).opacity(0.2), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .accessibilityLabel("English dub available")
    }
}

/// A rating out of ten, with its star.
struct SpotlightRating: View {
    let score: Double
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill").font(.caption2).foregroundStyle(Spotlight.star).accessibilityHidden(true)
            Text(score, format: .number.precision(.fractionLength(1))).monospacedDigit().fixedSize()
        }.accessibilityElement(children: .ignore).accessibilityLabel("Rated \(score.formatted(.number.precision(.fractionLength(1)))) out of 10")
    }
}

/// The line under a show's title: airing now, its rating, and an English dub.
struct ShowFacts: View {
    let anime: Anime
    @EnvironmentObject private var dubs: ExploreDubStore
    var body: some View {
        HStack(spacing: 6) {
            if anime.isCurrentlyAiring {
                Circle().fill(Spotlight.finished).frame(width: 7, height: 7).accessibilityElement().accessibilityLabel("Currently airing")
            }
            if let score = anime.averageScore { SpotlightRating(score: Double(score) / 10) }
            if dubs.progress(for: anime)?.hasAvailableDub == true { ShowDubTag() }
        }.font(.footnote).foregroundStyle(.secondary).lineLimit(1)
    }
}

/// This title is in the library already.
struct SpotlightLibraryMark: View {
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.black.opacity(0.8))
            .frame(width: 24, height: 24).background(Color(red: 0.49, green: 0.88, blue: 0.64), in: Circle())
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1).accessibilityLabel("In your library")
    }
}

/// A title and its line, as tall as if the title took two lines, so covers in
/// one row keep the same height.
struct SpotlightTileText<Facts: View>: View {
    let title: String
    @ViewBuilder let facts: () -> Facts
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 4) { Text("A\nA").font(.footnote.weight(.semibold)); Text("A").font(.footnote).padding(.vertical, 1) }.hidden()
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                facts()
            }
        }.frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A show in a row of covers.
struct ShowTile: View {
    let anime: Anime
    let width: CGFloat
    @EnvironmentObject private var store: AppStore
    var body: some View {
        AnimeLink(id: anime.id, preview: anime) {
            VStack(alignment: .leading, spacing: 9) {
                HomeCover(artwork: .anime(anime), width: width)
                    .overlay(alignment: .topTrailing) { if store.entry(for: anime.id) != nil { SpotlightLibraryMark().padding(7) } }
                SpotlightTileText(title: anime.displayTitle) { ShowFacts(anime: anime) }
            }.frame(width: width, alignment: .leading).foregroundStyle(.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { ShowMenu(anime: anime) }.accessibilityIdentifier("explore-shelf-entry-\(anime.id)")
    }
}

/// Covers on their way: the same shape, so nothing moves when they arrive.
struct SpotlightShelfPlaceholder: View {
    let width: CGFloat
    var body: some View {
        HomeShelf {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 9) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Spotlight.panel).frame(width: width, height: width * 1.45)
                    SpotlightTileText(title: " ") { Text(" ") }
                        .overlay(alignment: .topLeading) { Capsule().fill(Spotlight.panel).frame(width: width * 0.8, height: 11).padding(.top, 4) }
                }.frame(width: width, alignment: .leading)
            }
        }.scrollDisabled(true).allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel("Loading")
    }
}

// MARK: Dates

enum SpotlightDate {
    /// "Tonight, 9:30 PM", "Tomorrow, 1:00 AM", "Friday, 9:30 PM", "January 4, 9:30 PM".
    static func airing(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current, time = ", " + date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return (calendar.component(.hour, from: date) >= 17 ? "Tonight" : "Today") + time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return "Tomorrow" + time }
        return (date.timeIntervalSince(now) < 6 * 86400 ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.month(.wide).day())) + time
    }
    /// "today", "tomorrow", "in 11 days", "in 3 months".
    static func wait(until date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days <= 0 { return "today" }
        if days == 1 { return "tomorrow" }
        if days < 60 { return "in \(days) days" }
        return "in \(days / 30) months"
    }
}

// MARK: Words

/// One color for each genre, on every page that names it.
enum GenreColor {
    private static let known: [String: UInt32] = [
        "action": 0xFF9F55, "adventure": 0x8FD3FF, "comedy": 0xFFD84D, "drama": 0xFF9AB0, "fantasy": 0xC5A5FF, "horror": 0xFF7D74, "mystery": 0x8FB8FF,
        "romance": 0xFF9AC8, "sci-fi": 0x6FE8D2, "slice of life": 0xA8E58A, "sports": 0xFFBE6B, "supernatural": 0xB9A2FF, "psychological": 0x9FC2D8,
        "thriller": 0xFF9B8A, "mecha": 0xB8C4D6, "music": 0xF7A6E0, "mahou shoujo": 0xFFB3D9, "ecchi": 0xFFA8A0, "isekai": 0x8FB8FF, "dungeons": 0xFFD84D,
        "villainess": 0xFF9AB0, "cooking": 0xA8E58A, "historical": 0xE6C68F, "school life": 0xA8E58A, "martial arts": 0xFFB27A, "tragedy": 0xA9B7E8]
    private static let others: [UInt32] = [0xFF9F55, 0xFFD84D, 0xFF9AB0, 0xC5A5FF, 0x8FB8FF, 0x6FE8D2, 0xA8E58A, 0xFFBE6B]
    private static func ink(_ name: String, at index: Int, _ share: Double) -> UIColor {
        let value = known[name.lowercased()] ?? others[index % others.count]
        func part(_ shift: UInt32) -> CGFloat { CGFloat(Double(value >> shift & 255) / 255 * share) }
        return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1)
    }
    /// The same color as a filled area under white words.
    static func tile(_ name: String, at index: Int = 0) -> Color { Color(uiColor: ink(name, at: index, 0.44)) }
    static func color(_ name: String, at index: Int = 0) -> Color {
        func ink(_ share: Double) -> UIColor { Self.ink(name, at: index, share) }
        // On a light page the same color, dark enough to read.
        return Theme.adaptive(light: ink(0.52), dark: ink(1))
    }
}

/// A genre as a large word in its own color.
struct SpotlightWord: View {
    let title: String
    var color: Color = .primary
    var size: CGFloat = 25
    var body: some View {
        Text(title).wideText(size, relativeTo: .title2).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            .frame(minHeight: 44).padding(.trailing, 10).contentShape(Rectangle())
    }
}
