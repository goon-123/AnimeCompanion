import SwiftUI
import AnimeCore

struct HomeSavedStoriesWidget: View {
    @EnvironmentObject private var navigation: AppNavigationStore
    @Environment(\.homeVisuals) private var visuals
    @Environment(\.homeWidgetStyle) private var style
    @AppStorage("news.reader.v1") private var readerJSON = ""
    @AppStorage("news.readingHistory") private var historyJSON = ""
    @AppStorage("news.preferences.v1") private var preferencesJSON = ""
    let limit: Int
    @State private var selected: NewsArticle?
    private var reader: NewsReaderState { decode(readerJSON) ?? NewsReaderState() }
    private var articles: [NewsArticle] {
        var query = NewsFeedQuery(); query.collection = .saved
        return Array(NewsFeed.articles([], query: query, preferences: decode(preferencesJSON) ?? NewsPreferences(),
            reader: reader, history: decode(historyJSON) ?? NewsReadingHistory(), library: []).prefix(limit))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HomeWidgetHeader(title: "Saved stories") {
                HomeMoreButton(label: "Saved stories, see all") { navigation.openNews(.saved) }
            }
            if articles.isEmpty {
                HomeWidgetEmpty(symbol: "bookmark", title: "Keep a story for later.", detail: "Bookmark a headline in News to see it here.")
            } else {
                if style == .carousel {
                    HomeShelf {
                        ForEach(articles) { article in
                            button(article).padding(12).frame(width: min(260, visuals.pageWidth * 0.8), height: 84, alignment: .leading)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border).allowsHitTesting(false) }
                        }
                    }
                } else { HomeRowPanel(items: articles) { button($0) } }
            }
        }.sheet(item: $selected) { ArticleBrowser(url: $0.url).ignoresSafeArea() }
    }
    private func button(_ article: NewsArticle) -> some View {
        Button { open(article) } label: {
            HStack(spacing: 12) {
                Image(systemName: reader.isRead(article) ? "bookmark" : "bookmark.fill").font(.subheadline).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(article.title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text([article.source.label, article.homeAge].compactMap { $0 }.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.foregroundStyle(.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu {
            Button("Remove saved story", systemImage: "bookmark.slash") {
                var value = reader; value.toggleSaved(article); readerJSON = encode(value)
            }
        }
    }
    private func open(_ article: NewsArticle) {
        guard article.source.accepts(article.url) else { return }
        var history: NewsReadingHistory = decode(historyJSON) ?? NewsReadingHistory()
        history.record(article); historyJSON = encode(history)
        var value = reader; value.migrate(history); value.markRead(article); readerJSON = encode(value)
        selected = article
    }
    private func decode<T: Decodable>(_ value: String) -> T? { try? JSONDecoder().decode(T.self, from: Data(value.utf8)) }
    private func encode<T: Encodable>(_ value: T) -> String { (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
}
