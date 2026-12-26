import SwiftUI
import AnimeCore

/// Home takes its color from the picture on top, unless that is switched off.
enum HomePageColor {
    static let storageKey = "home.headerArtwork.v1"
    /// The last color, so Home opens with it before its library is loaded.
    static let rememberedKey = "home.headerColor.cache.v1"
}

/// An episode or a chapter to go on with.
enum HomePictureItem: Identifiable {
    case show(ContinueWatchingItem, Anime), book(HomeReadingItem)
    var id: String { switch self { case .show(_, let anime): return "anime-\(anime.id)"; case .book(let item): return item.id } }
    var artwork: HomeArtwork { switch self { case .show(_, let anime): return .anime(anime); case .book(let item): return item.artwork } }
    var title: String { switch self { case .show(_, let anime): return anime.displayTitle; case .book(let item): return item.title } }
    /// When it was last watched or read, for the order of the covers.
    var date: Date {
        switch self {
        case .show(let item, _): return item.resume?.updatedAt ?? Date(timeIntervalSince1970: Double(item.entry.updatedAt ?? 0))
        case .book(.record(let record, _)): return record.lastReadAt ?? .distantPast
        // Followed on MangaBaka but not read here: after what was opened on this device.
        case .book(.tracked): return .distantPast
        }
    }
}

/// The big picture on top of Home: the next episode or chapter of what was
/// watched or read last, then the others as covers under it.
struct HomeSpotlight: View {
    let viewport: SpotlightViewport
    let preferences: HomePreferences
    let fill: Color
    @Binding var accent: PosterAccent?
    @Binding var passed: Bool
    /// Whether there is a picture, so the header knows what it stands on.
    @Binding var hasPicture: Bool
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @ObservedObject private var records = LinkedSeriesRecords.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(HomePageColor.rememberedKey) private var remembered = ""
    @AppStorage(HomeReadingWidget.sourceKey) private var showsSource = true
    @AppStorage(HomePictureLook.storageKey) private var savedLook = ""
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var selection: String?
    @State private var fresh: [String: Int] = [:]
    @State private var watching: Anime?
    @State private var marking: Set<String> = []
    @State private var marked: Marked?
    private struct Marked: Identifiable {
        let id = UUID()
        let text: String
        /// Nil after an error, which has nothing to take back.
        let undo: (@MainActor () async -> Void)?
    }

    private func shows(_ limit: Int) -> [HomePictureItem] {
        ContinueWatchingItem.items(entries: anime.watching, playback: playback.progress).prefix(limit).compactMap { item in item.entry.media.map { .show(item, $0) } }
    }
    private func reads(_ limit: Int) -> [HomePictureItem] {
        HomeReadingItem.items(reading: reading, books: books, links: links, extensions: extensions, anime: anime, records: records, limit: limit).map { .book($0) }
    }
    private var items: [HomePictureItem] {
        let shows = preferences.pictures.contains(.watching) ? self.shows(preferences.count(for: .watching)) : []
        let reads = preferences.pictures.contains(.reading) ? self.reads(preferences.count(for: .reading)) : []
        return (shows + reads).enumerated().sorted { $0.element.date == $1.element.date ? $0.offset < $1.offset : $0.element.date > $1.element.date }.map(\.element)
    }
    /// A manga or novel cover is too small to fill the screen sharply. Wide pages
    /// stand it beside the text on their own.
    private var look: HomePictureLook {
        let look = HomePictureLook(saved: savedLook)
        return look == .beside && (viewport.isWide || textSize.isAccessibilitySize) ? .cover : look
    }
    /// As large as leaves the text its half of the page. Covers are drawn from a
    /// file at least this wide, so they stay sharp.
    private var besideWidth: CGFloat { min(196, max(150, viewport.width * 0.44)) }
    /// Only as tall as a cover beside the text needs, so there is no empty color
    /// above it. One height for shows and books: swiping between them moves
    /// nothing else on the page.
    private func height(_ items: [HomePictureItem]) -> CGFloat {
        let full = viewport.picture(0.74)
        if viewport.isWide {
            let covers = items.isEmpty ? preferences.pictures.contains(.reading) : items.contains { !$0.artwork.isAnime }
            return covers ? viewport.fittingCover(full) : full
        }
        guard look == .beside, items.contains(where: { !$0.artwork.isAnime }) else { return full }
        // Under the cover: the progress bar, the buttons and the small covers.
        return min(full, viewport.top + Spotlight.header + 18 + besideWidth * 1.45 + 84 + (items.count > 1 ? 54 : 20))
    }
    private var loading: Bool { anime.restoring || books.restoring || reading.loading || extensions.loading || links.loading || !records.ready }

    var body: some View {
        let items = self.items
        let known = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The page keeps the color of the last title, even with the picture switched off.
        let colored = selection.flatMap { known[$0] } ?? items.first ?? (shows(1) + reads(1)).max { $0.date < $1.date }
        let height = self.height(items), waits = items.isEmpty && loading && !remembered.isEmpty && !preferences.pictures.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            if !items.isEmpty {
                SpotlightHero(titles: items.map { SpotlightTitle(id: $0.id, artwork: $0.artwork, title: $0.title) }, viewport: viewport, height: height,
                              fill: fill, identifier: "home-picture", selection: $selection, passed: $passed,
                              more: SpotlightMore(label: "See all in My Library") { navigation.open(.library) },
                              covers: look == .cover, besideText: look == .beside) { title in
                    if let item = known[title.id] { seriesLink(item) { Color.clear.contentShape(Rectangle()) }.accessibilityHidden(true) }
                } info: { title in
                    if let item = known[title.id] { info(item) }
                }
            } else {
                if waits { SpotlightPlaceholder(viewport: viewport, height: height) } else { Color.clear.frame(height: Spotlight.header) }
                SpotlightTopMarker(top: viewport.top, passed: $passed)
                if !waits && !loading && !preferences.pictures.isEmpty && (anime.isSignedIn || books.connected) {
                    HomeWidgetEmpty(symbol: "play.rectangle", title: "What you watch and read opens here.", detail: "Start an episode or a chapter, and it fills the top of Home.")
                        .padding(.horizontal, viewport.inset).padding(.top, 16)
                }
            }
            if let marked { feedback(marked).padding(.horizontal, viewport.inset).padding(.top, 16).transition(.opacity) }
        }
        .animation(AppMotion.content(reduceMotion), value: items.isEmpty)
        .animation(AppMotion.content(reduceMotion), value: marked?.id)
        .onChange(of: !items.isEmpty || waits, initial: true) { _, value in hasPicture = value }
        .task(id: colored?.artwork.key) { if let colored { await color(colored, remember: items.first.map { $0.id == colored.id } ?? true) } }
        .task(id: "\(reading.state.revision)-\(items.map(\.id))") { await countNew(items) }
        .linkedSeriesRecords(items.compactMap { item in if case .book(let book) = item { return book.link?.library.seriesID }; return nil }, api: books.api)
        .task(id: marked?.id) {
            guard marked != nil else { return }
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            marked = nil
        }
        .sheet(item: $watching) { WatchAnimeView(anime: $0) }
    }

    private func color(_ item: HomePictureItem, remember: Bool) async {
        guard let found = await SpotlightColor.find(item.artwork, extensions: extensions), !Task.isCancelled else { return }
        if accent != found { withAnimation(Spotlight.change(reduceMotion)) { accent = found } }
        if remember, remembered != found.hex { remembered = found.hex }
    }
    /// Chapter lists can be long, so they are compared off the main thread.
    private func countNew(_ items: [HomePictureItem]) async {
        let records = items.compactMap { item -> MangaReadingRecord? in if case .book(.record(let record, _)) = item { return record }; return nil }
        let counts = await HomeReadingItem.newCounts(records)
        if !Task.isCancelled, counts != fresh { fresh = counts }
    }

    // MARK: One title

    @ViewBuilder private func seriesLink<Label: View>(_ item: HomePictureItem, @ViewBuilder label: @escaping () -> Label) -> some View {
        switch item {
        case .show(_, let show): AnimeLink(id: show.id, preview: show, label: label).buttonStyle(.plain)
        case .book(.record(let record, let linked)): SavedSeriesLink(title: record.title, link: linked?.link, label: label).buttonStyle(.plain)
        case .book(.tracked(_, let series)): NavigationLink(value: MangaBakaSeriesRoute(series: series), label: label).buttonStyle(.plain)
        }
    }
    private func info(_ item: HomePictureItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            seriesLink(item) {
                HStack(alignment: .bottom, spacing: 18) {
                    if look == .beside && !item.artwork.isAnime {
                        HomeCover(artwork: item.artwork, width: besideWidth, cornerRadius: 14, sharp: true).shadow(color: .black.opacity(0.4), radius: 17, y: 8)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SpotlightText(kicker: kicker(item), title: item.title, lines: look == .beside && !item.artwork.isAnime ? 5 : 3)
                        Text(facts(item)).font(.subheadline.monospacedDigit()).foregroundStyle(.primary.opacity(0.88)).lineLimit(look == .beside ? 3 : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.contentShape(Rectangle())
            }.accessibilityElement(children: .combine).accessibilityHint("Opens the series")
                .accessibilityIdentifier(identifier(item))
            if let progress = progress(item) {
                HomeProgressBar(value: progress, track: .primary.opacity(0.24), height: 4).padding(.top, 14)
                    .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
            }
            HStack(spacing: 10) {
                main(item)
                check(item)
            }.padding(.top, 16)
        }.multilineTextAlignment(.leading)
    }
    private func identifier(_ item: HomePictureItem) -> String {
        switch item {
        case .show(_, let show): return "home-anime-\(show.id)"
        case .book(let book): return "home-series-" + book.id
        }
    }
    private func kicker(_ item: HomePictureItem) -> String {
        switch item {
        case .show(let value, let show):
            let behind = LibraryAiringProgress(anime: show, watched: value.entry.progressValue)?.behindCount ?? 0
            return value.resume == nil && behind > 0 ? "\(behind) episode\(behind == 1 ? "" : "s") behind" : HomeSection.watching.title
        case .book(let book):
            return fresh[book.id].map { "\($0) new chapter\($0 == 1 ? "" : "s")" } ?? HomeSection.reading.title
        }
    }
    private func facts(_ item: HomePictureItem) -> String {
        switch item {
        case .show(let value, let show):
            let episode = show.format == "MOVIE" ? "Movie" : "Episode \(value.episode)" + (show.episodes.map { " of \($0)" } ?? "")
            return [episode, value.resume.flatMap(HomeCountdown.remaining)].compactMap { $0 }.joined(separator: " · ")
        case .book(let book):
            return [book.chapter, book.finished ? "finished" : book.pageWords, showsSource ? book.source : nil].compactMap { $0 }.joined(separator: " · ")
        }
    }
    /// Inside the episode or chapter once it was started, else through the show.
    private func progress(_ item: HomePictureItem) -> Double? {
        switch item {
        case .show(let value, let show):
            if let resume = value.resume, let duration = resume.duration, duration > 0 { return resume.position / duration }
            guard let total = show.episodes, total > 0, value.entry.progressValue > 0 else { return nil }
            return Double(value.entry.progressValue) / Double(total)
        case .book(let book): return book.finished ? nil : book.progress
        }
    }
    @ViewBuilder private func main(_ item: HomePictureItem) -> some View {
        switch item {
        case .show(let value, let show):
            let movie = show.format == "MOVIE"
            Button { watching = show } label: { SpotlightPill(title: value.resume != nil ? "Resume" : (movie ? "Watch" : "Watch episode \(value.episode)"), symbol: "play.fill") }
                .buttonStyle(.plain).disabled(show.status == "NOT_YET_RELEASED")
                .accessibilityLabel(movie ? "Watch \(show.displayTitle)" : "Continue \(show.displayTitle), episode \(value.episode)")
                .accessibilityHint("Choose a stream and open it in your video player").accessibilityIdentifier("home-watch-\(show.id)")
        case .book(.record(let record, let linked)):
            let book = HomeReadingItem.record(record, linked)
            NavigationLink(value: MangaTitleRoute(title: record.title, resume: true)) {
                SpotlightPill(title: book.finished ? "Read next" : (book.started ? "Resume" : "Start reading"), symbol: "book.fill")
            }.buttonStyle(.plain).accessibilityLabel("Read \(record.title.manga.title)").accessibilityIdentifier("home-read-" + record.id)
        case .book(.tracked(let entry, let series)):
            NavigationLink(value: MangaBakaSeriesRoute(series: series)) { SpotlightPill(title: "Open", symbol: "book.fill") }
                .buttonStyle(.plain).accessibilityLabel("Open \(series.displayTitle)").accessibilityIdentifier("home-reading-library-\(entry.id)")
        }
    }
    @ViewBuilder private func check(_ item: HomePictureItem) -> some View {
        switch item {
        case .show(let value, let show):
            if anime.isSignedIn { checkButton(item, show.format == "MOVIE" ? "Mark watched" : "Mark episode \(value.episode) watched") }
        case .book(.record(let record, let linked)):
            let book = HomeReadingItem.record(record, linked)
            if book.started && !book.finished { checkButton(item, "Mark \(book.chapter) read") }
        case .book(.tracked): EmptyView()
        }
    }
    private func checkButton(_ item: HomePictureItem, _ label: String) -> some View {
        let busy = marking.contains(item.id)
        return Button { mark(item) } label: { SpotlightRound(symbol: "checkmark").opacity(busy ? 0.3 : 1).overlay { if busy { ProgressView() } } }
            .buttonStyle(.plain).disabled(busy).accessibilityLabel(label).accessibilityIdentifier("home-mark-" + item.id)
    }
    private func mark(_ item: HomePictureItem) {
        guard !marking.contains(item.id) else { return }
        marking.insert(item.id)
        let anime = self.anime, reading = self.reading
        Task {
            defer { marking.remove(item.id) }
            switch item {
            case .show(let value, let show):
                do {
                    try await anime.markNextWatched(anime: show)
                    marked = Marked(text: show.format == "MOVIE" ? "Marked watched" : "Episode \(value.episode) marked watched") {
                        do { try await anime.undo(anime: show); marked = nil }
                        catch { marked = Marked(text: error.localizedDescription, undo: nil) }
                    }
                } catch { marked = Marked(text: error.localizedDescription, undo: nil) }
            case .book(.record(let record, _)):
                guard let url = record.lastChapterURL, let place = record.position(for: url) else { return }
                let chapter = SourceMangaChapter(url: url, name: place.chapterName)
                await reading.mark(record.title, chapter: chapter, read: true)
                marked = Marked(text: place.chapterName + " marked read") {
                    // Unread again, and back on the page it was left on.
                    await reading.mark(record.title, chapter: chapter, read: false)
                    _ = await reading.progress(record.title, positions: [MangaReadingPosition(chapterURL: url, chapterName: place.chapterName, pageIndex: place.pageIndex,
                        pageCount: place.pageCount, fraction: place.fraction, completed: false, updatedAt: Date())])
                    marked = nil
                }
            case .book(.tracked): break
            }
        }
    }
    private func feedback(_ marked: Marked) -> some View {
        HStack(spacing: 10) {
            Image(systemName: marked.undo == nil ? "exclamationmark.circle" : "checkmark.circle.fill").foregroundStyle(marked.undo == nil ? Color.orange : Color.green)
            Text(marked.text).frame(maxWidth: .infinity, alignment: .leading)
            if let undo = marked.undo {
                Button("Undo") { Task { await undo() } }.foregroundStyle(Theme.accent).frame(minHeight: 44).accessibilityIdentifier("home-mark-undo")
            }
        }.font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, marked.undo == nil ? 12 : 2)
            .background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-mark-feedback")
    }
}
