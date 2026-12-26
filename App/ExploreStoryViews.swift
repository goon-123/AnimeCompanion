import SwiftUI
import AnimeCore

struct ExploreStoryLink<Content: View>: View {
    let item: ExploreStory
    @ViewBuilder let content: () -> Content
    var body: some View {
        Group {
            switch item {
            case .anime(let value): AnimeLink(id: value.id, preview: value, label: content)
            case .reading(let value): NavigationLink(value: MangaBakaSeriesRoute(series: value), label: content)
            }
        }.buttonStyle(.plain).accessibilityIdentifier("explore-story-" + item.id)
    }
}

/// A story in Explore or search, anime or reading: the shared card. It sits
/// inside a link, so its tags are labels rather than buttons.
struct ExploreStoryCard: View {
    let item: ExploreStory
    var body: some View {
        switch item {
        case .anime(let value): AnimeGridCard(anime: value, badgeStyle: .tile)
        case .reading(let value): MangaBakaGridCard(series: value)
        }
    }
}

/// A story in a search or Explore list.
struct ExploreStoryRow: View {
    let item: ExploreStory
    let posterWidth: CGFloat
    var body: some View {
        switch item {
        case .anime(let value): AnimeListRowContent(anime: value, posterWidth: posterWidth)
        case .reading(let value): MangaBakaListRow(series: value, posterWidth: posterWidth)
        }
    }
}

/// Mixed anime and reading results: the collection's grid or list.
struct ExploreStoryGrid: View {
    let items: [ExploreStory]
    var collection: SeriesCollection = .search
    private var posters = PosterPreferences(.library)
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var width: CGFloat = 390
    private var layout: SeriesLayoutChoice
    init(items: [ExploreStory], collection: SeriesCollection = .search) {
        self.items = items
        self.collection = collection
        layout = SeriesLayoutChoice(collection)
    }
    var body: some View {
        Group {
            if layout.isGrid {
                SeriesGrid(items, collection: collection, identifier: "explore-story-grid") { item in
                    ExploreStoryLink(item: item) { ExploreStoryCard(item: item) }
                }
            } else {
                SeriesList(items: items, identifier: "explore-story-list") { item in
                    ExploreStoryLink(item: item) {
                        ExploreStoryRow(item: item, posterWidth: posters.seriesRowWidth(in: width, accessible: textSize.isAccessibilitySize))
                    }
                }
            }
        }.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
