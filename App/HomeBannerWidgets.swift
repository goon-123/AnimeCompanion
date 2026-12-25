import SwiftUI
import AnimeCore

/// Optional image-led shelves reuse AniList's catalog cache and the visible library.
struct HomeBannerWidget: View {
    @EnvironmentObject private var store: AppStore
    let section: HomeSection
    let limit: Int
    let refreshID: Int
    var activationID = 0
    @State private var appliedRefreshID = 0
    @State private var seasonal: [Anime] = []
    @State private var loading = false
    @State private var error: String?
    @State private var attempt = UUID()
    @State private var retry = 0
    private var watching: [Anime] {
        HomeLibraryContent.unique(store.visibleEntries).filter { $0.status == .watching || $0.status == .rewatching }
            .sorted { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }.compactMap(\.media)
    }
    private func items(at date: Date) -> [Anime] {
        switch section {
        case .seasonSpotlight: return Array(seasonal.filter { store.isVisible($0) }.prefix(limit))
        case .nextEpisode:
            return Array(watching.filter { ($0.nextAiringEpisode?.date ?? .distantPast) > date }
                .sorted { ($0.nextAiringEpisode?.date ?? .distantFuture) < ($1.nextAiringEpisode?.date ?? .distantFuture) }.prefix(1))
        default: return Array(watching.prefix(limit))
        }
    }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let values = items(at: timeline.date)
            VStack(alignment: .leading, spacing: 14) {
                if section == .nextEpisode, let anime = values.first, let next = anime.nextAiringEpisode {
                    HomeNextEpisodeCard(anime: anime, episode: next.episode, date: next.date, now: timeline.date)
                } else {
                    HomeWidgetHeader(title: section.title, detail: values.isEmpty ? nil : subtitle)
                    shelf(values)
                }
                if let error {
                    NoticeView(message: error) { retry += 1 }
                }
            }
        }.task(id: "\(section)-\(store.includeAdult)-\(refreshID)-\(activationID)-\(retry)") {
            guard section == .seasonSpotlight else { return }
            let current = UUID(); attempt = current; loading = true; error = nil
            defer { if attempt == current { loading = false } }
            if let saved = await store.homeCatalog.cached(.current(), includeAdult: store.includeAdult), attempt == current, !Task.isCancelled {
                seasonal = saved.value
            }
            do {
                let result = try await store.homeCatalog.season(.current(), includeAdult: store.includeAdult, refresh: refreshID != appliedRefreshID || retry > 0)
                try Task.checkCancellation(); guard attempt == current else { return }
                seasonal = result.value; appliedRefreshID = refreshID
            } catch is CancellationError {} catch { if attempt == current { self.error = error.localizedDescription } }
        }
    }
    @ViewBuilder private func shelf(_ values: [Anime]) -> some View {
        if !values.isEmpty {
            HomeBannerShelf(items: values) { anime in
                AnimeLink(id: anime.id) { HomeAnimeBanner(anime: anime, caption: caption(for: anime)) }
                    .buttonStyle(.plain).accessibilityIdentifier("home-banner-\(section.rawValue)-\(anime.id)")
            }
        } else if loading { HomeRowPlaceholder(height: 132) }
        else {
            HomeWidgetEmpty(symbol: section.symbol, title: emptyTitle,
                detail: section == .seasonSpotlight ? "Popular seasonal anime will appear here." : "Add anime to your watching list to bring it here.")
        }
    }
    private var subtitle: String {
        section == .seasonSpotlight ? SeasonSelection.current().label + ", popular right now" : "What you are watching, front and center"
    }
    private var emptyTitle: String {
        section == .nextEpisode ? "No upcoming broadcast announced." : (section == .seasonSpotlight ? "Your seasonal spotlight is waiting." : "Make room for your favorites.")
    }
    private func caption(for anime: Anime) -> String {
        if section == .seasonSpotlight { return anime.genres?.prefix(2).joined(separator: ", ") ?? SeasonSelection.current().label }
        let progress = store.entry(for: anime.id)?.progressValue ?? 0
        return "Episode \(progress)" + (anime.episodes.map { " of \($0)" } ?? "") + " watched"
    }
}

/// Banners in a row, or stacked as slim cards in the list style.
struct HomeBannerShelf<Card: View>: View {
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.homeWidgetStyle) private var style
    let items: [Anime]
    @ViewBuilder let card: (Anime) -> Card
    private var width: CGFloat {
        let limit = layout == .compact ? visuals.value(280, 380) : (layout == .poster ? visuals.value(310, 440) : visuals.value(340, 560))
        return min(limit, visuals.pageWidth * 0.94)
    }
    var body: some View {
        if style == .list {
            VStack(spacing: 8) { ForEach(items) { card($0) } }.environment(\.homeWidgetLayout, .compact)
        } else {
            HomeShelf { ForEach(items) { card($0).frame(width: width) } }
        }
    }
}

/// A show's wide picture, or its cover cropped to the same space.
struct HomeWideArtwork: View {
    let anime: Anime
    let size: CGSize
    var body: some View {
        ArtworkImage(url: anime.bannerImage.flatMap(URL.init(string:)) ?? anime.coverURL, pointSize: max(size.width, size.height)) { $0.resizable().scaledToFill() } placeholder: {
            PosterAccent(hex: anime.coverImage?.color)?.backdrop.color ?? Color(white: 0.16)
        }.frame(width: size.width, height: size.height, alignment: anime.bannerImage == nil ? .top : .center).clipped()
    }
}

/// One title of a banner shelf: a wide picture when Large, a cover beside its
/// text when smaller.
struct HomeAnimeBanner: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    let anime: Anime
    let caption: String
    var body: some View {
        if layout == .banner {
            HomePictureCard(height: visuals.value(196, 260) * (textSize.isAccessibilitySize ? 1.5 : 1)) { HomeWideArtwork(anime: anime, size: $0) } content: {
                VStack(alignment: .leading, spacing: 4) {
                    Spacer(minLength: 0)
                    Text(anime.displayTitle).wideText(20).lineLimit(textSize.isAccessibilitySize ? 4 : 2)
                    Text(caption).font(.subheadline).foregroundStyle(.white.opacity(0.86)).lineLimit(2)
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }.accessibilityElement(children: .combine)
        } else {
            let compact = layout == .compact, width = compact ? visuals.value(48, 60) : visuals.value(88, 104)
            HStack(spacing: 14) {
                HomeCover(artwork: .anime(anime), width: width, cornerRadius: 10).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(anime.displayTitle).font(compact ? .callout.weight(.semibold) : .headline).lineLimit(compact ? 2 : 3)
                    Text(caption).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(compact ? 10 : 12).panelBackground(20).foregroundStyle(.primary).contentShape(Rectangle()).accessibilityElement(children: .combine)
        }
    }
}

/// "3h 30m" in large narrow figures, with small units.
struct HomeCountdownText: View {
    let label: String
    @ScaledMetric private var size: CGFloat
    init(_ label: String, size: CGFloat) {
        self.label = label; _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }
    var body: some View { text.monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).accessibilityLabel(label) }
    private var text: Text {
        var result = Text(verbatim: "")
        for (index, part) in label.split(separator: " ").enumerated() {
            // "Now" has no figures, and is as large as they are.
            let figure = String(part.prefix { $0.isNumber }), unit = String(part.dropFirst(figure.count))
            if index > 0 { result = result + Text(verbatim: " ").font(.system(size: size * 0.4)) }
            if !figure.isEmpty { result = result + Text(verbatim: figure).font(.system(size: size, weight: .heavy).width(.condensed)) }
            if !unit.isEmpty { result = result + Text(verbatim: unit).font(.system(size: figure.isEmpty ? size : size * 0.44, weight: .heavy).width(.condensed)) }
        }
        return result
    }
}

/// The next episode to air from the watching list: how long is left, and a bell.
struct HomeNextEpisodeCard: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetLayout) private var layout
    let anime: Anime
    let episode: Int
    let date: Date
    let now: Date
    var body: some View {
        AnimeLink(id: anime.id) {
            HomePictureCard(height: visuals.card(layout) * (textSize.isAccessibilitySize ? 1.5 : 1), fromSide: true) { HomeWideArtwork(anime: anime, size: $0) } content: {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Next episode").font(.callout.weight(.semibold)).padding(.trailing, 50)
                    HomeCountdownText(HomeCountdown.label(to: date, now: now), size: layout == .compact ? 52 : (layout == .poster ? 68 : 86))
                        .foregroundStyle(Theme.accent).environment(\.colorScheme, .dark)
                    Spacer(minLength: 2)
                    Text(anime.displayTitle).font(.body.weight(.semibold)).lineLimit(1)
                    Text("Episode \(episode), " + Self.phrase(date, now: now)).font(.subheadline).foregroundStyle(.white.opacity(0.88)).lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("home-banner-nextEpisode-\(anime.id)")
            .overlay(alignment: .topTrailing) {
                let event = ReleaseEvent(anime: anime, episode: episode, kind: .sub, date: date, certainty: .broadcast)
                if EpisodeReminderButton.offers(event, at: now) { EpisodeReminderButton(event: event, onArtwork: true).padding(12) }
            }
    }
    /// "tonight at 9:30 PM", "tomorrow at 9:30 PM", "Friday at 9:30 PM".
    static func phrase(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current, time = " at " + date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return (calendar.component(.hour, from: date) >= 17 ? "tonight" : "today") + time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return "tomorrow" + time }
        return (date.timeIntervalSince(now) < 6 * 86400 ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.month(.wide).day())) + time
    }
}
