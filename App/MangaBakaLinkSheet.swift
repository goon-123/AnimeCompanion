import SwiftUI
import AnimeCore

/// What the person chose when linking a source to MangaBaka.
struct MangaBakaLinkChoice {
    let target: MangaSourceLinkTarget
    /// Also keep the series in My Library on this device.
    let saves: Bool
    /// The source that already has this MangaBaka link, to add this one beside it.
    let joins: MangaTitleReference?
}

/// Finds a source title's MangaBaka entry: searches one title or several,
/// joins the results, and ranks them by everything known about both.
@MainActor
final class MangaBakaLinkModel: ObservableObject {
    @Published private(set) var results: [MangaBakaSeries] = []
    @Published private(set) var ranked: [MangaBakaMatch] = []
    @Published private(set) var searching = false
    @Published private(set) var error: String?
    /// The title being searched, to say which one found nothing.
    @Published private(set) var searched: [String] = []
    private var suggested: [MangaBakaSeries] = []
    private var covers: [Int: UInt64] = [:]
    private var print: SeriesFingerprint?
    private var generation = UUID()
    /// Results by title and content filter, kept for ten minutes so going back to
    /// a title, or opening the sheet again, asks MangaBaka nothing.
    private static var cache: [String: (stored: Date, items: [MangaBakaSeries])] = [:]

    func describe(_ print: SeriesFingerprint, library: [MangaBakaSeries], filter: MangaBakaContentFilter) async {
        self.print = print
        let candidates = library.filter { $0.type != "novel" && $0.isVisible(contentFilter: filter) }
        // Entries already in the reading list that look like this series come up without a search.
        suggested = await Task.detached(priority: .userInitiated) {
            MangaBakaMatcher.rank(candidates, for: print).filter { $0.match != nil }.prefix(6).map(\.series)
        }.value
        rank(library: Set(library.map(\.id)))
    }

    /// `automatic` goes through the titles until one finds a likely match; otherwise every title is searched.
    func search(_ queries: [String], automatic: Bool, debounce: Bool, api: MangaBakaClient, filter: MangaBakaContentFilter, library: Set<Int>) async {
        let token = UUID(); generation = token
        error = nil
        guard !queries.isEmpty else { results = []; searched = []; searching = false; rank(library: library); return }
        if debounce { do { try await Task.sleep(for: .milliseconds(450)) } catch { return } }
        guard generation == token else { return }
        searching = true; searched = []
        defer { if generation == token { searching = false } }
        var found: [MangaBakaSeries] = [], seen = Set<Int>()
        for query in queries {
            do {
                let items = try await Self.load(query, api: api, filter: filter)
                try Task.checkCancellation()
                guard generation == token else { return }
                found += items.filter { $0.type != "novel" && $0.isVisible(contentFilter: filter) && seen.insert($0.id).inserted }
                searched.append(query)
                results = found; rank(library: library)
                if automatic, ranked.contains(where: { ($0.match?.confidence ?? .possible) >= .likely }) { break }
            } catch is CancellationError { return }
            catch {
                guard generation == token, !Task.isCancelled else { return }
                // What earlier titles found still helps.
                if found.isEmpty { results = []; self.error = error.localizedDescription; rank(library: library) }
                break
            }
        }
        await compareCovers(token: token, library: library)
    }
    static func forget() { cache = [:] }

    private static func load(_ query: String, api: MangaBakaClient, filter: MangaBakaContentFilter) async throws -> [MangaBakaSeries] {
        let key = SeriesTitleOption.key(query) + "|" + filter.saved
        if let hit = cache[key], Date().timeIntervalSince(hit.stored) < 600 { return hit.items }
        let items = try await api.browse(MangaBakaQuery(text: query), page: 1, limit: 20, contentFilter: filter).items
        if cache.count >= 60 { cache.removeAll() }
        cache[key] = (Date(), items)
        return items
    }

    /// Covers support a match the titles already suggest. Only the closest few are compared, from pictures the list shows anyway.
    private func compareCovers(token: UUID, library: Set<Int>) async {
        guard print?.cover != nil else { return }
        for item in ranked.prefix(6) where covers[item.id] == nil {
            guard let url = item.series.coverURL, let bitmap = try? await ArtworkPipeline.shared.image(at: url, pixels: 192) else { continue }
            guard generation == token, !Task.isCancelled else { return }
            let hash = await Task.detached(priority: .utility) { CoverFingerprints.hash(image: bitmap.image) }.value
            if let hash { covers[item.id] = hash }
        }
        guard generation == token else { return }
        rank(library: library)
    }

    private func rank(library: Set<Int>) {
        guard let print else { ranked = results.map { MangaBakaMatch(series: $0, match: nil) }; return }
        let all = MangaBakaMatcher.rank(suggested + results, for: print, covers: covers)
        // Among equally likely matches, one already in the reading list comes first.
        func level(_ match: MangaBakaMatch) -> Int { (match.match?.confidence.rawValue ?? 0) * 2 + (library.contains(match.id) ? 1 : 0) }
        ranked = all.enumerated().sorted { a, b in
            let x = level(a.element), y = level(b.element)
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
    }
}

/// Links a source's title to its MangaBaka entry. Best matches come first, with
/// why each was suggested; the rest of the reading list stays out of the way
/// until it's opened. Nothing is linked before the comparison is confirmed.
struct MangaBakaLinkSheet: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var catalog: SavedCatalog
    @Environment(\.dismiss) private var dismiss
    let title: MangaTitleReference
    /// Called once the link is saved; the caller saves the series after the sheet closes.
    let onLinked: (MangaBakaLinkChoice) -> Void
    @StateObject private var model = MangaBakaLinkModel()
    @State private var options: [SeriesTitleOption] = []
    @State private var query = ""
    @State private var searchesAll = false
    /// The titles are tried in order until the person picks or types one.
    @State private var automatic = true
    @State private var signingIn = false
    @State private var picked: MangaBakaSeries?
    @State private var showsOthers = false
    @State private var browsesLibrary = false
    @State private var libraryQuery = ""
    @State private var retry = 0

    private var filter: MangaBakaContentFilter { preferences.mangaBakaContent }
    private var libraryIDs: Set<Int> { Set(account.library.compactMap { $0.series?.id ?? $0.seriesID }).union(account.entries.keys) }
    private struct SearchKey: Equatable { let queries: [String]; let automatic: Bool; let connection: UUID; let retry: Int }
    private var queries: [String] {
        automatic ? SeriesTitleOptions.searchAll(options) : SeriesTitleSearchField.queries(query, all: searchesAll, options: options)
    }
    private var library: [MangaBakaSeries] {
        let text = libraryQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return account.library.compactMap(\.series).filter { series in
            series.type != "novel" && series.isVisible(contentFilter: filter)
                && (text.isEmpty || series.everyTitle.contains { $0.localizedCaseInsensitiveContains(text) })
        }.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
    }

    var body: some View {
        List {
            Section { source }
            if !account.connected {
                Section {
                    Button("Connect MangaBaka") { signingIn = true }
                } footer: { Text("Linking needs your MangaBaka account.") }
            } else {
                Section {
                    SeriesTitleSearchField(query: Binding(get: { query }, set: { value in
                        if value != query { automatic = false }
                        query = value
                    }), searchesAll: Binding(get: { searchesAll }, set: { value in
                        if value { automatic = false }
                        searchesAll = value
                    }), options: options, prompt: "Search MangaBaka", identifier: "manga-link-search", original: title.manga.title)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                matches
                readingList
            }
        }
        .navigationTitle("Link to MangaBaka").navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .refreshable { MangaBakaLinkModel.forget(); retry += 1; await account.loadSourceLinkingLibrary(refresh: true) }
        .task {
            guard options.isEmpty else { return }
            options = reading.titleOptions(for: title)
            query = options.first?.text ?? title.manga.title
        }
        .task(id: account.connectionID) { await links.load(); await account.loadSourceLinkingLibrary() }
        .task(id: "\(account.library.count)|\(account.connectionID)") {
            let cover = await CoverFingerprints.ofShownCover(title, extensions: extensions)
            await model.describe(SeriesFingerprint(title: title, identity: catalog.identities[title.id], cover: cover),
                                 library: account.library.compactMap(\.series), filter: filter)
        }
        .task(id: SearchKey(queries: queries, automatic: automatic, connection: account.connectionID, retry: retry)) {
            guard account.connected, !options.isEmpty else { return }
            await model.search(queries, automatic: automatic, debounce: !automatic && !searchesAll, api: account.api, filter: filter, library: libraryIDs)
        }
        .navigationDestination(item: $picked) { series in
            MangaBakaLinkConfirmation(title: title, series: series, match: model.ranked.first { $0.id == series.id }?.match) { choice in
                onLinked(choice); dismiss()
            }
        }
        .sheet(isPresented: $signingIn) {
            AppNavigationStack { MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { signingIn = false } } } }
        }
    }

    private var source: some View {
        HStack(alignment: .top, spacing: 12) {
            MangaCover(title: title, width: 58).frame(width: 58, height: 84).clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(title.manga.title).font(.headline).lineLimit(3)
                Text(title.source.name + " · " + title.source.language.uppercased()).font(.caption.weight(.medium)).foregroundStyle(MangaStyle.accent)
                if let credit = title.manga.creditLine { Text(credit).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                let facts = [SeriesKind(field: title.manga.genre)?.label, title.manga.publicationStatus.isKnown ? title.manga.publicationStatus.label : nil].compactMap { $0 }
                if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .combine).accessibilityIdentifier("manga-link-origin")
    }

    @ViewBuilder private var matches: some View {
        let best = model.ranked.filter { $0.match != nil }, others = model.ranked.filter { $0.match == nil }
        if !best.isEmpty {
            Section {
                ForEach(best) { row($0) }
            } header: { Text("Best matches") } footer: {
                Text("Matched by titles, authors, covers, year, type and status. Tap one to compare before linking.")
            }
        }
        if !others.isEmpty {
            Section {
                if best.isEmpty || showsOthers { ForEach(others) { row($0) } }
                else {
                    Button { withAnimation { showsOthers = true } } label: {
                        Label("Show \(others.count) other \(others.count == 1 ? "result" : "results")", systemImage: "chevron.down")
                    }.accessibilityIdentifier("manga-link-other-results")
                }
            } header: { Text(best.isEmpty ? "MangaBaka results" : "Other results") }
        }
        Section {
            if model.searching { HStack(spacing: 10) { ProgressView(); Text("Searching MangaBaka…").foregroundStyle(.secondary) } }
            else if let error = model.error {
                Text(error).font(.caption).foregroundStyle(.orange)
                Button("Retry search") { retry += 1 }
            } else if model.results.isEmpty, !model.searched.isEmpty {
                Text(model.searched.count > 1 ? "MangaBaka has nothing under any of \(model.searched.count) titles."
                                              : "No MangaBaka results for “\(model.searched[0])”.").foregroundStyle(.secondary)
                if !automatic, !searchesAll, SeriesTitleOptions.searchAll(options).count > 1 {
                    Button("Search all titles") { searchesAll = true }
                }
            }
        }
    }

    @ViewBuilder private var readingList: some View {
        Section {
            DisclosureGroup(isExpanded: $browsesLibrary) {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
                    TextField("Filter your reading list", text: $libraryQuery).autocorrectionDisabled()
                        .accessibilityIdentifier("manga-link-library-filter")
                }
                ForEach(library) { series in
                    Button { picked = series } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(series.displayTitle).foregroundStyle(.primary)
                            if let name = linkedSource(series) { Text("Linked: " + name).font(.caption).foregroundStyle(.secondary) }
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("manga-link-library-entry-\(series.id)")
                }
                if account.loadingLibrary { ProgressView("Loading your reading list…") }
                else if library.isEmpty { Text(libraryQuery.isEmpty ? "Your reading list is empty." : "Nothing matches.").foregroundStyle(.secondary) }
                AutomaticPageFooter(cursor: account.library.count, ready: account.hasMoreLibrary && !account.loadingLibrary && account.libraryError == nil) {
                    await account.loadSourceLinkingLibrary()
                }.id(account.connectionID)
                if let error = account.libraryError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                    Button("Retry") { Task { await account.loadSourceLinkingLibrary(refresh: true) } }
                }
            } label: {
                Label("Choose from your reading list", systemImage: "checklist")
            }.accessibilityIdentifier("manga-link-browse-library")
        }
    }

    private func linkedSource(_ series: MangaBakaSeries) -> String? {
        account.sourceLinkTarget(for: series).flatMap { links.link(for: $0)?.title.source.name }
    }

    private func row(_ item: MangaBakaMatch) -> some View {
        let series = item.series
        return Button { picked = series } label: {
            HStack(alignment: .top, spacing: 12) {
                MangaBakaCover(series: series, width: 52, cornerRadius: 8)
                VStack(alignment: .leading, spacing: 4) {
                    Text(series.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                    Text(MangaBakaLinkText.facts(series)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let match = item.match {
                        Text(match.confidence.label).font(.caption.weight(.semibold))
                            .foregroundStyle(match.confidence == .possible ? Color.secondary : MangaStyle.accent)
                        Text(match.reasons.map(\.label).joined(separator: " · ")).font(.caption2)
                            .foregroundStyle(match.reasons.contains(where: \.isCaution) ? Color.orange : Color.secondary).lineLimit(2)
                    }
                    if libraryIDs.contains(series.id) {
                        Label("In your reading list", systemImage: "checklist").font(.caption2).foregroundStyle(StatusPalette.green)
                    }
                    if let name = linkedSource(series) {
                        Label("Linked to " + name, systemImage: "link").font(.caption2).foregroundStyle(LinkStyle.tint)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 4)
            }.padding(.vertical, 3).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("manga-link-catalog-\(series.id)")
    }
}

enum MangaBakaLinkText {
    static func facts(_ series: MangaBakaSeries) -> String {
        [series.formatLabel, series.year.map(String.init), series.statusLabel, series.authors.first].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The source's title beside the MangaBaka entry, and three separate choices:
/// linking the entry (always), keeping the series on this device, and adding it
/// to the MangaBaka reading list.
private struct MangaBakaLinkConfirmation: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    let title: MangaTitleReference
    let series: MangaBakaSeries
    let match: SeriesMatch?
    let done: (MangaBakaLinkChoice) -> Void
    @State private var saves = true
    @State private var adds: MangaBakaReadingStatus?
    @State private var replaces = false
    @State private var working = false
    @State private var error: String?

    private var target: MangaSourceLinkTarget? { account.sourceLinkTarget(for: series) }
    /// Another series' source that holds this MangaBaka link now.
    private var existing: MangaSourceLink? {
        guard let link = target.flatMap({ links.link(for: $0) }) else { return nil }
        return link.title.id == title.id || reading.linkedSources(of: title.id).contains { $0.id == link.title.id } ? nil : link
    }
    private var entry: MangaBakaLibraryEntry? { account.entries[series.id] ?? account.library.first { ($0.series?.id ?? $0.seriesID) == series.id } }
    private var saved: Bool { reading.linkedSources(of: title.id).contains(where: \.saved) }
    private var joins: Bool { existing != nil && !replaces }

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    column(role: title.source.name, name: title.manga.title,
                           facts: [SeriesKind(field: title.manga.genre)?.label, title.manga.publicationStatus.isKnown ? title.manga.publicationStatus.label : nil],
                           author: title.manga.creditLine) {
                        MangaCover(title: title, width: 130).frame(width: 118, height: 171).clipShape(RoundedRectangle(cornerRadius: 11))
                    }
                    Image(systemName: "link").font(.headline).foregroundStyle(LinkStyle.tint).padding(.top, 92).accessibilityHidden(true)
                    column(role: "MangaBaka", name: series.displayTitle,
                           facts: [series.formatLabel, series.year.map(String.init), series.statusLabel],
                           author: series.authors.isEmpty ? nil : series.authors.prefix(2).joined(separator: ", ")) {
                        MangaBakaCover(series: series, width: 118, cornerRadius: 11)
                    }
                }.padding(.vertical, 6)
                if let match {
                    VStack(alignment: .leading, spacing: 10) {
                        MatchConfidenceLabel(confidence: match.confidence)
                        MatchReasonChips(reasons: match.reasons)
                    }.padding(.vertical, 4)
                } else {
                    Label("Nothing here shows these are the same series. Check the covers and titles before linking.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            if let existing {
                Section {
                    Picker("Linked now", selection: $replaces) {
                        Text("Add beside \(existing.title.source.name)").tag(false)
                        Text("Replace \(existing.title.source.name)").tag(true)
                    }.pickerStyle(.inline).labelsHidden().accessibilityIdentifier("manga-link-existing")
                } header: { Text("Already linked to \(existing.title.source.name)") } footer: {
                    Text(replaces ? "MangaBaka progress moves to \(title.source.name). \(existing.title.source.name) keeps its own reading progress."
                                  : "Both become sources of one series. \(existing.title.source.name) keeps the MangaBaka link and its progress.")
                }
            }
            Section {
                Label("Titles, covers and details come from MangaBaka", systemImage: "link").font(.subheadline)
                if saved { Label("Already in My Library on this device", systemImage: "bookmark.fill").font(.subheadline).foregroundStyle(.secondary) }
                else {
                    Toggle(isOn: Binding(get: { saves || joins }, set: { saves = $0 })) { Label("Save to My Library", systemImage: "bookmark") }
                        .disabled(joins).tint(MangaStyle.accent).accessibilityIdentifier("manga-link-save")
                }
                if let entry {
                    Label(MangaBakaReadingStatus(rawValue: entry.state).map { "In your reading list as \($0.label)" } ?? "In your reading list", systemImage: "checklist").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Picker(selection: $adds) {
                        Text("Don't add").tag(MangaBakaReadingStatus?.none)
                        ForEach([MangaBakaReadingStatus.reading, .planToRead, .completed, .paused, .rereading], id: \.self) {
                            Text($0.label).tag(MangaBakaReadingStatus?.some($0))
                        }
                    } label: { Label("Reading list", systemImage: "checklist") }
                        .accessibilityIdentifier("manga-link-add-to-list")
                }
            } header: { Text("What this does") } footer: {
                Text("Linking alone doesn't change your MangaBaka reading list. Entries you add are private.")
            }
            if let error = error ?? links.error { Section { Text(error).foregroundStyle(.orange) } }
        }
        .navigationTitle("Compare").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(action: apply) {
                HStack(spacing: 8) {
                    if working { ProgressView().tint(.black) }
                    Text(working ? "Linking…" : joins ? "Link as another source" : "Link to MangaBaka").font(.headline)
                }.frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(MangaStyle.accent).foregroundStyle(Theme.onAccent)
            .disabled(working || links.unreadable || links.loading || target == nil)
            .accessibilityIdentifier("manga-link-confirm")
            .padding(.horizontal, 20).padding(.vertical, 10).background(.bar)
        }
        .interactiveDismissDisabled(working)
    }

    private func column<Cover: View>(role: String, name: String, facts: [String?], author: String?, @ViewBuilder cover: () -> Cover) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(role.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
            cover()
            Text(name).font(.subheadline.weight(.semibold)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            if let author { Text(author).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            let text = facts.compactMap { $0 }.joined(separator: " · ")
            if !text.isEmpty { Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func apply() {
        guard let target, !working else { return }
        let connection = account.connectionID, joined = joins ? existing?.title : nil, status = entry == nil ? adds : nil
        let choice = MangaBakaLinkChoice(target: target, saves: !saved && (saves || joined != nil), joins: joined)
        working = true; error = nil
        Task {
            defer { working = false }
            do {
                if let status, try await account.loadEntry(series) == nil {
                    let update = try MangaBakaLibraryUpdate(state: status.rawValue, chapter: nil, volume: nil, rating: nil, note: nil, isPrivate: true)
                    try await account.save(series, update: update, existing: false, expectedConnection: connection)
                    Task { await account.loadSourceLinkingLibrary(refresh: true) }
                }
            } catch is CancellationError { return }
            catch { self.error = error.localizedDescription; return }
            guard connection == account.connectionID else { return }
            // A source added beside another shares that one's link.
            if joined == nil { guard await links.setSource(title, for: target) else { return } }
            done(choice)
        }
    }
}
