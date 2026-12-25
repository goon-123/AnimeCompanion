import SwiftUI
import AnimeCore

/// A small presentation of the existing feed, preferences, bookmarks and read
/// history. The full NewsView remains the place for searching and filtering.
struct HomeNewsSection: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.homeWidgetLayout) private var layout
    @Environment(\.homeWidgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("news.reader.v1") private var readerJSON = ""
    @AppStorage("news.readingHistory") private var historyJSON = ""
    @AppStorage("news.preferences.v1") private var preferencesJSON = ""
    var limit = 4
    var refreshID = 0
    @State private var appliedRefreshID = 0
    @State private var snapshot: NewsSnapshot?
    @State private var selected: NewsArticle?
    @State private var loading = true
    @State private var error: String?
    @State private var requestID = UUID()
    private var reader: NewsReaderState { decode(readerJSON) ?? NewsReaderState() }
    private var preferences: NewsPreferences { decode(preferencesJSON) ?? NewsPreferences() }
    private var stories: [NewsArticle] {
        Array(NewsFeed.articles(snapshot?.articles ?? [], query: NewsFeedQuery(), preferences: preferences,
            reader: reader, history: decode(historyJSON) ?? NewsReadingHistory(), library: []).prefix(limit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "Headlines") {
                // A tap opens News; holding it offers its collections.
                Menu {
                    Button("Latest headlines") { navigation.openNews() }
                    Button("For You", systemImage: "sparkles") { navigation.openNews(.forYou) }
                    Button("Saved stories", systemImage: "bookmark") { navigation.openNews(.saved) }
                    Button("Reading history", systemImage: "clock") { navigation.openNews(.history) }
                } label: { SpotlightLink(title: "All news") } primaryAction: { navigation.openNews() }
                    .accessibilityLabel("All news").accessibilityIdentifier("home-news-collections")
            }
            if !stories.isEmpty {
                if style == .list || textSize.isAccessibilitySize { rows(stories) }
                else if style == .featured {
                    VStack(alignment: .leading, spacing: 8) {
                        if let first = stories.first { button(first) { HomeNewsBanner(article: first, isSaved: reader.isSaved(first), layout: .banner) } }
                        if stories.count > 1 { rows(Array(stories.dropFirst())) }
                    }
                } else {
                    HomeShelf {
                        ForEach(stories) { article in
                            button(article) { HomeNewsBanner(article: article, isSaved: reader.isSaved(article), layout: layout).frame(width: cardWidth) }
                        }
                    }
                }
                if snapshot?.isStale == true || error != nil {
                    Text("Showing saved headlines. Pull down to refresh.").font(.footnote).foregroundStyle(.secondary)
                }
                savedStories
            } else if loading {
                HomeRowPlaceholder(height: layout == .compact ? 84 : visuals.newsBannerHeight)
            } else {
                Button { navigation.openNews() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "newspaper").font(.title3).foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(error == nil ? "Your anime briefing" : "Headlines are taking a break").font(.callout.weight(.semibold))
                            Text(preferences.enabledSources.isEmpty ? "Choose publishers and interests in News." : "Open News for stories, saved articles and your interests.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Theme.accent)
                    }.foregroundStyle(.primary).companionPanel(padding: 14)
                }.buttonStyle(.plain)
            }
        }.animation(AppMotion.content(reduceMotion), value: stories.map(\.id))
            .animation(AppMotion.content(reduceMotion), value: loading)
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-news-widget")
            .task(id: "\(scenePhase)-\(refreshID)") {
                guard scenePhase == .active else { return }
                await load(refresh: refreshID != appliedRefreshID)
                if !Task.isCancelled { appliedRefreshID = refreshID }
            }
            .sheet(item: $selected) { ArticleBrowser(url: $0.url).ignoresSafeArea() }
    }
    /// Under the last headline, with a hairline above it like the rows have.
    @ViewBuilder private var savedStories: some View {
        let count = savedCount
        if count > 0 {
            VStack(alignment: .leading, spacing: 0) {
                if style != .carousel { HomeLine() }
                Button { navigation.openNews(.saved) } label: {
                    Label("\(count) saved stor\(count == 1 ? "y" : "ies")", systemImage: "bookmark").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("home-news-saved")
            }.padding(.top, -6)
        }
    }
    private var savedCount: Int {
        var query = NewsFeedQuery(); query.collection = .saved
        return NewsFeed.articles([], query: query, preferences: preferences, reader: reader, history: decode(historyJSON) ?? NewsReadingHistory(), library: []).count
    }
    private var cardWidth: CGFloat {
        let preferred = layout == .compact ? visuals.value(264, 340) : (layout == .poster ? visuals.value(216, 280) : visuals.value(320, 460))
        return min(preferred, visuals.pageWidth * 0.94)
    }
    private func rows(_ stories: [NewsArticle]) -> some View {
        HomeRows(items: stories) { article in button(article) { HomeNewsRow(article: article, isSaved: reader.isSaved(article), isRead: reader.isRead(article)) } }
    }
    private func button<Label: View>(_ article: NewsArticle, @ViewBuilder label: () -> Label) -> some View {
        Button { open(article) } label: { label() }.buttonStyle(.plain).accessibilityIdentifier("home-news-story-" + article.id)
            .contextMenu {
                Button(reader.isSaved(article) ? "Remove saved story" : "Save story", systemImage: "bookmark") { toggleSaved(article) }
                Button("More headlines", systemImage: "newspaper") { navigation.openNews() }
            }
            .accessibilityAction(named: reader.isSaved(article) ? "Remove saved story" : "Save story") { toggleSaved(article) }
    }
    @MainActor private func load(refresh: Bool = false) async {
        let attempt = UUID(); requestID = attempt; loading = true; error = nil
        defer { if requestID == attempt { loading = false } }
        if let cached = await store.news.cachedSnapshot(), requestID == attempt, !Task.isCancelled { snapshot = cached }
        do {
            let fresh = try await store.news.snapshot(refresh: refresh)
            try Task.checkCancellation()
            if requestID == attempt { snapshot = fresh }
        } catch is CancellationError {} catch { if requestID == attempt { self.error = error.localizedDescription } }
    }
    private func open(_ article: NewsArticle) {
        guard article.source.accepts(article.url) else { return }
        var history: NewsReadingHistory = decode(historyJSON) ?? NewsReadingHistory()
        history.record(article); historyJSON = encode(history)
        var state = reader; state.migrate(history); state.markRead(article); readerJSON = encode(state)
        selected = article
    }
    private func toggleSaved(_ article: NewsArticle) {
        var state = reader; state.toggleSaved(article); readerJSON = encode(state)
    }
    private func decode<T: Decodable>(_ value: String) -> T? { try? JSONDecoder().decode(T.self, from: Data(value.utf8)) }
    private func encode<T: Encodable>(_ value: T) -> String { (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
}

extension NewsArticle {
    /// "2 hours ago", "yesterday".
    var homeAge: String? { publishedAt.map { min($0, .now).formatted(.relative(presentation: .named)) } }
}

/// A story's picture, from the feed or found on the publisher's page.
private struct HomeNewsArtwork: View {
    @EnvironmentObject private var store: AppStore
    let article: NewsArticle
    let size: CGFloat
    @State private var found: URL?
    var body: some View {
        GeometryReader { geometry in
            ArtworkImage(url: found ?? article.imageURL, pointSize: size) { $0.resizable().scaledToFill() } placeholder: {
                LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.accent.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay { Image(systemName: "newspaper").foregroundStyle(Theme.accent.opacity(0.6)) }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.task(id: article.id) { found = await store.news.thumbnail(for: article) }.accessibilityHidden(true)
    }
}

private struct HomeNewsRow: View {
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.dynamicTypeSize) private var textSize
    let article: NewsArticle
    let isSaved: Bool
    let isRead: Bool
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(article.title).font(.callout.weight(.semibold)).lineLimit(textSize.isAccessibilitySize ? nil : 2)
                    .foregroundStyle(isRead ? Color.secondary : Color.primary)
                HomeNewsByline(article: article, isSaved: isSaved).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !textSize.isAccessibilitySize {
                HomeNewsArtwork(article: article, size: 110).frame(width: visuals.value(92, 120), height: visuals.value(64, 80))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }.multilineTextAlignment(.leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

/// Who wrote it and when.
private struct HomeNewsByline: View {
    let article: NewsArticle
    let isSaved: Bool
    var body: some View {
        HStack(spacing: 5) {
            Text([article.source.label, article.homeAge].compactMap { $0 }.joined(separator: " · "))
            if isSaved { Image(systemName: "bookmark.fill").imageScale(.small).accessibilityLabel("Saved") }
        }.font(.footnote).lineLimit(1)
    }
}

private struct HomeNewsBanner: View {
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.dynamicTypeSize) private var textSize
    let article: NewsArticle
    let isSaved: Bool
    let layout: HomeWidgetLayout
    var body: some View {
        Group {
            switch layout {
            case .banner: lead
            case .poster: upright
            case .compact: slim
            }
        }.accessibilityElement(children: .combine)
    }
    private var slim: some View {
        HStack(spacing: 12) {
            HomeNewsArtwork(article: article, size: 96).frame(width: 84, height: 72).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(article.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                HomeNewsByline(article: article, isSaved: isSaved).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.foregroundStyle(.primary).padding(10).frame(height: 92).panelBackground(18).contentShape(Rectangle())
    }
    private var upright: some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeNewsArtwork(article: article, size: 280).frame(height: visuals.value(124, 164)).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(article.title).font(.subheadline.weight(.semibold)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            HomeNewsByline(article: article, isSaved: isSaved).foregroundStyle(.secondary)
        }.foregroundStyle(.primary).contentShape(Rectangle())
    }
    private var lead: some View {
        HomePictureCard(height: visuals.newsBannerHeight * (textSize.isAccessibilitySize ? 1.4 : 1)) { HomeNewsArtwork(article: article, size: max($0.width, $0.height)) } content: {
            VStack(alignment: .leading, spacing: 7) {
                Spacer(minLength: 0)
                Text(article.title).font(.title3.weight(.bold)).lineLimit(3)
                HomeNewsByline(article: article, isSaved: isSaved).foregroundStyle(.white.opacity(0.86))
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
