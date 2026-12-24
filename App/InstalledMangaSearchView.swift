import SwiftUI
import AnimeCore

@MainActor
final class InstalledMangaSearchModel: ObservableObject {
    @Published private(set) var results: [String: SourceMangaPage] = [:]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var verificationRequired = Set<String>()
    @Published private(set) var loading = Set<String>()
    @Published private(set) var queued = Set<String>()
    /// Which title a search of several titles is on, counted from one.
    @Published private(set) var pass = 1
    @Published private(set) var passes = 1
    private var generation = UUID()
    private var lastRefresh: String?
    /// What each source's shown results answer, so returning to a search keeps
    /// them on screen however long the page was away.
    private var shown: [String: String] = [:]
    /// Search pages per source, version and text, kept for ten minutes so
    /// returning from a result, or searching the same text again, does not
    /// ask every website again. Pull to refresh bypasses it.
    private static var cache: [String: (stored: Date, page: SourceMangaPage)] = [:]
    private static let cacheLifetime: TimeInterval = 600
    private static func cacheKey(_ source: MangaSourceReference, _ query: String, _ extensions: MangaExtensionStore) -> String {
        [source.id, extensions.installed(source.extensionID)?.descriptor.sha256 ?? "", extensions.imageVersion(source), query].joined(separator: "|")
    }
    private static func remember(_ page: SourceMangaPage, for key: String) {
        cache[key] = (Date(), page)
        if cache.count > 300, let oldest = cache.min(by: { $0.value.stored < $1.value.stored })?.key { cache[oldest] = nil }
    }
    /// Stops searches in flight but keeps what was found.
    func stop() { generation = UUID(); loading = []; queued = [] }
    func cancel() { stop(); results = [:]; errors = [:]; verificationRequired = [] }
    func search(_ query: String, sources allSources: [MangaSourceReference], extensions: MangaExtensionStore, refresh: String = "") async {
        let forced = lastRefresh != nil && lastRefresh != refresh
        lastRefresh = refresh
        let previous = results
        cancel()
        pass = 1; passes = 1
        let token = generation
        guard !query.isEmpty, !allSources.isEmpty else { return }
        let now = Date()
        Self.cache = Self.cache.filter { now.timeIntervalSince($0.value.stored) < Self.cacheLifetime }
        var sources: [MangaSourceReference] = []
        for source in allSources {
            let key = Self.cacheKey(source, query, extensions)
            if forced { Self.cache[key] = nil }
            if let hit = Self.cache[key] { results[source.id] = hit.page; shown[source.id] = key }
            else if !forced, shown[source.id] == key, let page = previous[source.id] { results[source.id] = page }
            else { sources.append(source) }
        }
        guard !sources.isEmpty else { return }
        queued = Set(sources.map(\.id))
        do {
            if !forced { try await Task.sleep(for: .milliseconds(250)) }
            try Task.checkCancellation()
        }
        catch { if generation == token { queued = [] }; return }
        let revisions = Dictionary(sources.map { ($0.id, extensions.searchRevision($0)) }, uniquingKeysWith: { first, _ in first })
        await MangaBulkSearch.run(query: query, sources: sources, search: { source, text in
            try await MangaRuntime.$bulkSearch.withValue(true) {
                try await MangaRuntime.$quietSourceLoad.withValue(true) {
                    try await extensions.browse(extensionID: source.extensionID, sourceID: source.sourceID, mode: "search", query: text, page: 1)
                }
            }
        }) { event in
            guard token == self.generation else { return }
            switch event {
            case .started(let source): self.queued.remove(source.id); self.loading.insert(source.id)
            case .results(let source, let page):
                self.loading.remove(source.id)
                guard revisions[source.id] == extensions.searchRevision(source) else { return }
                let key = Self.cacheKey(source, query, extensions)
                Self.remember(page, for: key)
                self.results[source.id] = page; self.shown[source.id] = key
            case .verificationRequired(let source):
                self.loading.remove(source.id)
                self.verificationRequired.insert(source.id)
            case .failed(let source, let error): self.loading.remove(source.id); self.errors[source.id] = error
            }
        }
        if generation == token { loading = []; queued = [] }
    }

    /// Searches with several titles, one after another, and joins what each
    /// source finds, the first title's results first. A source that needs
    /// verification isn't asked again with the next title.
    func search(all queries: [String], sources allSources: [MangaSourceReference], extensions: MangaExtensionStore, refresh: String = "") async {
        guard queries.count > 1 else { await search(queries.first ?? "", sources: allSources, extensions: extensions, refresh: refresh); return }
        let forced = lastRefresh != nil && lastRefresh != refresh
        lastRefresh = refresh
        cancel(); shown = [:]
        let token = generation
        guard !allSources.isEmpty else { return }
        pass = 1; passes = queries.count
        queued = Set(allSources.map(\.id))
        let now = Date()
        Self.cache = Self.cache.filter { now.timeIntervalSince($0.value.stored) < Self.cacheLifetime }
        do { if !forced { try await Task.sleep(for: .milliseconds(250)) } } catch { if generation == token { queued = [] }; return }
        let revisions = Dictionary(allSources.map { ($0.id, extensions.searchRevision($0)) }, uniquingKeysWith: { first, _ in first })
        var failures: [String: String] = [:]
        for (index, query) in queries.enumerated() {
            guard generation == token, !Task.isCancelled else { return }
            pass = index + 1
            var missing: [MangaSourceReference] = []
            for source in allSources where !verificationRequired.contains(source.id) {
                let key = Self.cacheKey(source, query, extensions)
                if forced { Self.cache[key] = nil }
                if let hit = Self.cache[key] { queued.remove(source.id); join(hit.page, to: source) } else { missing.append(source) }
            }
            await MangaBulkSearch.run(query: query, sources: missing, search: { source, text in
                try await MangaRuntime.$bulkSearch.withValue(true) {
                    try await MangaRuntime.$quietSourceLoad.withValue(true) {
                        try await extensions.browse(extensionID: source.extensionID, sourceID: source.sourceID, mode: "search", query: text, page: 1)
                    }
                }
            }) { event in
                guard token == self.generation else { return }
                switch event {
                case .started(let source):
                    self.queued.remove(source.id)
                    // What an earlier title found stays on screen.
                    if self.results[source.id]?.mangas.isEmpty != false { self.loading.insert(source.id) }
                case .results(let source, let page):
                    self.loading.remove(source.id); failures[source.id] = nil
                    guard revisions[source.id] == extensions.searchRevision(source) else { return }
                    Self.remember(page, for: Self.cacheKey(source, query, extensions))
                    self.join(page, to: source)
                case .verificationRequired(let source):
                    self.loading.remove(source.id); self.verificationRequired.insert(source.id)
                case .failed(let source, let error): self.loading.remove(source.id); failures[source.id] = error
                }
            }
        }
        guard generation == token else { return }
        loading = []; queued = []
        // One title failing doesn't matter when another found something.
        for (id, error) in failures where results[id]?.mangas.isEmpty != false { results[id] = nil; errors[id] = error }
    }
    private func join(_ page: SourceMangaPage, to source: MangaSourceReference) {
        let known = results[source.id]
        let urls = Set(known?.mangas.map(\.url) ?? [])
        results[source.id] = SourceMangaPage(mangas: (known?.mangas ?? []) + page.mangas.filter { !urls.contains($0.url) },
                                             hasNext: known?.hasNext == true || page.hasNext)
    }
}

private struct InstalledSearchKey: Equatable {
    let query: String
    let otherQueries: [String]
    let versions: [String]
    let refresh: Int
    let localRefresh: Int
}

struct InstalledMangaSearchView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var catalog: SavedCatalog
    @AppStorage(MangaBulkSearch.pinnedOnlyKey) private var pinnedOnly = false
    @StateObject private var model = InstalledMangaSearchModel()
    @ObservedObject private var verifier = MangaAutoVerifier.shared
    @State private var managing = false
    @State private var verifying: MangaSourceReference?
    @State private var localRefresh = 0
    let query: String
    /// More titles to search with, joined into the same results.
    var otherQueries: [String] = []
    let compact: Bool
    let refresh: Int
    var linkingTo: MangaSourceLinkTarget? = nil
    /// The series this search is for: each source's closest title comes first
    /// with its chapter count, and results open a comparison with it.
    var origin: MangaTitleReference? = nil
    let showAll: () -> Void
    /// Chapter counts of each source's closest title, by title ID.
    @State private var counts: [String: Int] = [:]
    private var originPrint: SeriesFingerprint? {
        origin.map { SeriesFingerprint(title: reading.record($0.id)?.title ?? $0, identity: catalog.identities[$0.id]) }
    }
    /// A source's title that looks most like the origin series.
    private func best(in source: MangaSourceReference) -> (title: MangaTitleReference, match: SeriesMatch)? {
        guard let print = originPrint, let page = model.results[source.id] else { return nil }
        return MangaMigration.rank(page.mangas.prefix(otherQueries.isEmpty ? 8 : 24).map { MangaTitleReference(source: source, manga: $0) }, for: print).first
    }
    private var bestTitles: [MangaTitleReference] {
        guard origin != nil else { return [] }
        return sources.compactMap { best(in: $0)?.title }.filter { $0.id != origin?.id }
    }
    private var search: String { String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)) }
    private var sources: [MangaSourceReference] {
        guard !extensions.loading, !reading.loading else { return [] }
        return MangaBulkSearch.sources(in: extensions.state.installations, allowMature: preferences.mangaBakaContent.allowsMatureSources,
            pinned: reading.state.pinnedSources, pinnedOnly: pinnedOnly)
    }
    private var key: InstalledSearchKey {
        .init(query: search, otherQueries: otherQueries, versions: sources.map { $0.id + ":" + extensions.searchRevision($0) }.sorted(), refresh: refresh, localRefresh: localRefresh)
    }
    private var pending: Int { model.loading.count + model.queued.count }
    /// Sources a website check stopped, once the search is through: verifying
    /// one searches it again, which would cut the others short.
    private var stopped: [MangaSourceReference] {
        pending == 0 ? sources.filter { model.verificationRequired.contains($0.id) } : []
    }
    private var preview: [MangaTitleReference] {
        var titles: [MangaTitleReference] = []
        for index in 0..<8 {
            for source in sources {
                if let list = model.results[source.id]?.mangas, list.indices.contains(index) {
                    titles.append(.init(source: source, manga: list[index]))
                    if titles.count == 10 { return titles }
                }
            }
        }
        return titles
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Installed sources", systemImage: "square.stack.3d.up").font(.headline)
                Spacer()
                if compact { Button("See all", action: showAll).font(.caption.bold()) }
                else {
                    Button { localRefresh += 1 } label: { Image(systemName: "arrow.clockwise").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("Search sources again").disabled(search.isEmpty || sources.isEmpty)
                }
            }
            Toggle("Only pinned sources", isOn: $pinnedOnly).font(.subheadline)
                .disabled(reading.loading || reading.unreadable).accessibilityIdentifier("manga-search-pinned-only")
            if extensions.loading || reading.loading { ProgressView("Loading installed sources…") }
            else if extensions.unreadableState {
                Text("Saved sources could not be loaded. Reopen the app before changing them.").font(.caption).foregroundStyle(.orange)
            } else if sources.isEmpty {
                Text(pinnedOnly ? "No enabled pinned sources. Turn off this filter to search all installed sources." : "Install or enable a manga source to search here.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if pinnedOnly { Button("Search all installed sources") { pinnedOnly = false } }
                Button("Manage sources") { managing = true }.font(.subheadline)
            } else if search.isEmpty {
                Text("Search \(sources.count) \(pinnedOnly ? "pinned" : "enabled") sources at once. Results appear by source as they arrive.").font(.subheadline).foregroundStyle(.secondary)
            } else if compact {
                if !preview.isEmpty { posters(preview) }
                summary
                if !model.errors.isEmpty { Button("Some sources need attention · See all", action: showAll).font(.caption).foregroundStyle(.orange) }
                if let blocked = sources.first(where: { model.verificationRequired.contains($0.id) }) {
                    verificationAction(blocked)
                }
                if preview.isEmpty && pending == 0 && model.errors.isEmpty && model.verificationRequired.isEmpty {
                    Text("No installed-source matches.").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                summary
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(sources) { source in sourceResults(source) }
                }
            }
        }.padding(16).background(Theme.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 20))
            // Its own element, so its name doesn't replace those of what it holds.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("unified-installed-manga-results")
            .task {
                async let installed: Void = extensions.load(refreshCatalog: false)
                async let saved: Void = reading.load()
                _ = await (installed, saved)
            }
            .task(id: key) { await model.search(all: search.isEmpty ? [] : [search] + otherQueries, sources: sources, extensions: extensions, refresh: "\(refresh):\(localRefresh)") }
            .task(id: bestTitles.map(\.id)) { await countChapters(bestTitles) }
            .onChange(of: stopped.map(\.id), initial: true) { _, _ in verifier.start(stopped, extensions: extensions) }
            .onDisappear { model.stop() }
            .sheet(isPresented: $managing) { MangaExtensionSheet() }
            .sheet(item: $verifying) { source in
                // Saving the session changes the source's revision, which retries
                // its search. Other successful pages use the cache.
                MangaSourceSessionView(source: source, verifying: true, onContinue: {})
            }
    }
    private var summary: some View {
        HStack(spacing: 8) {
            if pending > 0 { ProgressView().controlSize(.small) }
            Text((pending > 0 ? "\(max(0, sources.count - pending)) of \(sources.count) sources searched" : "\(sources.count) sources searched")
                 + (model.passes > 1 ? (model.pass < model.passes ? " · title \(model.pass) of \(model.passes)" : " · \(model.passes) titles") : ""))
                .font(.caption).foregroundStyle(.secondary)
        }.accessibilityIdentifier("manga-search-progress")
    }
    private func sourceResults(_ source: MangaSourceReference) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                NavigationLink(value: MangaSourceBrowseRoute(source: source, initialQuery: search, linkingTo: linkingTo)) {
                    HStack(spacing: 8) {
                        Text(source.name).font(.headline).foregroundStyle(.primary)
                        Text(source.language.uppercased()).font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.right").foregroundStyle(MangaStyle.accent)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("All results from \(source.name), \(source.language.uppercased())")
                    .accessibilityIdentifier("manga-search-source-\(source.sourceID)")
                Button { Task { await reading.pin(source) } } label: {
                    Image(systemName: reading.state.pinnedSources.contains(source.id) ? "pin.fill" : "pin").frame(width: 44, height: 44)
                }.buttonStyle(.plain).foregroundStyle(MangaStyle.accent).disabled(reading.unreadable)
                    .accessibilityLabel((reading.state.pinnedSources.contains(source.id) ? "Unpin " : "Pin ") + source.name)
            }
            if model.loading.contains(source.id) { ProgressView("Searching…").font(.caption) }
            else if model.queued.contains(source.id) { Text("Waiting to search…").font(.caption).foregroundStyle(.secondary) }
            else if model.verificationRequired.contains(source.id) { verificationAction(source) }
            else if let error = model.errors[source.id] {
                Text(error).font(.caption).foregroundStyle(.orange)
                NavigationLink("Open source to retry", value: MangaSourceBrowseRoute(source: source, initialQuery: search, linkingTo: linkingTo)).font(.caption)
            } else if let page = model.results[source.id] {
                if page.mangas.isEmpty { Text("No results found").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 12) }
                else {
                    let titles = Array(page.mangas.prefix(otherQueries.isEmpty ? 8 : 12)).map { MangaTitleReference(source: source, manga: $0) }
                    let closest = best(in: source)
                    posters(closest.map { top in [top.title] + titles.filter { $0.id != top.title.id } } ?? titles, best: closest)
                }
            }
        }.accessibilityElement(children: .contain)
            .accessibilityIdentifier("manga-search-group-" + source.id)
    }
    @ViewBuilder private func verificationAction(_ source: MangaSourceReference) -> some View {
        let label = "Verify " + source.name
        if verifier.isChecking(source) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Verifying \(source.name)…").font(.caption).foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine).accessibilityIdentifier("website-checking-\(source.sourceID)")
        } else if let digest = extensions.installed(source.extensionID)?.descriptor.sha256,
           MangaRuntime.challengedPage(source: MangaRuntime.sessionKey(apkSHA256: digest, sourceID: source.sourceID)) != nil {
            Button(label, systemImage: "checkmark.shield") { verifying = source }
                .font(.caption).buttonStyle(.bordered)
        } else {
            // Some extensions draw their own check inside the foreground
            // search. Let that source show its interactive sheet.
            NavigationLink(value: MangaSourceBrowseRoute(source: source, initialQuery: search, linkingTo: linkingTo)) {
                Label(label, systemImage: "checkmark.shield")
            }.font(.caption)
        }
    }
    private func posters(_ titles: [MangaTitleReference], best: (title: MangaTitleReference, match: SeriesMatch)? = nil) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(titles) { title in
                    posterLink(title) {
                        VStack(alignment: .leading, spacing: 5) {
                            MangaCover(title: title, width: 120).frame(width: 120, height: 174).clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(alignment: .topLeading) {
                                    if title.id == origin?.id { posterTag("This series", tint: Theme.accent) }
                                    else if let best, best.title.id == title.id {
                                        posterTag(best.match.confidence == .possible ? "Possible match" : "Best match",
                                                  tint: best.match.confidence == .possible ? .orange : .green)
                                    }
                                }
                            // Every card keeps room for two title lines and the
                            // chapter count, so a shelf's cards stay one size.
                            Text(title.manga.title).font(.caption.weight(.semibold)).lineLimit(2, reservesSpace: true)
                                .multilineTextAlignment(.leading).foregroundStyle(.primary)
                            Text(title.source.name).font(.caption2).lineLimit(1).foregroundStyle(MangaStyle.accent)
                            Text(chapterCount(counts[title.id])).font(.caption2.weight(.medium)).lineLimit(1)
                                .monospacedDigit().foregroundStyle(.secondary)
                                .accessibilityHidden(counts[title.id] == nil)
                        }.frame(width: 120, alignment: .leading)
                    }.buttonStyle(.plain).accessibilityIdentifier("unified-source-title-" + title.source.sourceID + "-" + title.manga.url)
                }
            }
        }
    }
    /// With an origin series, a result opens the comparison, where it can be linked,
    /// replace the origin's source or be opened; otherwise it opens its page.
    @ViewBuilder private func posterLink<Label: View>(_ title: MangaTitleReference, @ViewBuilder label: () -> Label) -> some View {
        if let origin, title.id != origin.id {
            NavigationLink(value: MangaMigrationRoute(from: origin, to: title), label: label)
        } else {
            NavigationLink(value: MangaTitleRoute(title: title, linkingTo: linkingTo), label: label)
        }
    }
    private func chapterCount(_ count: Int?) -> String {
        guard let count else { return " " }
        return count == 1 ? "1 chapter" : "\(count) chapters"
    }
    private func posterTag(_ text: String, tint: Color) -> some View {
        Text(text).font(.caption2.weight(.bold)).foregroundStyle(.black)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(tint, in: Capsule()).padding(6)
    }
    /// Loads the closest titles' chapter lists, one at a time, quietly.
    private func countChapters(_ titles: [MangaTitleReference]) async {
        for title in titles where counts[title.id] == nil {
            guard !Task.isCancelled else { return }
            if let book = try? await MigrationBookCache.shared.load(title, extensions: extensions) { counts[title.id] = book.chapters.count }
        }
    }
}
