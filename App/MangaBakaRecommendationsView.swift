import SwiftUI
import AnimeCore

/// Browses the same account-owned result as Explore. Opening this screen never
/// routes a private recommendation query through the public catalog client.
struct MangaBakaRecommendationsView: View {
    @EnvironmentObject private var account: MangaBakaStore
    @ObservedObject private var details = MangaBakaCatalogDetails.shared
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.scenePhase) private var scenePhase
    private var layoutChoice = SeriesLayoutChoice(.mangaDiscovery)
    private var layout: String { layoutChoice.mode.rawValue }
    private var posters = PosterPreferences(.library)
    @State private var search = ""
    @State private var searchFolded = false
    private var visible: [MangaBakaSeries] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return account.recommendationState.items.map(details.complete).filter { series in
            series.isVisible(contentFilter: preferences.mangaBakaContent)
                && (text.isEmpty || series.searchTitles.contains { $0.localizedStandardContains(text) })
        }
    }
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if account.connected {
                        header
                        if let error = account.recommendationState.error { NoticeView(message: error) { refresh() } }
                        if let notice = account.recommendationCacheNotice { Text(notice).font(.caption).foregroundStyle(.orange) }
                        results(width: geometry.size.width)
                        if account.recommendationState.loading { ProgressView("Loading recommendations…").frame(maxWidth: .infinity).padding() }
                        if visible.isEmpty && !account.recommendationState.loading {
                            if !search.isEmpty { ContentUnavailableView.search(text: search) }
                            else {
                                Text(account.recommendationState.emptyMessage).foregroundStyle(.secondary)
                                Link("View recommendations on MangaBaka", destination: URL(string: "https://mangabaka.org/my/recommendations")!)
                            }
                        }
                        MangaBakaAttribution().padding(.top, 12)
                    } else {
                        ContentUnavailableView("Connect MangaBaka", systemImage: "person.crop.circle",
                            description: Text("Connect your account in Settings to see your recommendations."))
                    }
                }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20).frame(maxWidth: 1180).frame(maxWidth: .infinity)
                    .background(SeriesScrollTitleObserver { searchFolded = !$0 })
            }.refreshable { await account.loadRecommendations(contentFilter: preferences.mangaBakaContent, refresh: true) }
                .floatingSearch(text: $search, prompt: "Search your recommendations", folded: searchFolded) {
                    SeriesCompactLayoutControl(.mangaDiscovery, identifier: "mangabaka-recommendations-layout", columnsIdentifier: "mangabaka-recommendations-columns")
                }
        }.background(Theme.background).navigationTitle("For you").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(!account.connected || account.recommendationState.loading)
                        .accessibilityLabel("Refresh manga recommendations")
                }
            }
            .task(id: "\(account.connected)-\(account.connectionID)-\(preferences.mangaBakaContent)") {
                await account.loadRecommendations(contentFilter: preferences.mangaBakaContent)
            }
            .task(id: account.recommendationState.items.map(\.id)) { account.needDetails(account.recommendationState.items) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await account.loadRecommendations(contentFilter: preferences.mangaBakaContent) } }
            }
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(visible.count) recommendations").font(.subheadline.weight(.semibold))
            Text("Selected by MangaBaka from your library. Refreshes weekly, or whenever you tap Refresh.")
                .font(.subheadline).foregroundStyle(.secondary)
            if let date = account.recommendationState.fetchedAt {
                Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let date = account.recommendationState.refreshAt {
                Text("Next refresh: \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    @ViewBuilder private func results(width: CGFloat) -> some View {
        if layout == "list" {
            let cover = posters.seriesRowWidth(in: min(1180, width) - 40, accessible: textSize.isAccessibilitySize)
            SeriesList(items: visible, identifier: "mangabaka-recommendations-list") { series in
                NavigationLink(value: MangaBakaSeriesRoute(series: series)) { MangaBakaListRow(series: series, posterWidth: cover) }.buttonStyle(.plain)
            }
        } else {
            SeriesGrid(visible, collection: .mangaDiscovery, identifier: "mangabaka-recommendations-grid") { series in
                NavigationLink(value: MangaBakaSeriesRoute(series: series)) { MangaBakaGridCard(series: series) }.buttonStyle(.plain)
            }
        }
    }
    private func refresh() { Task { await account.loadRecommendations(contentFilter: preferences.mangaBakaContent, refresh: true) } }
}
