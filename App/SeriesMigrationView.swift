import SwiftUI
import AnimeCore

/// The migration page's work: which series to move, the replacements found
/// for them, and the moves the person confirmed. Nothing moves until the
/// person confirms, and a source that fails to load is only reported.
@MainActor
final class SeriesMigrationModel: ObservableObject {
    enum Step: Equatable { case choose, review, applying, done }
    enum Search: Equatable { case waiting, searching, done, failed(String) }

    struct Candidate: Identifiable {
        let title: MangaTitleReference
        let match: SeriesMatch
        var id: String { title.id }
    }

    struct Item: Identifiable {
        /// The library entry's ID.
        let id: String
        /// The source the series moves from.
        let from: MangaTitleReference
        /// Sources already in the series, never offered as replacements.
        let excluded: Set<String>
        var search = Search.waiting
        var candidates: [Candidate] = []
        var chosen: MangaTitleReference?
        var book: MigrationBookCache.Book?
        var bookError: String?
        var loadingBook = false
        var include = false
        /// This series' own choice; nil follows the page's choice.
        var mode: MangaMigrationMode?
        var chosenMatch: SeriesMatch? { candidates.first { $0.id == chosen?.id }?.match }
        var ready: Bool { include && chosen != nil && book != nil }
    }

    struct Failure: Identifiable {
        let id: String
        let title: String
        let message: String
    }

    /// A source whose website wants a check before it answers, and the session
    /// it had then: once that changes, it's asked again.
    struct Blocked: Identifiable, Equatable {
        let source: MangaSourceReference
        let revision: String
        var id: String { source.id }
        static func == (left: Self, right: Self) -> Bool { left.id == right.id && left.revision == right.revision }
    }

    @Published var step = Step.choose
    @Published var selection = Set<String>()
    @Published var items: [Item] = []
    @Published var mode = MangaMigrationMode.replace
    /// Sources checked on this page, by record ID.
    @Published private(set) var checked: [String: SeriesSourceHealth] = [:]
    @Published private(set) var checkDone = 0
    @Published private(set) var checkTotal = 0
    @Published private(set) var searched = 0
    @Published private(set) var applied = 0
    @Published private(set) var applyTotal = 0
    @Published private(set) var moved: [SeriesMigrationOutcome] = []
    @Published private(set) var failures: [Failure] = []
    @Published private(set) var undone = false
    @Published private(set) var undoing = false
    /// Sources left out so far because of a website check.
    @Published private(set) var blocked: [Blocked] = []
    /// Sources being asked again after their check, by name.
    @Published private(set) var askingAgain: [String] = []
    /// The source to move from, by library entry, where the person chose it (a series page).
    var chosenSources: [String: String] = [:]
    private var checking: Task<Void, Never>?
    private var searching: Task<Void, Never>?
    private var retries: [Task<Void, Never>] = []
    private var checkedRecords: [MangaReadingRecord] = []

    var isSearching: Bool { searched < items.count && step == .review }
    var readyCount: Int { items.filter(\.ready).count }

    func stop() { checking?.cancel(); stopSearching() }
    private func stopSearching() {
        searching?.cancel()
        retries.forEach { $0.cancel() }
        retries = []; askingAgain = []
    }

    // MARK: Website checks

    private func note(_ sources: [MangaSourceReference], extensions: MangaExtensionStore) {
        for source in sources where !blocked.contains(where: { $0.id == source.id }) {
            blocked.append(Blocked(source: source, revision: extensions.searchRevision(source)))
        }
    }

    /// Asks the sources again whose website was verified since they were stopped.
    func sessionsChanged(extensions: MangaExtensionStore, reading: MangaReadingStore, catalog: SavedCatalog) {
        let ready = blocked.filter { extensions.searchRevision($0.source) != $0.revision }.map(\.source)
        if !ready.isEmpty { askAgain(ready, extensions: extensions, reading: reading, catalog: catalog) }
    }

    /// Asks only these sources, for every series on the page, after what's
    /// already under way. What other sources found stays.
    func askAgain(_ sources: [MangaSourceReference], extensions: MangaExtensionStore, reading: MangaReadingStore, catalog: SavedCatalog) {
        let ids = Set(sources.map(\.id))
        blocked.removeAll { ids.contains($0.id) }
        let earlier = [step == .choose ? checking : searching].compactMap { $0 } + retries
        switch step {
        case .choose:
            let records = checkedRecords.filter { ids.contains($0.title.source.id) }
            retries.append(Task { [weak self] in
                for task in earlier { await task.value }
                guard let self, !Task.isCancelled, self.step == .choose else { return }
                self.check(records, extensions: extensions, reading: reading, again: true)
            })
        case .review:
            retries.append(Task { [weak self] in
                for task in earlier { await task.value }
                guard let self, !Task.isCancelled, self.step == .review else { return }
                self.askingAgain = sources.map(\.name)
                let search = InstalledMangaSearchModel()
                for item in self.items where !Task.isCancelled {
                    if let chosen = item.chosen, item.book == nil, ids.contains(chosen.source.id) {
                        await self.choose(chosen, for: item.id, extensions: extensions, reading: reading, automatic: true, force: true)
                    } else {
                        await self.find(item.id, sources: sources, search: search, extensions: extensions, reading: reading, catalog: catalog, again: true)
                    }
                }
                if !Task.isCancelled { self.askingAgain = [] }
            })
        case .applying, .done: break
        }
    }

    /// The source a series moves from: one that isn't working, else the one it opens with.
    func source(toReplace entry: MangaLibraryEntry, extensions: MangaExtensionStore) -> MangaReadingRecord {
        if let id = chosenSources[entry.id], let record = entry.sources.first(where: { $0.id == id }) { return record }
        return entry.sources.first { SeriesSourceHealth.of($0, extensions: extensions, checked: checked).needsAttention } ?? entry.primary
    }

    func health(_ record: MangaReadingRecord, extensions: MangaExtensionStore) -> SeriesSourceHealth {
        SeriesSourceHealth.of(record, extensions: extensions, checked: checked)
    }

    // MARK: Checking sources

    /// Loads each series' source quietly to see which still work. It only
    /// reports what it finds: a source that's down for a while is never moved.
    func check(_ records: [MangaReadingRecord], extensions: MangaExtensionStore, reading: MangaReadingStore, again: Bool = false) {
        if !again { blocked = []; checkedRecords = records }
        var seen = Set<String>()
        let due = records.filter { extensions.canRead($0.title) && seen.insert($0.id).inserted }.map(\.title)
        checking?.cancel()
        checkDone = 0; checkTotal = due.count
        guard !due.isEmpty else { return }
        checking = Task { [weak self] in
            await withTaskGroup(of: (String, SeriesSourceHealth).self) { group in
                var queue = due.makeIterator()
                for _ in 0..<3 {
                    guard let title = queue.next() else { break }
                    group.addTask { await Self.probe(title, extensions: extensions, reading: reading) }
                }
                while let (id, health) = await group.next() {
                    guard let self, !Task.isCancelled else { group.cancelAll(); return }
                    self.checked[id] = health
                    if health == .verification, let title = due.first(where: { $0.id == id }) { self.note([title.source], extensions: extensions) }
                    self.checkDone += 1
                    if let next = queue.next() {
                        group.addTask { await Self.probe(next, extensions: extensions, reading: reading) }
                    }
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.checkTotal = 0
        }
    }

    private static func probe(_ title: MangaTitleReference, extensions: MangaExtensionStore,
                              reading: MangaReadingStore) async -> (String, SeriesSourceHealth) {
        do {
            try await MangaRuntime.$quietSourceLoad.withValue(true) {
                try await LinkedSourcesLoader.fetch(title, extensions: extensions, reading: reading)
            }
            return (title.id, (reading.record(title.id)?.chapterDigest?.count ?? 0) == 0 ? .empty : .ok)
        } catch {
            return (title.id, MangaExtensionError.needsWebsiteVerification(error) ? .verification : .failed(error.localizedDescription))
        }
    }

    // MARK: Finding replacements

    func findReplacements(for entries: [MangaLibraryEntry], extensions: MangaExtensionStore, reading: MangaReadingStore,
                          catalog: SavedCatalog, allowMature: Bool) {
        stopSearching()
        blocked = []
        items = entries.map { entry in
            Item(id: entry.id, from: source(toReplace: entry, extensions: extensions).title,
                 excluded: Set(entry.sources.map(\.title.source.id)))
        }
        searched = 0; undone = false; moved = []; failures = []
        step = .review
        let sources = MangaBulkSearch.sources(in: extensions.state.installations, allowMature: allowMature,
                                              pinned: reading.state.pinnedSources, pinnedOnly: false)
        let ids = items.map(\.id)
        searching = Task { [weak self] in
            let search = InstalledMangaSearchModel()
            for id in ids {
                guard let self, !Task.isCancelled else { return }
                await self.find(id, sources: sources, search: search, extensions: extensions, reading: reading, catalog: catalog)
                self.searched += 1
            }
        }
    }

    /// Searches with the series' title, then its other titles while nothing
    /// looks like the same story.
    private func find(_ id: String, sources: [MangaSourceReference], search: InstalledMangaSearchModel,
                      extensions: MangaExtensionStore, reading: MangaReadingStore, catalog: SavedCatalog,
                      extra: String? = nil, again: Bool = false) async {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items[index]
        items[index].search = .searching
        let print = SeriesFingerprint(title: reading.record(item.from.id)?.title ?? item.from, identity: catalog.identities[item.from.id])
        let targets = sources.filter { !item.excluded.contains($0.id) }
        guard !targets.isEmpty else {
            items[index].search = again ? item.search : .failed("No other installed source is turned on.")
            return
        }
        let sessions = targets.map { extensions.searchRevision($0) }
        var queries: [String] = []
        for text in ([extra].compactMap { $0 } + print.titles) {
            let query = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
            if !query.isEmpty, !queries.contains(where: { $0.caseInsensitiveCompare(query) == .orderedSame }) { queries.append(query) }
        }
        var found = item.candidates.map(\.title)
        var failed = 0
        for query in queries.prefix(extra == nil ? 3 : 1) {
            await search.search(query, sources: targets, extensions: extensions)
            if Task.isCancelled { return }
            failed = search.errors.count + search.verificationRequired.count
            note(targets.filter { search.verificationRequired.contains($0.id) }, extensions: extensions)
            for source in targets {
                if let page = search.results[source.id] {
                    found += page.mangas.prefix(10).map { MangaTitleReference(source: source, manga: $0) }
                }
            }
            if MangaMigration.rank(found, for: print).first.map({ $0.match.confidence >= .likely }) == true { break }
        }
        let ranked = MangaMigration.rank(found, for: print)
        guard let at = items.firstIndex(where: { $0.id == id }) else { return }
        items[at].candidates = ranked.prefix(12).map { Candidate(title: $0.title, match: $0.match) }
        if again && ranked.isEmpty { items[at].search = item.search }
        else { items[at].search = ranked.isEmpty && failed == targets.count ? .failed("Every source failed to search. Try again later.") : .done }
        // A website verified during the search left its answers out of it.
        let renewed = zip(targets, sessions).filter { extensions.searchRevision($0) != $1 }.map { $0.0 }
        if !renewed.isEmpty { askAgain(renewed, extensions: extensions, reading: reading, catalog: catalog) }
        if items[at].chosen == nil, let best = ranked.first, best.match.confidence >= .likely {
            await choose(best.title, for: id, extensions: extensions, reading: reading, automatic: true)
        }
    }

    /// Searches one series again with text the person typed.
    func search(_ text: String, for id: String, extensions: MangaExtensionStore, reading: MangaReadingStore,
                catalog: SavedCatalog, allowMature: Bool) async {
        let sources = MangaBulkSearch.sources(in: extensions.state.installations, allowMature: allowMature,
                                              pinned: reading.state.pinnedSources, pinnedOnly: false)
        await find(id, sources: sources, search: InstalledMangaSearchModel(), extensions: extensions, reading: reading,
                   catalog: catalog, extra: text)
    }

    /// Picks a replacement and loads its chapters, to compare and to move.
    /// A likely match the search picked is only included when everything carries over.
    func choose(_ title: MangaTitleReference, for id: String, extensions: MangaExtensionStore, reading: MangaReadingStore,
                automatic: Bool = false, force: Bool = false) async {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].chosen = title; items[index].book = nil; items[index].bookError = nil; items[index].loadingBook = true
        do {
            let book = try await MigrationBookCache.shared.load(title, extensions: extensions, force: force)
            guard let at = items.firstIndex(where: { $0.id == id }), items[at].chosen?.id == title.id else { return }
            items[at].book = book
            items[at].chosen = MangaTitleReference(source: title.source, manga: book.manga)
            items[at].loadingBook = false
            let record = reading.record(items[at].from.id) ?? MangaReadingRecord(title: items[at].from)
            let transfer = MangaMigration.transfer(from: record, to: book.chapters)
            items[at].include = automatic ? !transfer.needsReview && (items[at].chosenMatch?.confidence ?? .possible) >= .likely : true
        } catch {
            guard let at = items.firstIndex(where: { $0.id == id }), items[at].chosen?.id == title.id else { return }
            items[at].loadingBook = false
            items[at].include = false
            let stopped = MangaExtensionError.needsWebsiteVerification(error)
            if stopped { note([title.source], extensions: extensions) }
            items[at].bookError = stopped
                ? "\(title.source.name) wants a website check before its chapters load."
                : error.localizedDescription
        }
    }

    func transfer(for item: Item, reading: MangaReadingStore) -> MangaMigrationTransfer? {
        guard let book = item.book else { return nil }
        return MangaMigration.transfer(from: reading.record(item.from.id) ?? MangaReadingRecord(title: item.from), to: book.chapters)
    }

    // MARK: Moving

    func apply(reading: MangaReadingStore, links: MangaSourceLinkStore) {
        let chosen = items.filter(\.ready)
        guard !chosen.isEmpty else { return }
        stopSearching()
        applied = 0; applyTotal = chosen.count; moved = []; failures = []; undone = false
        step = .applying
        let batch = mode
        // Moves the person confirmed finish even if the page closes.
        Task { [weak self] in
            for item in chosen {
                guard let to = item.chosen, let book = item.book else { continue }
                let outcome = await SeriesMigrator.apply(from: item.from, to: to, chapters: book.chapters,
                                                         mode: item.mode ?? batch, reading: reading, links: links)
                guard let self else { continue }
                if let outcome { self.moved.append(outcome) }
                else { self.failures.append(Failure(id: item.id, title: item.from.manga.title, message: "Nothing was changed for this series.")) }
                self.applied += 1
            }
            self?.step = .done
        }
    }

    func undoAll(reading: MangaReadingStore, links: MangaSourceLinkStore) async {
        guard !undone, !moved.isEmpty else { return }
        undoing = true
        await SeriesMigrator.undo(moved, reading: reading, links: links)
        undoing = false
        undone = true
    }

    /// Series left where they were: no replacement chosen, or not included.
    var leftBehind: [Item] {
        items.filter { !$0.ready }
    }
}

struct MigrationReviewRoute: Hashable { let id: String }

/// Moves saved series to other sources, one or many at a time: for a source
/// that stopped working, closed or fell behind. Opened from Saved series'
/// management menu, a selection, or a series page.
struct SeriesMigrationView: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = SeriesMigrationModel()
    /// Series to start with, by library entry or record ID.
    var preselected: [String] = []
    /// Goes straight to finding replacements for the preselected series.
    var startsSearching = false
    /// The source to move from, when a series page chose it.
    var from: String? = nil
    /// Called once the page closes with moves that weren't undone, so a series
    /// page can follow its series to the new source.
    var finished: ([SeriesMigrationOutcome]) -> Void = { _ in }
    @State private var query = ""
    @State private var confirming = false
    @State private var started = false
    @State private var verifying: MangaSourceReference?

    private var allowMature: Bool { preferences.mangaBakaContent.allowsMatureSources }
    private var entries: [MangaLibraryEntry] { reading.libraryEntries(showMature: allowMature) }

    var body: some View {
        pages
        .interactiveDismissDisabled(model.step == .applying || (model.step == .review && model.readyCount > 0))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("series-migration")
        .task {
            guard !started else { return }
            started = true
            await reading.load(); await links.load(); await extensions.load(refreshCatalog: false)
            let wanted = Set(preselected)
            let picked = entries.filter { !wanted.isDisjoint(with: [$0.id] + $0.memberIDs) }
            model.selection = Set(picked.map(\.id))
            if let from, let entry = picked.first(where: { $0.memberIDs.contains(from) }) { model.chosenSources[entry.id] = from }
            if startsSearching, !picked.isEmpty {
                model.findReplacements(for: picked, extensions: extensions, reading: reading, catalog: catalog, allowMature: allowMature)
            }
        }
        .onDisappear {
            model.stop()
            if model.step == .done, !model.undone, !model.moved.isEmpty { finished(model.moved) }
        }
        .confirmationDialog(model.readyCount == 1 ? "Migrate 1 series?" : "Migrate \(model.readyCount) series?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button(model.readyCount == 1 ? "Migrate series" : "Migrate \(model.readyCount) series") {
                model.apply(reading: reading, links: links)
            }.accessibilityIdentifier("migration-confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.mode == .replace
                 ? "Each series moves to the source shown, with its read chapters, bookmarks, categories and MangaBaka link. The old sources keep their progress on this device, and you can undo the whole batch right after."
                 : "Each source shown joins its series and opens first. Read chapters carry over by chapter number, and the old sources stay linked.")
        }
    }

    private var pages: some View {
        AppNavigationStack {
            Group {
                switch model.step {
                case .choose: chooseList
                case .review: reviewList
                case .applying, .done: resultsList
                }
            }
            .navigationTitle("Migrate series").navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background(Theme.background)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationDestination(for: MigrationReviewRoute.self) { route in
                MigrationItemReview(model: model, id: route.id)
            }
        }
        .tint(MangaStyle.accent)
        .overlay(alignment: .bottom) { WebsiteCheckPill().padding(.bottom, 84) }
        .sheet(item: $verifying) { source in
            // A new session asks the source again, as an automatic check does.
            MangaSourceSessionView(source: source, verifying: true, onContinue: {})
        }
        .onChange(of: model.blocked.map(\.source.id)) { _, _ in
            MangaAutoVerifier.shared.start(model.blocked.map(\.source), extensions: extensions)
        }
        .onChange(of: model.blocked.map { extensions.searchRevision($0.source) }) { _, _ in
            model.sessionsChanged(extensions: extensions, reading: reading, catalog: catalog)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if model.step == .review {
                Button("Back") { model.stop(); withAnimation(AppMotion.content(reduceMotion)) { model.step = .choose } }
            } else if model.step != .applying {
                Button(model.step == .done ? "Done" : "Cancel") { dismiss() }.accessibilityIdentifier("migration-close")
            }
        }
    }

    // MARK: Choosing series

    private var chooseList: some View {
        let entries = entries
        let shown = query.isEmpty ? entries : entries.filter { entry in
            entry.sources.contains { $0.title.manga.title.localizedCaseInsensitiveContains(query) }
        }
        let attention = shown.filter { model.health(model.source(toReplace: $0, extensions: extensions), extensions: extensions).needsAttention }
        let bySource = Dictionary(grouping: shown) { model.source(toReplace: $0, extensions: extensions).title.source.id }
            .map { (key: $0.key, value: $0.value, name: model.source(toReplace: $0.value[0], extensions: extensions).title.source.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Move series to another source when one stops working, closes or falls behind. Read chapters, bookmarks, categories, history and MangaBaka links come along. Nothing moves until you confirm.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    checkButton(entries)
                }.padding(.vertical, 4)
            }
            if !attention.isEmpty {
                Section {
                    ForEach(attention) { row($0) }
                } header: {
                    sectionHeader("Needs attention", count: attention.count, entries: attention)
                } footer: {
                    if attention.contains(where: { model.health(model.source(toReplace: $0, extensions: extensions), extensions: extensions).mayBeTemporary }) {
                        Text("A website that's down or asking for a check may come back on its own. These series stay where they are unless you move them.")
                    }
                }
            }
            blockedSection
            ForEach(bySource, id: \.key) { group in
                Section {
                    ForEach(group.value) { row($0) }
                } header: {
                    sectionHeader(group.name, count: group.value.count, entries: group.value)
                }
            }
            if entries.isEmpty {
                ContentUnavailableView("No saved series", systemImage: "books.vertical",
                                       description: Text("Save series from a source, then come back to move them."))
            }
        }
        .searchable(text: $query, prompt: "Find a series")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("migration-choose")
    }

    @ViewBuilder private func checkButton(_ entries: [MangaLibraryEntry]) -> some View {
        if model.checkTotal > 0 {
            HStack(spacing: 10) {
                ProgressView(value: Double(model.checkDone), total: Double(max(1, model.checkTotal))).tint(Theme.accent)
                Text("\(model.checkDone) of \(model.checkTotal)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine).accessibilityLabel("Checking sources, \(model.checkDone) of \(model.checkTotal)")
        } else {
            Button {
                model.check(entries.flatMap(\.sources), extensions: extensions, reading: reading)
            } label: {
                Label("Check which sources still work", systemImage: "stethoscope")
            }
            .font(.subheadline.weight(.semibold)).buttonStyle(.borderless)
            .disabled(entries.isEmpty)
            .accessibilityIdentifier("migration-check-sources")
        }
    }

    private func sectionHeader(_ title: String, count: Int, entries: [MangaLibraryEntry]) -> some View {
        let ids = Set(entries.map(\.id))
        let all = ids.isSubset(of: model.selection)
        return HStack {
            Text("\(title) · \(count)")
            Spacer()
            Button(all ? "Deselect" : "Select all") {
                withAnimation(.snappy(duration: 0.2)) {
                    if all { model.selection.subtract(ids) } else { model.selection.formUnion(ids) }
                }
            }.font(.caption.weight(.semibold)).textCase(nil).buttonStyle(.borderless)
        }
    }

    private func row(_ entry: MangaLibraryEntry) -> some View {
        let source = model.source(toReplace: entry, extensions: extensions)
        let health = model.health(source, extensions: extensions)
        let selected = model.selection.contains(entry.id)
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                if selected { model.selection.remove(entry.id) } else { model.selection.insert(entry.id) }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
                MangaCover(title: entry.primary.title, width: 44).frame(width: 44, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.primary.title.manga.title).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                    Text(entry.hasSeveralSources ? "\(source.title.source.name) · \(entry.sources.count) sources" : source.title.source.name)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if health != .ok { SourceHealthBadge(health: health) }
                }
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("migration-series-\(entry.id)")
    }

    /// Sources whose website wants a check, each with its way to finish it.
    @ViewBuilder private var blockedSection: some View {
        if !model.blocked.isEmpty {
            Section {
                ForEach(model.blocked) { item in
                    MigrationBlockedRow(source: item.source, verify: { verifying = item.source }) {
                        model.askAgain([item.source], extensions: extensions, reading: reading, catalog: catalog)
                    }
                }
            } header: { Text("Websites to verify · \(model.blocked.count)") } footer: {
                Text("These sources didn't answer because their website wants a security check. AniNext tries it by itself first; verify the ones left and they're searched again.")
            }
        }
    }

    // MARK: Reviewing replacements

    private var reviewList: some View {
        let ready = model.items.filter(\.ready)
        let review = model.items.filter { !$0.ready && $0.chosen != nil }
        let none = model.items.filter { $0.chosen == nil }
        return List {
            Section {
                Picker("When moving", selection: $model.mode) {
                    Text("Replace source").tag(MangaMigrationMode.replace)
                    Text("Link as another source").tag(MangaMigrationMode.link)
                }.pickerStyle(.segmented).accessibilityIdentifier("migration-mode")
                Text(model.mode == .replace
                     ? "The new source takes the old one's place. The old source keeps its progress on this device."
                     : "The new source joins the series and opens first. The old source stays linked.")
                    .font(.caption).foregroundStyle(.secondary)
                if model.isSearching {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Searching your sources · \(model.searched) of \(model.items.count)").font(.caption).monospacedDigit()
                    }.accessibilityElement(children: .combine).accessibilityIdentifier("migration-searching")
                } else if !model.askingAgain.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Searching \(model.askingAgain.formatted(.list(type: .and)))").font(.caption).lineLimit(2)
                    }.accessibilityElement(children: .combine).accessibilityIdentifier("migration-searching-again")
                }
            }
            blockedSection
            if !ready.isEmpty {
                Section("Ready to move · \(ready.count)") { ForEach(ready) { reviewRow($0) } }
            }
            if !review.isEmpty {
                Section {
                    ForEach(review) { reviewRow($0) }
                } header: { Text("Check these · \(review.count)") } footer: {
                    Text("A possible match, a source that didn't load, or chapters that won't all carry over. Open one to compare and include it.")
                }
            }
            if !none.isEmpty {
                Section {
                    ForEach(none) { reviewRow($0) }
                } header: { Text("No replacement yet · \(none.count)") } footer: {
                    Text("Open a series to search with another title.")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("migration-review")
    }

    private func reviewRow(_ item: SeriesMigrationModel.Item) -> some View {
        HStack(spacing: 10) {
            Button { toggle(item) } label: {
                Image(systemName: item.ready ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(item.ready ? Theme.accent : Color.secondary).frame(width: 32, height: 44)
            }
            .buttonStyle(.borderless).disabled(item.chosen == nil || item.book == nil)
            .accessibilityLabel(item.ready ? "Leave out \(item.from.manga.title)" : "Include \(item.from.manga.title)")
            .accessibilityIdentifier("migration-include-\(item.id)")
            NavigationLink(value: MigrationReviewRoute(id: item.id)) {
                HStack(spacing: 10) {
                    MangaCover(title: item.from, width: 40).frame(width: 40, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
                    Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    if let to = item.chosen {
                        MangaCover(title: to, width: 40).frame(width: 40, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
                    } else {
                        RoundedRectangle(cornerRadius: 7).fill(Theme.surface).frame(width: 40, height: 58)
                            .overlay { Image(systemName: "questionmark").font(.caption).foregroundStyle(.tertiary) }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.from.manga.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(item.from.source.name + " → " + (item.chosen?.source.name ?? "…")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Text(status(item)).font(.caption2.weight(.medium)).foregroundStyle(statusTint(item)).lineLimit(2)
                    }
                }
            }
            .accessibilityIdentifier("migration-item-\(item.id)")
        }
    }

    private func toggle(_ item: SeriesMigrationModel.Item) {
        guard let index = model.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy(duration: 0.2)) { model.items[index].include.toggle() }
    }

    private func status(_ item: SeriesMigrationModel.Item) -> String {
        switch item.search {
        case .waiting: return "Waiting to search"
        case .searching where item.chosen == nil: return "Searching…"
        case .failed(let message): return message
        default: break
        }
        if item.loadingBook { return "Loading chapters…" }
        if let error = item.bookError { return error }
        guard item.chosen != nil else { return item.candidates.isEmpty ? "No match found" : "\(item.candidates.count) possible matches" }
        var parts: [String] = []
        if let match = item.chosenMatch { parts.append(match.confidence.label) }
        if let book = item.book { parts.append("\(book.chapters.count) chapters") }
        if let transfer = model.transfer(for: item, reading: reading) {
            if !transfer.compatible && transfer.hasProgress { parts.append("chapter numbers differ") }
            else if transfer.readBefore > 0 { parts.append("\(transfer.readMatched) of \(transfer.readBefore) read carry over") }
        }
        return parts.joined(separator: " · ")
    }

    private func statusTint(_ item: SeriesMigrationModel.Item) -> Color {
        if item.bookError != nil { return .orange }
        if case .failed = item.search { return .orange }
        if item.ready, let transfer = model.transfer(for: item, reading: reading), !transfer.needsReview { return .green }
        return item.chosen == nil ? .secondary : .orange
    }

    // MARK: Results

    private var resultsList: some View {
        let clean = model.moved.filter { !$0.result.transfer.needsReview }
        let check = model.moved.filter { $0.result.transfer.needsReview }
        let left = model.leftBehind
        return List {
            Section {
                if model.step == .applying {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Moving \(min(model.applied + 1, model.applyTotal)) of \(model.applyTotal)…").font(.headline).monospacedDigit()
                        ProgressView(value: Double(model.applied), total: Double(max(1, model.applyTotal))).tint(Theme.accent)
                    }.padding(.vertical, 4).accessibilityElement(children: .combine).accessibilityIdentifier("migration-progress")
                } else {
                    summary(moved: model.moved.count, review: check.count + left.count, failed: model.failures.count)
                }
            }
            if !clean.isEmpty {
                Section("Moved · \(clean.count)") { ForEach(clean) { outcomeRow($0) } }
            }
            if !check.isEmpty {
                Section {
                    ForEach(check) { outcomeRow($0) }
                } header: { Text("Moved, check these · \(check.count)") } footer: {
                    Text("Some chapters weren't listed on the new source. Their marks stay on the old source.")
                }
            }
            if !model.failures.isEmpty {
                Section("Couldn't move · \(model.failures.count)") {
                    ForEach(model.failures) { failure in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(failure.title).font(.subheadline.weight(.semibold))
                            Text(failure.message).font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
            if !left.isEmpty, model.step == .done {
                Section {
                    ForEach(left) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.from.manga.title).font(.subheadline.weight(.semibold))
                            Text("Still on \(item.from.source.name)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("Needs manual review · \(left.count)") } footer: {
                    Text("These weren't moved. Open them from My Library → Local to search with another title.")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("migration-results")
    }

    private func summary(moved: Int, review: Int, failed: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(model.undone ? "Migration undone" : moved == 1 ? "1 series moved" : "\(moved) series moved",
                  systemImage: model.undone ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                .font(.headline).foregroundStyle(model.undone ? Color.secondary : Color.green)
            HStack(spacing: 16) {
                stat("\(moved)", "Moved", .green)
                stat("\(review)", "To review", .orange)
                stat("\(failed)", "Failed", failed > 0 ? .red : .secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("migration-summary")
    }

    private func stat(_ value: String, _ label: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold()).monospacedDigit().foregroundStyle(tint)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func outcomeRow(_ outcome: SeriesMigrationOutcome) -> some View {
        let transfer = outcome.result.transfer
        return HStack(spacing: 10) {
            MangaCover(title: outcome.to, width: 40).frame(width: 40, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 3) {
                Text(outcome.to.manga.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(outcome.from.source.name + " → " + outcome.to.source.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if transfer.readBefore > 0 {
                    Text(transfer.compatible ? "\(transfer.readMatched) of \(transfer.readBefore) read chapters carried over" : "Chapter numbers differ; read chapters stayed on \(outcome.from.source.name)")
                        .font(.caption2).foregroundStyle(transfer.needsReview ? Color.orange : Color.secondary)
                }
            }
        }
        .opacity(model.undone ? 0.5 : 1)
    }

    // MARK: Bottom bar

    @ViewBuilder private var bottomBar: some View {
        switch model.step {
        case .choose:
            barButton(model.selection.isEmpty ? "Select series to migrate" : model.selection.count == 1 ? "Find a replacement" : "Find replacements for \(model.selection.count) series",
                      systemImage: "magnifyingglass", prominent: !model.selection.isEmpty) {
                let chosen = entries.filter { model.selection.contains($0.id) }
                model.findReplacements(for: chosen, extensions: extensions, reading: reading, catalog: catalog, allowMature: allowMature)
            }
            .disabled(model.selection.isEmpty)
            .accessibilityIdentifier("migration-find")
        case .review:
            barButton(model.readyCount == 0 ? "Choose series to move" : model.readyCount == 1 ? "Migrate 1 series" : "Migrate \(model.readyCount) series",
                      systemImage: "arrow.triangle.swap", prominent: model.readyCount > 0) { confirming = true }
                .disabled(model.readyCount == 0)
                .accessibilityIdentifier("migration-apply")
        case .applying:
            EmptyView()
        case .done:
            if !model.moved.isEmpty && !model.undone {
                barButton(model.undoing ? "Undoing…" : "Undo migration", systemImage: "arrow.uturn.backward", prominent: false) {
                    Task { await model.undoAll(reading: reading, links: links) }
                }
                .disabled(model.undoing)
                .accessibilityIdentifier("migration-undo-all")
            }
        }
    }

    private func barButton(_ title: String, systemImage: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage).font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(prominent ? Color.black : Color.primary)
                .background(prominent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.regularMaterial), in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 560)
        .padding(.horizontal, 16).padding(.bottom, 8)
        .animation(.snappy(duration: 0.2), value: prominent)
    }
}

/// A source a website check stopped: its progress while AniNext tries, then a
/// button to finish it and one to ask the source again.
private struct MigrationBlockedRow: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @ObservedObject private var verifier = MangaAutoVerifier.shared
    let source: MangaSourceReference
    let verify: () -> Void
    let again: () -> Void
    /// The website has a page to finish. Otherwise the extension draws its own
    /// check, which shows while browsing the source.
    private var hasPage: Bool {
        guard let digest = extensions.installed(source.extensionID)?.descriptor.sha256 else { return false }
        return MangaRuntime.challengedPage(source: MangaRuntime.sessionKey(apkSHA256: digest, sourceID: source.sourceID)) != nil
    }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.shield").foregroundStyle(.orange).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(verifier.isChecking(source) ? "Verifying…" : "Wants a security check").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if verifier.isChecking(source) {
                ProgressView().controlSize(.small).frame(height: 44)
            } else {
                if hasPage {
                    Button("Verify", action: verify).font(.subheadline.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 44)
                        .accessibilityLabel("Verify \(source.name)").accessibilityIdentifier("migration-verify-\(source.sourceID)")
                } else {
                    NavigationLink("Open", value: MangaSourceBrowseRoute(source: source, initialQuery: "", linkingTo: nil))
                        .font(.subheadline.weight(.semibold)).fixedSize()
                        .accessibilityLabel("Open \(source.name) to verify")
                }
                Button(action: again) { Image(systemName: "arrow.clockwise").frame(width: 40, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.borderless).accessibilityLabel("Search \(source.name) again")
                    .accessibilityIdentifier("migration-again-\(source.sourceID)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("migration-blocked-\(source.sourceID)")
    }
}

// MARK: One series

/// One series' replacement: side by side, what carries over, other matches,
/// a search with another title, and whether to include it.
struct MigrationItemReview: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var preferences: AppStore
    @ObservedObject var model: SeriesMigrationModel
    let id: String
    @State private var query = ""
    @State private var searching = false
    @State private var verifying: MangaSourceReference?
    @State private var web: SeriesWebPage?

    private var item: SeriesMigrationModel.Item? { model.items.first { $0.id == id } }
    private var index: Int? { model.items.firstIndex { $0.id == id } }

    var body: some View {
        ScrollView {
            if let item {
                VStack(alignment: .leading, spacing: 18) {
                    MigrationSideBySide(from: item.from, fromRecord: reading.record(item.from.id),
                                        health: reading.record(item.from.id).map { model.health($0, extensions: extensions) },
                                        to: item.chosen, chapters: item.book?.chapters, loading: item.loadingBook)
                    if item.chosen != nil { MigrationMatchChips(match: item.chosenMatch) }
                    if let error = item.bookError, let chosen = item.chosen { failure(error, chosen) }
                    if let transfer = model.transfer(for: item, reading: reading) {
                        MigrationCarryList(transfer: transfer, fromName: item.from.source.name,
                                           categories: reading.categories.value.categories(for: item.from.id).count,
                                           mangaBaka: links.state.links.values.contains { $0.title.id == item.from.id },
                                           mode: item.mode ?? model.mode)
                    }
                    controls(item)
                    blockedSources
                    candidates(item)
                    searchField
                }
                .padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle(item?.from.manga.title ?? "Series").navigationBarTitleDisplayMode(.inline)
        .seriesWebBrowser($web)
        .sheet(item: $verifying) { source in
            // A new session asks the source again; the page behind sees to it.
            MangaSourceSessionView(source: source, verifying: true, onContinue: {})
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("migration-item-review")
    }

    @ViewBuilder private func controls(_ item: SeriesMigrationModel.Item) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Include in this migration", isOn: Binding(get: { item.include }, set: { value in
                if let index { model.items[index].include = value }
            }))
            .disabled(item.book == nil)
            .accessibilityIdentifier("migration-include-toggle")
            Picker("Move by", selection: Binding(get: { item.mode ?? model.mode }, set: { value in
                if let index { model.items[index].mode = value }
            })) {
                Text("Replace source").tag(MangaMigrationMode.replace)
                Text("Link as another source").tag(MangaMigrationMode.link)
            }.pickerStyle(.segmented)
            if let chosen = item.chosen {
                HStack(spacing: 10) {
                    NavigationLink(value: MangaTitleRoute(title: chosen)) {
                        Label("Open series", systemImage: "book").frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered)
                    if let page = SeriesWebPage.source(chosen, extensions: extensions) {
                        Button { web = page } label: {
                            Label("Website", systemImage: "globe").frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private var blockedSources: some View {
        if !model.blocked.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Websites to verify").font(.headline)
                ForEach(model.blocked) { blocked in
                    MigrationBlockedRow(source: blocked.source, verify: { verifying = blocked.source }) {
                        model.askAgain([blocked.source], extensions: extensions, reading: reading, catalog: catalog)
                    }
                }
            }
            .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    @ViewBuilder private func candidates(_ item: SeriesMigrationModel.Item) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Matches").font(.headline)
                if item.search == .searching { ProgressView().controlSize(.small) }
            }
            if item.candidates.isEmpty && item.search != .searching {
                Text("No source has a title that looks like this series. Try another title below.").font(.subheadline).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(item.candidates) { candidate in
                        let selected = candidate.id == item.chosen?.id
                        Button {
                            Task { await model.choose(candidate.title, for: id, extensions: extensions, reading: reading) }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                MangaCover(title: candidate.title, width: 110).frame(width: 110, height: 160)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Theme.accent : .clear, lineWidth: 3))
                                Text(candidate.title.manga.title).font(.caption.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                                Text(candidate.title.source.name).font(.caption2).foregroundStyle(MangaStyle.accent).lineLimit(1)
                                Text(candidate.match.confidence.label).font(.caption2)
                                    .foregroundStyle(candidate.match.confidence == .possible ? Color.orange : Color.green).lineLimit(1)
                            }.frame(width: 110, alignment: .leading)
                        }
                        .buttonStyle(SheetTap(.plain))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("migration-candidate-" + candidate.title.source.sourceID)
                    }
                }
            }.scrollClipDisabled()
        }
    }

    private var searchField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Search with another title").font(.headline)
            HStack(spacing: 8) {
                TextField("Original, English or alternative title", text: $query).submitLabel(.search).autocorrectionDisabled()
                    .onSubmit(runSearch).frame(minHeight: 44)
                    .accessibilityIdentifier("migration-search-title")
                Button(action: runSearch) { Image(systemName: "magnifyingglass").frame(width: 44, height: 44) }
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                    .accessibilityLabel("Search")
            }
            .padding(.horizontal, 12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func runSearch() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !searching else { return }
        searching = true
        Task {
            await model.search(text, for: id, extensions: extensions, reading: reading, catalog: catalog,
                               allowMature: preferences.mangaBakaContent.allowsMatureSources)
            searching = false
        }
    }

    private func failure(_ message: String, _ chosen: MangaTitleReference) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.orange)
            HStack {
                Button("Verify website") { verifying = chosen.source }.buttonStyle(.bordered)
                Button("Try again") {
                    Task { await model.choose(chosen, for: id, extensions: extensions, reading: reading, force: true) }
                }.buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 18))
    }
}
