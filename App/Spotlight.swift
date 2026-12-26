import SwiftUI
import UIKit
import AnimeCore

// The look Home, Explore and Downloads share: one large picture on top, a page
// in that picture's color, wide headings, and plain rows under hairlines.

enum Spotlight {
    static let margin: CGFloat = 20
    /// Between two sections of a page.
    static let gap: CGFloat = 38
    static let line = Color.primary.opacity(0.13)
    /// Filled areas on a page that has a color of its own.
    static let panel = Color.primary.opacity(0.10)
    static let star = Color(red: 1, green: 0.82, blue: 0.40)
    static let time = Theme.adaptive(light: UIColor(red: 0.55, green: 0.36, blue: 0, alpha: 1), dark: UIColor(red: 1, green: 0.85, blue: 0.30, alpha: 1))
    private static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        func ink(_ value: UInt32) -> UIColor {
            UIColor(red: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
        }
        return Theme.adaptive(light: ink(light), dark: ink(dark))
    }
    // One color for each thing the figures count, wherever it is counted.
    static let watching = color(0xB07A00, 0xFFD84D)
    static let reading = color(0x7A4FD6, 0xC5A5FF)
    static let planned = color(0x2F6FD6, 0x8FB8FF)
    static let finished = color(0x1F8F4E, 0x7EE0A3)
    static let episodes = color(0xB8652F, 0xD08A5A)
    static let chapters = color(0x2A78D6, 0x3987E5)
    /// The header's own height, below the status bar.
    static let header: CGFloat = 52
    /// The page's color changing with its picture.
    static func change(_ reduced: Bool) -> Animation { .easeInOut(duration: reduced ? 0.15 : 0.5) }
}

private struct PanelFillKey: EnvironmentKey { static let defaultValue: Color? = nil }
extension EnvironmentValues {
    /// What panels are filled with. Nil is the theme's surface; a page with a
    /// color of its own asks for a see-through one.
    var panelFill: Color? {
        get { self[PanelFillKey.self] }
        set { self[PanelFillKey.self] = newValue }
    }
}

/// A filled area in whatever this page uses for one.
private struct PanelBackground: ViewModifier {
    @Environment(\.panelFill) private var fill
    let radius: CGFloat
    func body(content: Content) -> some View { content.background(fill ?? Theme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous)) }
}
extension View { func panelBackground(_ radius: CGFloat = 20) -> some View { modifier(PanelBackground(radius: radius)) } }

// MARK: Type

/// Wide, heavy type for titles and headings, and narrow figures. Both follow
/// the device's text size.
private struct SpotlightType: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight, width: Font.Width, tracking: CGFloat
    init(_ size: CGFloat, weight: Font.Weight, width: Font.Width, tracking: CGFloat, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight; self.width = width; self.tracking = tracking
    }
    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight).width(width)).tracking(size * tracking)
    }
}
extension View {
    func wideText(_ size: CGFloat, weight: Font.Weight = .heavy, relativeTo style: Font.TextStyle = .title3) -> some View {
        modifier(SpotlightType(size, weight: weight, width: .expanded, tracking: -0.018, relativeTo: style))
    }
    func narrowText(_ size: CGFloat, weight: Font.Weight = .bold, relativeTo style: Font.TextStyle = .title) -> some View {
        modifier(SpotlightType(size, weight: weight, width: .condensed, tracking: -0.005, relativeTo: style))
    }
}

// MARK: Headings, chips and buttons

/// "See all" and its kind, beside a heading.
struct SpotlightLink: View {
    let title: String
    var body: some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1).fixedSize()
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
    }
}

struct SpotlightChip: View {
    let title: String
    var symbol: String? = nil
    /// The symbol's own color.
    var tint: Color? = nil
    var selected = false
    var opensMenu = false
    var body: some View {
        HStack(spacing: 7) {
            if let symbol { Image(systemName: symbol).imageScale(.small).foregroundStyle(selected ? AnyShapeStyle(.foreground) : AnyShapeStyle(tint ?? .primary)) }
            Text(title).lineLimit(1)
            if opensMenu { Image(systemName: "chevron.down").font(.caption2.weight(.bold)).accessibilityHidden(true) }
        }.font(.subheadline.weight(.semibold)).padding(.horizontal, 15).frame(minHeight: 44)
            .foregroundStyle(selected ? Color(uiColor: .systemBackground) : Color.primary)
            .background(selected ? Color.primary : Spotlight.panel, in: Capsule()).contentShape(Capsule())
    }
}

/// The main action on the picture: a wide pill in the accent color.
struct SpotlightPill: View {
    let title: String
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol) }
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
        }.font(.callout.weight(.bold)).foregroundStyle(Theme.onAccent).padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 50).background(Theme.accent, in: Capsule()).contentShape(Capsule())
    }
}

/// A round action beside the pill, or on a picture.
struct SpotlightRound: View {
    let symbol: String
    var size: CGFloat = 50
    /// On a picture it needs its own dark ground.
    var onArtwork = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(onArtwork ? Color.white : Color.primary)
            .frame(width: size, height: size)
            .background { if onArtwork { SpotlightGlass(shape: Circle()) } else { Circle().fill(Color.primary.opacity(0.16)) } }
            .contentShape(Circle())
    }
}

/// Dark glass under a button on a picture: it blurs what is behind it, so a
/// title scrolling past never mixes with the button's own words.
struct SpotlightGlass<Glass: InsettableShape>: View {
    let shape: Glass
    var body: some View {
        shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            .overlay { shape.fill(.black.opacity(0.35)) }
            .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 1) }
    }
}

/// The quiet wide button that ends a page: "Edit Home", "Customize Explore".
struct SpotlightFootButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 48).background(Spotlight.panel, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}

/// Four numbers in a row, and the counts of the last seven days.
struct SpotlightFigure: View {
    let value: Int
    let label: String
    let color: Color
    var size: CGFloat = 52
    /// The label follows the number on its line instead of standing under it.
    var inline = false
    var body: some View {
        Group {
            if inline { HStack(alignment: .firstTextBaseline, spacing: 8) { number; name } }
            else { VStack(alignment: .leading, spacing: 2) { number; name } }
        }.accessibilityElement(children: .combine)
    }
    private var number: some View { Text(value, format: .number.grouping(.never)).narrowText(size, relativeTo: .largeTitle).lineLimit(1).minimumScaleFactor(0.5) }
    private var name: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(label).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

// MARK: Colors from pictures

/// The color a title is known by. Found once, then kept for the session.
@MainActor enum SpotlightColor {
    private static var known: [String: PosterAccent] = [:]
    static func remembered(_ artwork: HomeArtwork) -> PosterAccent? { artwork.accent ?? known[artwork.key] }
    static func find(_ artwork: HomeArtwork, extensions: MangaExtensionStore) async -> PosterAccent? {
        if let accent = remembered(artwork) { return accent }
        let found: PosterAccent?
        switch artwork {
        case .anime(let anime): found = await PosterColor.accent(for: anime)
        case .source(let title): found = await CoverPalette.shared.color(for: title, extensions: extensions)
        case .series(let series):
            guard let url = series.coverURL, let bitmap = try? await ArtworkPipeline.shared.image(at: url, pixels: 128) else { return nil }
            found = PosterColor.dominant(bitmap.image)
        }
        if let found, found != .fallback { known[artwork.key] = found }
        return found
    }
}
extension HomeArtwork {
    var key: String {
        switch self {
        case .anime(let anime): return "anime-\(anime.id)"
        case .source(let title): return "source-" + title.id
        case .series(let series): return "series-\(series.id)"
        }
    }
}

// MARK: The picture

/// How tall the text of each title on the picture is, so the one swiped to is
/// right from the start.
///
/// A height measured during layout must never start another layout of the text it
/// came from. While a sheet opened, that went round forever and froze AniNext, so
/// the texts don't follow these, and a change waits until the layout is done.
@MainActor private final class SpotlightTexts: ObservableObject {
    @Published private(set) var heights: [String: CGFloat] = [:]
    private var waiting: [String: CGFloat] = [:]
    /// The text is under the header now. The page's own copy can be left wrong
    /// by a placeholder that was going away while the picture appeared.
    var under = false
    func note(_ id: String, _ height: CGFloat) {
        let height = height.rounded(.up)
        guard height > 0, abs(height - (waiting[id] ?? heights[id] ?? 0)) > 1 else { return }
        // The first one counts at once, so nothing moves after the page appears.
        if heights[id] == nil { heights[id] = height; return }
        let starts = waiting.isEmpty
        waiting[id] = height
        if starts { Task { heights.merge(waiting) { _, new in new }; waiting = [:] } }
    }
}

/// What is placed by the height of a title's text, drawn again without the rest.
private struct SpotlightTextHeight<Content: View>: View {
    @ObservedObject var texts: SpotlightTexts
    let id: String?
    @ViewBuilder let content: (CGFloat) -> Content
    var body: some View { content(id.flatMap { texts.heights[$0] } ?? 230) }
}

/// The part of the screen a page has, and how tall its picture is.
struct SpotlightViewport: Equatable {
    var width: CGFloat = 0
    /// The whole screen or window, counted from the very top.
    var height: CGFloat = 0
    /// The status bar.
    var top: CGFloat = 0
    init() {}
    init(_ geometry: GeometryProxy) {
        width = geometry.size.width; top = geometry.safeAreaInsets.top
        height = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
    }
    var isWide: Bool { width >= 640 }
    /// Text on the picture lines up with the page below it, which stops growing
    /// at `HomeView.maximumWidth`.
    var inset: CGFloat { max(Spotlight.margin, (width - HomeView.maximumWidth) / 2 + Spotlight.margin) }
    func picture(_ share: CGFloat) -> CGFloat {
        isWide ? min(660, max(360, height * share * 0.78)) : min(760, max(400, height * share))
    }
    /// A manga or novel cover beside the text on a wide page.
    var standingCover: CGFloat { min(300, width * 0.36) }
    /// No taller than that cover needs, so it stands as far under the header
    /// wherever the header is.
    func fittingCover(_ height: CGFloat) -> CGFloat {
        isWide ? min(height, top + Spotlight.header + standingCover * 1.45 + 78) : height
    }
}

/// The page that has all of the picture's titles.
struct SpotlightMore {
    let label: String
    let action: () -> Void
}

/// One title in the picture on top of a page.
struct SpotlightTitle: Identifiable {
    let id: String
    let artwork: HomeArtwork
    let title: String
}

@MainActor private enum SpotlightPictures {
    /// Which picture each show uses, once its text-free artwork was looked up.
    static var addresses: [String: URL] = [:]
    static func key(_ anime: Anime, wide: Bool) -> String { "\(anime.id)-\(wide)" }
    /// Tests draw the page's color instead of asking the artwork services.
    static var skipsNetwork: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--ui-") } && !SpotlightPolishPreview.active
        #else
        return false
        #endif
    }
    static func address(for anime: Anime, wide: Bool, store: AppStore, preferences: SeriesArtworkPreferences, cachedOnly: Bool) async -> URL? {
        let art = cachedOnly ? await store.seriesArtwork.cachedArtwork(for: anime) : await store.seriesArtwork.spotlightArtwork(for: anime)
        guard let art else { return nil }
        let url = preferences.spotlightURL(artwork: art, anime: anime, landscape: wide)
        if let url { addresses[key(anime, wide: wide)] = url }
        return url
    }
    /// Reads the next pictures ahead, so choosing one shows it at once.
    static func warm(_ artwork: HomeArtwork, wide: Bool, pixels: Int, store: AppStore, preferences: SeriesArtworkPreferences) async {
        guard case .anime(let anime) = artwork, !skipsNetwork else { return }
        guard let url = await address(for: anime, wide: wide, store: store, preferences: preferences, cachedOnly: false) else { return }
        _ = try? await ArtworkPipeline.shared.image(at: url, pixels: pixels)
    }
}

/// A title's artwork filling the top of the page: for a show, a picture without
/// text when there is one; otherwise the cover.
private struct SpotlightPicture: View {
    let artwork: HomeArtwork
    let size: CGSize
    /// Only the title's color: its cover stands in front.
    var plain = false
    @EnvironmentObject private var store: AppStore
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SeriesArtworkPreferences.bannerKey) private var bannerFallback = false
    @AppStorage(SeriesArtworkPreferences.posterKey) private var posterFallback = false
    @State private var picture: CGImage?
    /// The saved artwork was looked at, so the cover may stand in.
    @State private var checked = false
    private var wide: Bool { size.width > size.height * 1.15 }
    private var pixels: Int { ArtworkSizing.pixelLimit(points: Double(max(size.width, size.height)), scale: Double(displayScale)) }
    private var shown: CGImage? {
        if let picture { return picture }
        guard case .anime(let anime) = artwork, let url = SpotlightPictures.addresses[SpotlightPictures.key(anime, wide: wide)] else { return nil }
        return ArtworkPipeline.shared.remembered(url, pixels: pixels)
    }
    var body: some View {
        let shown = self.shown
        ZStack(alignment: .top) {
            (SpotlightColor.remembered(artwork) ?? .fallback).backdrop.color
            if let shown {
                fill(shown).transition(.opacity)
            } else if !plain, checked || !artwork.isAnime { cover.transition(.opacity) }
        }.frame(width: size.width, height: size.height, alignment: .top).clipped()
            .task(id: "\(artwork.key)-\(wide)-\(bannerFallback)-\(posterFallback)") { await load() }
    }
    @ViewBuilder private func fill(_ image: CGImage) -> some View {
        if wide && image.height > image.width { beside }
        else {
            Image(decorative: image, scale: displayScale).resizable().scaledToFill()
                .frame(width: size.width, height: size.height, alignment: wide ? .center : .top).clipped()
        }
    }
    /// The cover, large enough to fill the picture's height or width.
    @ViewBuilder private var cover: some View {
        if wide { beside }
        else { HomeCover(artwork: artwork, width: max(size.width, size.height / 1.45), cornerRadius: 0, full: true).frame(width: size.width, height: size.height, alignment: .top).clipped() }
    }
    /// A tall cover in a wide space stands at the side, on its own color.
    private var beside: some View {
        let height = size.height * 0.62
        return HomeCover(artwork: artwork, width: height / 1.45, cornerRadius: 20, full: true).shadow(color: .black.opacity(0.4), radius: 24, y: 10)
            .padding(.trailing, size.width * 0.07).frame(width: size.width, height: size.height, alignment: .trailing)
    }
    private func load() async {
        guard case .anime(let anime) = artwork else { checked = true; return }
        guard !SpotlightPictures.skipsNetwork else { checked = true; return }
        let preferences = SeriesArtworkPreferences(banner: bannerFallback, poster: posterFallback), wide = self.wide, pixels = self.pixels
        if let url = await SpotlightPictures.address(for: anime, wide: wide, store: store, preferences: preferences, cachedOnly: true),
           let bitmap = await ArtworkPipeline.shared.cachedImage(at: url, pixels: pixels), !Task.isCancelled {
            show(bitmap.image, animated: false)
        }
        checked = true
        guard !Task.isCancelled, let url = await SpotlightPictures.address(for: anime, wide: wide, store: store, preferences: preferences, cachedOnly: false),
              let bitmap = try? await ArtworkPipeline.shared.image(at: url, pixels: pixels), !Task.isCancelled else { return }
        show(bitmap.image, animated: picture == nil)
    }
    private func show(_ image: CGImage, animated: Bool) {
        guard picture !== image else { return }
        if animated { withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.35)) { picture = image } } else { picture = image }
    }
}

/// One large picture at a time, with its title and actions over it and the
/// other titles as small covers below. Swipe, or tap a cover, to change it.
struct SpotlightHero<Open: View, Info: View>: View {
    let titles: [SpotlightTitle]
    let viewport: SpotlightViewport
    /// The picture's height, counted from the top of the screen.
    let height: CGFloat
    /// The page's color, which the picture fades into.
    let fill: Color
    let identifier: String
    @Binding var selection: String?
    /// The text has reached the header, which then needs its own ground.
    @Binding var passed: Bool
    /// Where the rest of these titles are, after the last small cover.
    var more: SpotlightMore? = nil
    /// Dots under a centered text instead of the small covers.
    var dots = false
    /// Manga and novels only have a cover, which would be soft across the whole
    /// screen: it stands in the picture at its own size. Wide pages always do this.
    var covers = false
    /// The text brings its own cover, so the picture is only the title's color.
    var besideText = false
    /// The empty part of the picture, which opens the title.
    @ViewBuilder let open: (SpotlightTitle) -> Open
    @ViewBuilder let info: (SpotlightTitle) -> Info
    @EnvironmentObject private var store: AppStore
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SeriesArtworkPreferences.bannerKey) private var bannerFallback = false
    @AppStorage(SeriesArtworkPreferences.posterKey) private var posterFallback = false
    /// Held, not observed: only the parts that are placed by a height follow it.
    @State private var texts = SpotlightTexts()

    private var current: SpotlightTitle? { titles.first { $0.id == selection } ?? titles.first }
    private var hasStrip: Bool { titles.count > 1 }
    /// From the last button to the picture's lower edge.
    private var below: CGFloat { dots ? 10 : (hasStrip ? 54 : 20) }
    private var change: Animation { Spotlight.change(reduceMotion) }

    // MARK: A cover in place of a picture

    private func stands(_ title: SpotlightTitle) -> Bool { !dots && (covers || viewport.isWide) && !title.artwork.isAnime }
    /// Beside the text where there is room, otherwise above it.
    private func coverWidth(over text: CGFloat = 230) -> CGFloat {
        let top = viewport.top + Spotlight.header
        guard viewport.isWide else { return min(viewport.width * 0.6, max(130, (height - top - below - text - 38) / 1.45)) }
        return min(viewport.standingCover, max(130, (height - top - below - 16) / 1.45))
    }
    private var textWidth: CGFloat { min(520, viewport.width - 2 * viewport.inset - coverWidth() - 30) }
    private func standingCover(_ title: SpotlightTitle, over text: CGFloat) -> some View {
        let wide = viewport.isWide
        return HomeCover(artwork: title.artwork, width: coverWidth(over: text), cornerRadius: 18, sharp: true)
            .shadow(color: .black.opacity(0.4), radius: 22, y: 10)
            .padding(.trailing, wide ? viewport.inset : 0).padding(.bottom, wide ? below : below + text + 22)
            .frame(width: max(1, viewport.width), height: height, alignment: wide ? .bottomTrailing : .bottom)
    }

    var body: some View {
        let current = self.current
        VStack(spacing: 0) {
            pager(current)
            if hasStrip { if dots { pageDots(current) } else { strip(current) } }
        }
        .background(alignment: .top) { pictures(current) }
        .background {
            SpotlightTextHeight(texts: texts, id: current?.id) { text in
                Color.clear.onGeometryChange(for: Bool.self) { [limit = Spotlight.header + 2 * viewport.top - height + below + text] proxy in
                    proxy.frame(in: .global).minY < limit
                } action: { value in
                    texts.under = value
                    if passed != value { withAnimation(.easeOut(duration: 0.2)) { passed = value } }
                }
            }.accessibilityHidden(true)
        }
        .onChange(of: passed) { _, value in if value != texts.under { passed = texts.under } }
        .accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
        // Whatever was watched or read last comes first, and is what shows until
        // another title is chosen.
        .onChange(of: titles.first?.id) { old, first in if selection == nil || selection == old { selection = first } }
        .onChange(of: titles.map(\.id)) { _, ids in if let selection, !ids.contains(selection) { self.selection = ids.first } }
        .task(id: current?.id) { await warmNeighbors() }
    }
    private func pager(_ current: SpotlightTitle?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(titles) { title in
                    let space = max(200, height - viewport.top - below)
                    VStack(alignment: .leading, spacing: 0) {
                        open(title).frame(maxWidth: .infinity, maxHeight: .infinity)
                        info(title).frame(maxWidth: viewport.isWide && !dots ? (stands(title) ? textWidth : 520) : .infinity, alignment: dots ? .center : .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [texts] value in texts.note(title.id, value) }
                            .padding(.horizontal, viewport.inset)
                    }
                    .frame(width: max(1, viewport.width), alignment: .leading)
                    .frame(minHeight: space, idealHeight: space, alignment: .bottomLeading)
                    .overlay(alignment: .bottomTrailing) {
                        if stands(title), viewport.isWide { open(title).frame(width: coverWidth(), height: coverWidth() * 1.45).padding(.trailing, viewport.inset) }
                    }
                    .accessibilityHidden(title.id != current?.id)
                }
            }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $selection, anchor: .center)
        .scrollDisabled(titles.count < 2).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .modifier(SpotlightWrap(titles: titles.map(\.id)) { id in withAnimation(AppMotion.page(reduceMotion)) { selection = id } })
    }
    private func pageDots(_ current: SpotlightTitle?) -> some View {
        let place = titles.firstIndex { $0.id == current?.id } ?? 0
        return HStack(spacing: 6) {
            ForEach(Array(titles.enumerated()), id: \.element.id) { index, _ in
                Capsule().fill(Color.primary.opacity(index == place ? 1 : 0.4)).frame(width: index == place ? 20 : 7, height: 7)
            }
        }
        .animation(change, value: place).frame(maxWidth: .infinity, minHeight: 20).padding(.top, 14)
        .accessibilityElement(children: .ignore).accessibilityLabel("Featured titles").accessibilityValue("\(place + 1) of \(titles.count)")
        .accessibilityAdjustableAction { direction in
            let next = direction == .increment ? place + 1 : place - 1
            if titles.indices.contains(next) { selection = titles[next].id }
        }
        .accessibilityIdentifier(identifier + "-dots")
    }
    private func strip(_ current: SpotlightTitle?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(titles.enumerated()), id: \.element.id) { index, title in
                        let chosen = title.id == current?.id
                        Button { withAnimation(AppMotion.page(reduceMotion)) { selection = title.id } } label: {
                            HomeCover(artwork: title.artwork, width: 60, cornerRadius: 11)
                                .overlay { if chosen { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.primary, lineWidth: 2.5) } }
                                .scaleEffect(chosen ? 1 : 0.84, anchor: .bottom).opacity(chosen ? 1 : 0.72)
                                .frame(width: chosen ? 60 : 50, height: 88, alignment: .bottom).contentShape(Rectangle())
                        }.buttonStyle(.plain).id(title.id)
                            .accessibilityLabel(title.title).accessibilityValue("\(index + 1) of \(titles.count)")
                            .accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier(identifier + "-cover-\(index)")
                    }
                    if let more {
                        Button(action: more.action) {
                            Image(systemName: "chevron.right").font(.callout.weight(.bold)).foregroundStyle(Theme.accent)
                                .frame(width: 50, height: 73).background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .frame(height: 88, alignment: .bottom).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(more.label).accessibilityIdentifier(identifier + "-more")
                    }
                }.padding(.horizontal, viewport.inset)
            }
            .onChange(of: current?.id) { _, id in if let id { withAnimation(AppMotion.page(reduceMotion)) { proxy.scrollTo(id, anchor: .center) } } }
        }.frame(height: 90).padding(.top, 18)
    }
    private func pictures(_ current: SpotlightTitle?) -> some View {
        ZStack(alignment: .top) {
            fill
            if let current {
                SpotlightPicture(artwork: current.artwork, size: CGSize(width: max(1, viewport.width), height: height), plain: stands(current) || (besideText && !viewport.isWide && !current.artwork.isAnime))
                    .id(current.id).transition(.opacity)
            }
        }
        .frame(width: max(1, viewport.width), height: height, alignment: .top)
        .animation(change, value: current?.id)
        .overlay { SpotlightTextHeight(texts: texts, id: current?.id) { text in fade(over: text).animation(change, value: text) } }
        .overlay {
            SpotlightTextHeight(texts: texts, id: current?.id) { text in
                ZStack { if let current, stands(current) { standingCover(current, over: text).id(current.id).transition(.opacity) } }.animation(change, value: current?.id)
            }
        }
        // Pulling the page down stretches the picture instead of uncovering what is behind it.
        .visualEffect { content, proxy in
            content.scaleEffect(1 + max(0, proxy.frame(in: .global).minY) / max(1, proxy.size.height), anchor: .bottom)
        }
        .padding(.top, -viewport.top)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    /// Into the page's color, dark enough behind the text for any picture.
    private func fade(over textHeight: CGFloat) -> some View {
        let text = max(0, height - below - textHeight)
        func at(_ y: CGFloat, _ amount: Double) -> Gradient.Stop { .init(color: .black.opacity(amount), location: min(1, max(0, y / max(1, height)))) }
        return fill.mask {
            LinearGradient(stops: [at(text - 150, 0), at(text - 60, 0.26), at(text - 4, 0.60), at(text + 60, 0.80), at(height - below - 30, 0.95), at(height - 6, 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
    private func warmNeighbors() async {
        guard let index = titles.firstIndex(where: { $0.id == current?.id }) else { return }
        do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        let pixels = ArtworkSizing.pixelLimit(points: Double(max(viewport.width, height)), scale: Double(displayScale))
        let preferences = SeriesArtworkPreferences(banner: bannerFallback, poster: posterFallback)
        for next in [index + 1, index - 1] where titles.indices.contains(next) {
            guard !Task.isCancelled else { return }
            await SpotlightPictures.warm(titles[next].artwork, wide: viewport.width > height * 1.15, pixels: pixels, store: store, preferences: preferences)
        }
    }
}

/// Pulling past the last title comes round to the first, and the other way too.
private struct SpotlightWrap: ViewModifier {
    let titles: [String]
    let show: (String) -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { old, new, context in
                guard old == .interacting, new != .interacting, titles.count > 1, let first = titles.first, let last = titles.last else { return }
                let place = context.geometry, x = place.contentOffset.x
                if x < -46 { show(last) } else if x + place.containerSize.width > place.contentSize.width + 46 { show(first) }
            }
        } else { content }
    }
}

/// The line over a title on the picture.
private struct SpotlightKicker: View {
    let text: String
    var body: some View { Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1) }
}

/// A show's official logo without its empty edges.
struct SpotlightLogo {
    let image: CGImage
    /// How light its paint is, from 0 to 1.
    let lightness: Double
    /// Read once, then kept for the session.
    @MainActor static var known: [Int: SpotlightLogo] = [:]
    init(_ image: CGImage) { self.image = image; lightness = Self.lightness(of: image) }
    /// White paint disappears on a light page and black paint on a dark one.
    func reads(onDark dark: Bool) -> Bool { dark ? lightness > 0.2 : lightness < 0.62 }
    /// As large as fits, in the logo's own proportions.
    func size(width: CGFloat, height: CGFloat) -> CGSize {
        let scale = min(width / CGFloat(max(1, image.width)), height / CGFloat(max(1, image.height)))
        return CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    }
    private static func lightness(of image: CGImage) -> Double {
        let width = 64, height = max(1, min(64, 64 * image.height / max(1, image.width)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return 1 }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return 1 }
        var light = 0.0, paint = 0.0
        for pixel in 0..<(width * height) {
            let at = pixel * 4
            // Each color is already multiplied by how solid the pixel is.
            light += 0.2126 * Double(data[at]) + 0.7152 * Double(data[at + 1]) + 0.0722 * Double(data[at + 2])
            paint += Double(data[at + 3])
        }
        return paint > 0 ? min(1, light / paint) : 1
    }
}

/// A show's name on the picture: its official logo when there is one that reads
/// well on the page's color, otherwise the name in text.
struct SpotlightShowText: View {
    let kicker: String?
    let show: Anime
    /// The space across.
    let width: CGFloat
    /// The title being shown, or one beside it. The others wait their turn.
    let near: Bool
    var centered = false
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var found: SpotlightLogo?
    /// The saved artwork was looked at, so the text doesn't flash before a saved logo.
    @State private var checked = false
    private var logo: SpotlightLogo? { (found ?? SpotlightLogo.known[show.id]).flatMap { $0.reads(onDark: scheme == .dark) ? $0 : nil } }
    private var pixels: Int { ArtworkSizing.pixelLimit(points: Double(max(width, 340)), scale: Double(displayScale)) }
    var body: some View {
        Group {
            if let logo {
                let size = logo.size(width: min(340, width), height: textSize.isAccessibilitySize ? 130 : 104)
                VStack(alignment: centered ? .center : .leading, spacing: 10) {
                    if let kicker { SpotlightKicker(text: kicker) }
                    Image(decorative: logo.image, scale: displayScale).resizable().frame(width: size.width, height: size.height)
                        .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0), radius: 6, y: 2)
                        .accessibilityElement().accessibilityLabel(show.displayTitle).accessibilityValue(testValue)
                }.padding(.bottom, 4).frame(maxWidth: .infinity, alignment: centered ? .center : .leading).transition(.opacity)
            } else {
                SpotlightText(kicker: kicker, title: show.displayTitle, centered: centered).opacity(checked || SpotlightPictures.skipsNetwork ? 1 : 0).transition(.opacity)
            }
        }.task(id: near) { await load() }
    }
    /// Tests ask whether the logo stands in for the text.
    private var testValue: String {
        #if DEBUG
        return SpotlightPolishPreview.active ? "Logo" : ""
        #else
        return ""
        #endif
    }
    private func load() async {
        guard near, found == nil, SpotlightLogo.known[show.id] == nil, !SpotlightPictures.skipsNetwork else { checked = checked || near; return }
        let api = store.seriesArtwork, pixels = self.pixels
        if let url = await api.cachedArtwork(for: show)?.logo, let bitmap = await ArtworkPipeline.shared.cachedImage(at: url, pixels: pixels) {
            await use(bitmap, animated: false); return
        }
        withAnimation(.easeOut(duration: 0.15)) { checked = true }
        guard !Task.isCancelled, let url = await api.spotlightArtwork(for: show).logo,
              let bitmap = try? await ArtworkPipeline.shared.image(at: url, pixels: pixels), !Task.isCancelled else { return }
        await use(bitmap, animated: true)
    }
    private func use(_ bitmap: ArtworkBitmap, animated: Bool) async {
        let logo = SpotlightLogo(await SpotlightLogoBitmap.shared.trim(bitmap).image)
        if SpotlightLogo.known.count > 24 { SpotlightLogo.known.removeAll() }
        SpotlightLogo.known[show.id] = logo
        withAnimation(animated ? .easeOut(duration: reduceMotion ? 0.12 : 0.3) : nil) { found = logo; checked = true }
    }
}

/// What stands on the picture before the text and buttons of its title.
struct SpotlightText: View {
    let kicker: String?
    let title: String
    var centered = false
    var lines = 3
    /// Long titles take a smaller size, so three lines are enough.
    private var size: CGFloat { title.count <= 16 ? 38 : (title.count <= 34 ? 32 : 26) }
    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 5) {
            if let kicker { SpotlightKicker(text: kicker) }
            Text(title).wideText(size, weight: .black, relativeTo: .largeTitle).lineLimit(lines).minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(centered ? .center : .leading)
        }.dynamicTypeSize(...DynamicTypeSize.accessibility2).frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}

/// The space the picture will take, while the first titles are on their way.
struct SpotlightPlaceholder: View {
    let viewport: SpotlightViewport
    let height: CGFloat
    var centered = false
    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 12) {
            Capsule().fill(Spotlight.panel).frame(width: 130, height: 12)
            RoundedRectangle(cornerRadius: 10).fill(Spotlight.panel).frame(width: 250, height: 36)
            Capsule().fill(Spotlight.panel).frame(width: 180, height: 12)
            Capsule().fill(Spotlight.panel).frame(maxWidth: 420).frame(height: 50)
        }.padding(.horizontal, viewport.inset).padding(.bottom, 20)
            .frame(maxWidth: .infinity, minHeight: max(200, height - viewport.top), alignment: centered ? .bottom : .bottomLeading)
            .accessibilityElement(children: .ignore).accessibilityLabel("Loading")
    }
}

// MARK: The header

private struct ClosePageKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    /// Set where a page was opened over the tabs, because its own tab is hidden.
    var closePage: (() -> Void)? {
        get { self[ClosePageKey.self] }
        set { self[ClosePageKey.self] = newValue }
    }
}

/// The way out of a page opened over the tabs. Its header stands where a
/// navigation bar would have shown Close.
struct PageCloseButton: View {
    var onArtwork = false
    @Environment(\.closePage) private var close
    var body: some View {
        if let close {
            Button(action: close) { SpotlightRound(symbol: "xmark", size: 44, onArtwork: onArtwork) }
                .buttonStyle(.plain).accessibilityLabel("Close").accessibilityIdentifier("page-close")
        }
    }
}

/// Account, the page's own title and its buttons, floating over the picture.
/// Past the picture it stands on the page's color.
struct SpotlightHeader<Title: View, Actions: View>: View {
    /// The picture is under the header.
    let onPicture: Bool
    let fill: Color
    var refreshing = false
    @ViewBuilder let title: () -> Title
    @ViewBuilder let actions: () -> Actions
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 12) {
            PageCloseButton()
            AccountSwitcherButton().background { Circle().fill(Color.primary.opacity(0.12)).overlay { Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1) } }
            title().frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                if refreshing { ProgressView().frame(width: 32, height: 44).accessibilityLabel("Refreshing") }
                actions()
            }
        }
        .padding(.leading, 16).padding(.trailing, 8).frame(minHeight: Spotlight.header)
        .shadow(color: onPicture && scheme == .dark ? .black.opacity(0.45) : .clear, radius: 6)
        // The header owns its whole strip: a tap between its buttons never opens
        // what is scrolling underneath.
        .background { Color.clear.contentShape(Rectangle()).onTapGesture {} }
        .background {
            shade.opacity(onPicture ? 1 : 0).ignoresSafeArea(edges: .top)
            ground.opacity(onPicture ? 0 : 1).ignoresSafeArea(edges: .top)
        }
        .animation(.easeOut(duration: 0.2), value: onPicture)
        .accessibilityElement(children: .contain)
    }
    /// Darkens the top of the picture, or lightens it in light appearance, so
    /// the header and the status bar are readable on any artwork.
    private var shade: some View {
        let color = scheme == .dark ? Color.black : fill
        return Color.clear.overlay(alignment: .top) {
            LinearGradient(stops: [.init(color: color.opacity(scheme == .dark ? 0.62 : 0.9), location: 0),
                                   .init(color: color.opacity(scheme == .dark ? 0.38 : 0.62), location: 0.5), .init(color: color.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom).frame(height: 190)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    private var ground: some View {
        fill.opacity(0.97).overlay(alignment: .bottom) {
            LinearGradient(colors: [fill.opacity(0.97), fill.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 14).offset(y: 14)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The page's name in its header.
struct SpotlightHeaderTitle: View {
    let title: String
    var detail: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.75).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75) }
        }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// An icon in the header, with the header's color.
struct SpotlightHeaderIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(.primary).frame(width: 44, height: 44).contentShape(Rectangle())
    }
}

/// Tells a page without a picture that its content moved under the header.
struct SpotlightTopMarker: View {
    let top: CGFloat
    @Binding var passed: Bool
    var body: some View {
        Color.clear.frame(height: 1).onGeometryChange(for: Bool.self) { [top] in $0.frame(in: .global).minY < top + Spotlight.header } action: { value in
            if passed != value { withAnimation(.easeOut(duration: 0.2)) { passed = value } }
        }.accessibilityHidden(true)
    }
}
