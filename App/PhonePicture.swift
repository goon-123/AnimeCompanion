import SwiftUI
import AnimeCore

/// The top of Explore's anime page on iPhone: one show fills it, its name and
/// two buttons in the middle. Swipe for the next one. iPad has its own.
struct PhoneAnimePicture: View {
    let shows: [Anime]
    let waits: Bool
    let viewport: SpotlightViewport
    let fill: Color
    @Binding var page: ExplorePageState
    /// The color this page had last.
    @Binding var remembered: String
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var library: AppStore
    @Environment(\.showActions) private var actions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: String?
    private var posters = PosterPreferences(.explore)

    init(shows: [Anime], waits: Bool, viewport: SpotlightViewport, fill: Color, page: Binding<ExplorePageState>, remembered: Binding<String>) {
        self.shows = shows; self.waits = waits; self.viewport = viewport; self.fill = fill
        _page = page; _remembered = remembered
    }
    private var height: CGFloat {
        guard posters.fillFeaturedScreen else { return PosterLayout.spotlightHeight(viewport, posters) }
        return viewport.picture(posters.balancedFeatured ? 0.58 : 0.70)
    }

    var body: some View {
        let known = Dictionary(shows.map { ("\($0.id)", $0) }, uniquingKeysWith: { first, _ in first })
        let current = selection.flatMap { known[$0] } ?? shows.first
        Group {
            if !shows.isEmpty {
                SpotlightHero(titles: shows.map { SpotlightTitle(id: "\($0.id)", artwork: .anime($0), title: $0.displayTitle) }, viewport: viewport, height: height,
                              fill: fill, identifier: "explore-picture", selection: $selection, passed: $page.passed, dots: true) { title in
                    if let show = known[title.id] {
                        AnimeLink(id: show.id, preview: show) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
                    }
                } info: { title in
                    if let show = known[title.id] { info(show, near: isNear(title.id)) }
                }
            } else {
                if waits { SpotlightPlaceholder(viewport: viewport, height: height, centered: true).accessibilityIdentifier("explore-picture-loading") }
                else { Color.clear.frame(height: Spotlight.header) }
                SpotlightTopMarker(top: viewport.top, passed: $page.passed)
            }
        }
        .animation(AppMotion.content(reduceMotion), value: shows.isEmpty)
        .onChange(of: !shows.isEmpty || waits, initial: true) { _, value in page.hasPicture = value }
        .task(id: current?.id) {
            guard let current, let found = await SpotlightColor.find(.anime(current), extensions: extensions), !Task.isCancelled else { return }
            if page.accent != found { withAnimation(Spotlight.change(reduceMotion)) { page.accent = found } }
            if current.id == shows.first?.id, remembered != found.hex { remembered = found.hex }
        }
    }
    /// The show on the picture and the ones a swipe away, whose logos are read first.
    private func isNear(_ id: String) -> Bool {
        guard let index = shows.firstIndex(where: { "\($0.id)" == id }) else { return false }
        return abs(index - (shows.firstIndex { "\($0.id)" == selection } ?? 0)) <= 1
    }

    // MARK: Its words and buttons

    private func info(_ show: Anime, near: Bool) -> some View {
        VStack(spacing: 18) {
            AnimeLink(id: show.id, preview: show) {
                VStack(spacing: 8) {
                    SpotlightShowText(kicker: nil, show: show, width: max(1, viewport.width - 2 * viewport.inset), near: near, centered: true)
                    if let genres = show.genres?.prefix(3).joined(separator: " · "), !genres.isEmpty {
                        Text(genres).font(.subheadline).foregroundStyle(.primary.opacity(0.88)).lineLimit(1)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Opens the series").accessibilityIdentifier("featured-title-\(show.id)")
            HStack(spacing: 10) { buttons(show) }
        }.multilineTextAlignment(.center)
    }
    @ViewBuilder private func buttons(_ show: Anime) -> some View {
        if AnimePremiere.defersEpisodes(for: show) {
            AnimeLink(id: show.id, preview: show) { PhonePictureButton(title: "Open") }.buttonStyle(.plain)
                .accessibilityLabel("Open \(show.displayTitle)").accessibilityIdentifier("featured-details-\(show.id)")
        } else {
            Button { actions?.watch(show) } label: { PhonePictureButton(title: "Watch", symbol: "play.fill") }.buttonStyle(.plain)
                .accessibilityLabel("Watch \(show.displayTitle)").accessibilityHint("Choose a stream and open it in your video player")
                .accessibilityIdentifier("featured-watch-\(show.id)")
        }
        let listed = library.entry(for: show.id) != nil
        Button { actions?.track(show) } label: { PhonePictureButton(title: listed ? "Added" : "Add", symbol: listed ? "checkmark" : "plus", main: false) }.buttonStyle(.plain)
            .disabled((library.isSignedIn && library.loadingLibrary && !listed) || library.savingMedia.contains(show.id))
            .accessibilityLabel(listed ? "Edit \(show.displayTitle) in library" : "Add \(show.displayTitle) to library")
            .accessibilityIdentifier("featured-add-library-\(show.id)")
    }
}

/// One of the two equal buttons on the picture.
private struct PhonePictureButton: View {
    let title: String
    var symbol: String? = nil
    var main = true
    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol) }
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.body.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(main ? Color(uiColor: .systemBackground) : Color.primary).padding(.horizontal, 10)
        .frame(minHeight: 50).frame(maxWidth: 150)
        .background(main ? Color.primary : Color.primary.opacity(0.2), in: Capsule()).contentShape(Capsule())
    }
}
