import SwiftUI
import AnimeCore

@MainActor
protocol MangaCatalogLoading {
    func browse(extensionID: String, sourceID: String, mode: String, query: String, page: Int, filters: [MangaSourceFilter]) async throws -> SourceMangaPage
}

@MainActor
final class MangaBrowseModel: ObservableObject {
    @Published private(set) var pagination = MangaCatalogPagination()
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    /// The last failure was a captcha or bot check that the website wants solved.
    @Published private(set) var needsVerification = false
    var mangas: [SourceManga] { pagination.mangas }
    var hasNext: Bool { pagination.continuation == .more }
    var stalled: Bool { pagination.continuation == .stalled }
    var paginationID: String { generation.uuidString + ":\(pagination.page)" }
    private var generation = UUID()
    private var selection = ""
    /// Filters only shape searches, so they key only those.
    private func key(_ source: MangaSourceReference, _ mode: String, _ query: String, _ filters: [MangaSourceFilter]) -> String {
        source.id + "\u{1f}" + mode + "\u{1f}" + query + (mode == "search" ? "\u{1f}" + MangaSourceFilter.fingerprint(filters) : "")
    }
    func loadIfNeeded(_ source: MangaSourceReference, extensions: any MangaCatalogLoading, mode: String, query: String, filters: [MangaSourceFilter] = []) async {
        guard selection != key(source, mode, query, filters) || (pagination.page == 0 && !loading && error == nil) else { return }
        await load(source, extensions: extensions, mode: mode, query: query, filters: filters, reset: true)
    }
    func load(_ source: MangaSourceReference, extensions: any MangaCatalogLoading, mode: String, query: String, filters: [MangaSourceFilter] = [],
              reset: Bool, automatic: Bool = false) async {
        let filters = mode == "search" ? filters : []
        if reset { generation = UUID(); selection = key(source, mode, query, filters); pagination = MangaCatalogPagination() }
        else if loading || selection != key(source, mode, query, filters) || pagination.continuation == .end || (automatic && (stalled || error != nil)) { return }
        let token = generation, next = pagination.page + 1
        loading = true; error = nil; needsVerification = false
        defer { if token == generation { loading = false } }
        do {
            let result = try await extensions.browse(extensionID: source.extensionID, sourceID: source.sourceID,
                mode: mode, query: query, page: next, filters: filters)
            try Task.checkCancellation()
            guard token == generation else { return }
            pagination.append(result)
        } catch is CancellationError {} catch {
            if token == generation && !Task.isCancelled {
                self.error = error.localizedDescription
                needsVerification = MangaExtensionError.needsWebsiteVerification(error)
            }
        }
    }
}

struct MangaSourceBrowseView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var contentPreferences: AppStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var account: MangaBakaStore
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    let source: MangaSourceReference
    let linkingTo: MangaSourceLinkTarget?
    @StateObject private var model = MangaBrowseModel()
    @ObservedObject private var verifier = MangaAutoVerifier.shared
    private var layout = SeriesLayoutChoice(.sources)
    private var posters = PosterPreferences(.library)
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var catalogWidth: CGFloat = 390
    @State private var mode = "popular"
    @State private var query = ""
    @State private var submitted = ""
    @State private var showSettings = false
    @State private var quickAdd: QuickAddRequest?
    @State private var quickMessage: String?
    @State private var showWebsite = false
    @State private var showFilters = false
    /// Scrolled down, so the search bar is folded into its icon.
    @State private var searchFolded = false
    /// The source's own filter sheet, loaded once per screen (Reset reloads it).
    @State private var filterDefaults: [MangaSourceFilter]?
    /// Choices that differ from the defaults; empty means no filter.
    @State private var filters: [MangaSourceFilter] = []
    init(source: MangaSourceReference, initialQuery: String = "", linkingTo: MangaSourceLinkTarget? = nil) {
        self.source = source; self.linkingTo = linkingTo
        let text = initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        _query = State(initialValue: text); _submitted = State(initialValue: text)
        _mode = State(initialValue: text.isEmpty ? "popular" : "search")
    }
    private var key: String { mode + "\u{1f}" + submitted + "\u{1f}" + MangaSourceFilter.fingerprint(filters) }
    private var activeFilters: Int { filters.isEmpty ? 0 : max(1, MangaSourceFilter.changes(filters, from: filterDefaults ?? [])) }
    private var latest: Bool { extensions.installed(source.extensionID)?.sources.first { $0.id == source.sourceID }?.supportsLatest == true }
    var body: some View {
        Group {
            if source.adult && !showMature {
                ContentUnavailableView("Source collection hidden", systemImage: "eye.slash",
                    description: Text("This collection is hidden by your Content preferences."))
            } else { catalog }
        }.background(Theme.background).navigationTitle(source.name).navigationBarTitleDisplayMode(.inline).tint(MangaStyle.accent)
            .onChange(of: query) { _, value in
                guard value.isEmpty && mode == "search" else { return }
                submitted = ""
                if filters.isEmpty { mode = "popular" }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: {
                        Image(systemName: filters.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }.accessibilityLabel(filters.isEmpty ? "Filters" : "Filters, \(activeFilters) active")
                        .accessibilityIdentifier("manga-source-filters")
                        .disabled(source.adult && !showMature)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showWebsite = true } label: { Image(systemName: "globe") }
                        .accessibilityLabel("Source website session").accessibilityIdentifier("manga-source-website")
                        .disabled(source.adult && !showMature)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Source settings").accessibilityIdentifier("manga-source-settings")
                }
            }
            .sheet(isPresented: $showSettings) {
                MangaSourceSettingsView(source: source) {
                    // Settings can change what a source offers, filters included.
                    filterDefaults = nil
                    Task { await model.load(source, extensions: extensions, mode: mode, query: submitted, filters: filters, reset: true) }
                }
            }
            .sheet(isPresented: $showFilters) {
                MangaSourceFilterView(source: source, defaults: $filterDefaults, applied: filters) { chosen in
                    filters = chosen
                    mode = submitted.isEmpty && chosen.isEmpty ? "popular" : "search"
                }
            }
            .sheet(isPresented: $showWebsite) {
                MangaSourceSessionView(source: source, verifying: model.needsVerification) {
                    Task { await model.load(source, extensions: extensions, mode: mode, query: submitted, filters: filters, reset: true) }
                }
            }
            .verifiesWebsite(source, needed: model.needsVerification, allowed: { !showSettings && !showWebsite }, ask: { showWebsite = true }) {
                await model.load(source, extensions: extensions, mode: mode, query: submitted, filters: filters, reset: true)
            }
            .quickAddQuestions($quickAdd, message: $quickMessage)
            .task { await links.load() }
            .task(id: key) {
                guard showMature || !source.adult else { return }
                await reading.load()
                await reading.visit(source)
                await model.loadIfNeeded(source, extensions: extensions, mode: mode, query: submitted, filters: filters)
            }
    }
    private var catalog: some View {
        ScrollView {
            // Not lazy: only the grid or list inside is. A lazy grid in a lazy stack
            // can come out blank after more titles load.
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    modeButton("Popular", icon: "sparkles", value: "popular")
                    if latest { modeButton("Latest", icon: "clock", value: "latest") }
                    if !submitted.isEmpty || !filters.isEmpty {
                        modeButton(submitted.isEmpty ? "Filtered" : "Search", icon: filters.isEmpty ? "magnifyingglass" : "line.3.horizontal.decrease", value: "search")
                    }
                    Spacer(minLength: 0)
                    if filters.isEmpty && !model.mangas.isEmpty {
                        Text("\(model.mangas.count) loaded").font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                            .accessibilityLabel("\(model.mangas.count) titles loaded")
                    }
                    if !filters.isEmpty {
                        Button("Clear filters") {
                            filters = []
                            mode = submitted.isEmpty ? "popular" : "search"
                        }.font(.subheadline).accessibilityIdentifier("manga-source-clear-filters")
                    }
                }
                let items = model.mangas.enumerated().map { IndexedManga(index: $0.offset, manga: $0.element) }
                let linked = account.connected ? links.linkedTitles(for: account.profile?.id) : []
                if layout.isGrid {
                    SeriesGrid(items, collection: .sources, identifier: "manga-source-grid") { item in titleLink(item, linked: linked) { title, saved, linked in
                        MangaTitleCard(title: title, saved: saved, linked: linked)
                    } }
                } else {
                    SeriesList(items: items, identifier: "manga-source-list") { item in titleLink(item, linked: linked) { title, saved, linked in
                        MangaTitleRow(title: title, saved: saved, linked: linked, posterWidth: rowCover)
                    } }
                }
                paginationFooter
            }.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 16)
                .background(SeriesScrollTitleObserver { searchFolded = !$0 })
        }.accessibilityIdentifier("manga-source-catalog")
            .floatingSearch(text: $query, prompt: "Search this source", folded: searchFolded, submit: search) {
                SeriesCompactLayoutControl(.sources, identifier: "manga-source-layout", columnsIdentifier: "manga-source-columns")
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { catalogWidth = $0 }
            .refreshable { await model.load(source, extensions: extensions, mode: mode, query: submitted, filters: filters, reset: true) }
    }
    private func search() {
        submitted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        mode = submitted.isEmpty && filters.isEmpty ? "popular" : "search"
    }
    private struct IndexedManga: Identifiable {
        let index: Int
        let manga: SourceManga
        var id: String { manga.id }
    }
    private func titleLink<Card: View>(_ item: IndexedManga, linked: Set<String>, @ViewBuilder card: (MangaTitleReference, Bool, Bool) -> Card) -> some View {
        let title = MangaTitleReference(source: source, manga: item.manga)
        // A series is linked through any of its sources, as on its page.
        let isLinked = !linked.isEmpty && (linked.contains(title.id) || reading.linkedSources(of: title.id).contains { linked.contains($0.id) })
        let content = card(title, reading.record(title.id)?.saved == true, isLinked)
        return NavigationLink(value: MangaTitleRoute(title: title, linkingTo: linkingTo)) { content }
            .buttonStyle(.plain)
            .contextMenu {
                // While looking for a source to link, a title is only opened.
                if linkingTo == nil { QuickAddMenu(title: title, request: $quickAdd) { quickMessage = $0 } }
            }
            .accessibilityIdentifier("manga-title-\(item.index)")
    }
    private var rowCover: CGFloat { posters.seriesRowWidth(in: catalogWidth - 32, accessible: textSize.isAccessibilitySize) }
    /// The task belongs to a stable footer, not to the button that disappears
    /// when loading becomes true (which used to cancel every next-page request).
    private var paginationFooter: some View {
        VStack(spacing: 12) {
            if model.loading {
                ProgressView(model.mangas.isEmpty ? "Loading titles…" : "Loading more titles…")
                    .accessibilityIdentifier("manga-catalog-loading")
            } else if model.needsVerification && verifier.isChecking(source) {
                WebsiteCheckStatus(source: source) { EmptyView() }
            } else if let error = model.error {
                Text(error).font(.subheadline).foregroundStyle(.secondary)
                MangaSourceUpdateButton(source: source) { await model.load(source, extensions: extensions, mode: mode, query: submitted, filters: filters, reset: model.pagination.page == 0) }
                Button("Try again") { Task { await model.load(source, extensions: extensions, mode: mode, query: submitted, filters: filters, reset: model.pagination.page == 0) } }
                    .buttonStyle(.bordered).accessibilityIdentifier("manga-catalog-retry")
                Button(model.needsVerification ? "Verify on website" : "Open website / verify") { showWebsite = true }
                    .font(.subheadline).accessibilityIdentifier("manga-catalog-verify")
            } else if model.stalled {
                Text("This source returned no new titles. Automatic loading is paused.")
                    .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("manga-catalog-stalled")
                Button("Try next page") { Task { await more() } }.buttonStyle(.bordered)
                    .accessibilityIdentifier("manga-catalog-next-page")
            } else if model.mangas.isEmpty && model.pagination.page > 0 {
                ContentUnavailableView("No titles found", systemImage: "magnifyingglass", description: Text(filters.isEmpty ? "Try another search or browse Popular." : "Try fewer filters, or clear them to browse Popular."))
            } else if !model.hasNext && !model.mangas.isEmpty {
                Text("End of results").font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("manga-catalog-end")
            }
            AutomaticPageFooter(cursor: model.paginationID, ready: model.pagination.page > 0 && model.hasNext && !model.loading && model.error == nil) {
                await more(automatic: true)
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 20)
    }
    private func modeButton(_ label: String, icon: String, value: String) -> some View {
        Button { mode = value } label: {
            Label(label, systemImage: icon).font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 10)
                .background(mode == value ? MangaStyle.accent.opacity(0.22) : MangaStyle.surface, in: Capsule())
                .foregroundStyle(mode == value ? MangaStyle.accent : Color.primary)
        }.buttonStyle(.plain)
    }
    private func more(automatic: Bool = false) async {
        await model.load(source, extensions: extensions, mode: mode, query: submitted, filters: filters, reset: false, automatic: automatic)
    }
}
