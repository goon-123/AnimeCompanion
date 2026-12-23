import SwiftUI
import AnimeCore

// MARK: Badge

/// The corner badge on a saved series. A stack with a count shows a series read
/// from several sources. A mint link shows a MangaBaka link only; a series in
/// the MangaBaka reading list shows its status symbol in the status colour
/// instead. An orange mark shows the last progress sync failed.
struct SeriesBadge: View {
    let sources: Int
    var tracking: MangaBakaTrackingState = .local
    var syncFailed = false
    var compact = false
    private var glyph: CGFloat { compact ? 8.5 : 10.5 }
    var body: some View {
        if sources > 1 || tracking != .local || syncFailed {
            HStack(spacing: compact ? 3 : 4) {
                if sources > 1 {
                    Image(systemName: "square.stack.fill").font(.system(size: glyph, weight: .bold))
                    Text("\(sources)").font(.system(size: compact ? 10 : 12, weight: .bold, design: .rounded)).monospacedDigit()
                }
                if sources > 1 && tracking != .local {
                    Capsule().fill(Color.white.opacity(0.3)).frame(width: 1, height: compact ? 9 : 11)
                }
                trackingGlyph
                if syncFailed {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: glyph + 1, weight: .bold))
                        .foregroundStyle(StatusPalette.orange)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 6 : 8).frame(minWidth: compact ? 18 : 24, minHeight: compact ? 18 : 24)
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color.black.opacity(0.4), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            // Always on a dark capsule over the cover: use the bright status colours.
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
        }
    }
    @ViewBuilder private var trackingGlyph: some View {
        switch tracking {
        case .local: EmptyView()
        case .tracked(let entry):
            let tone = TrackingStatusTone(reading: entry.state)
            Image(systemName: tone.symbol(reading: true)).font(.system(size: glyph + 1.5, weight: .bold)).foregroundStyle(tone.color)
        case .otherAccount:
            Image(systemName: "link").font(.system(size: glyph, weight: .heavy)).foregroundStyle(.white.opacity(0.55))
        case .unchecked, .notInList:
            Image(systemName: "link").font(.system(size: glyph, weight: .heavy)).foregroundStyle(LinkStyle.tint)
        }
    }
    private var label: String {
        var parts: [String] = []
        if sources > 1 { parts.append("\(sources) linked sources") }
        if let text = SeriesTrackingText.accessibility(tracking) { parts.append(text) }
        if syncFailed { parts.append("Last MangaBaka sync failed") }
        return parts.joined(separator: ", ")
    }
}

/// Words for a series' MangaBaka state, shared by badges, cards and the status card.
enum SeriesTrackingText {
    static func accessibility(_ state: MangaBakaTrackingState) -> String? {
        switch state {
        case .local: return nil
        case .otherAccount: return "Linked through another MangaBaka account"
        case .unchecked: return "Linked to MangaBaka, list not checked"
        case .notInList: return "Linked to MangaBaka, not in your list"
        case .tracked(let entry): return entry.label + " in your MangaBaka list"
        }
    }
    /// A short line for cards; nil where the badge says enough.
    static func card(_ state: MangaBakaTrackingState) -> String? {
        switch state {
        case .local, .otherAccount, .unchecked: return nil
        case .notInList: return "Not in MangaBaka list"
        case .tracked(let entry): return entry.label + (entry.chapter.map { $0 > 0 ? " · Ch. " + chapter($0) : "" } ?? "")
        }
    }
    static func chapter(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }
}

/// Up to three source covers fanned out, for the source selector.
struct SourceCoverStack: View {
    let titles: [MangaTitleReference]
    var height: CGFloat = 44
    var body: some View {
        let shown = Array(titles.prefix(3))
        let width = height * 2 / 3
        HStack(spacing: -width * 0.55) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, title in
                MangaCover(title: title, width: width)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.surface, lineWidth: 2))
                    .rotationEffect(.degrees(shown.count > 1 ? Double(index) * 5 - 5 : 0), anchor: .bottom)
                    .zIndex(Double(shown.count - index))
            }
        }
        .padding(.horizontal, 4)
        .accessibilityHidden(true)
    }
}

// MARK: Wording

enum LinkedSourceText {
    static func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
    static func chapterCount(_ count: Int) -> String { count == 1 ? "1 chapter" : "\(count.formatted()) chapters" }
    static func chapterGap(_ gap: Double) -> String { gap == 1 ? "1 chapter" : number(gap) + " chapters" }
    static func latest(number: Double?, name: String?) -> String? {
        if let number { return "Ch. " + Self.number(number) }
        if let name, !name.isEmpty { return name }
        return nil
    }
    static func ranges(_ ranges: [ClosedRange<Int>]) -> String {
        let shown = ranges.prefix(3).map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }
        return shown.joined(separator: ", ") + (ranges.count > 3 ? "…" : "")
    }
    /// "120 chapters · Ch. 120" from a saved chapter summary.
    static func summary(_ record: MangaReadingRecord) -> String {
        if let digest = record.chapterDigest {
            var parts = [chapterCount(digest.count)]
            if let latest = latest(number: digest.latestNumber, name: digest.latestName) { parts.append("Latest " + latest) }
            return parts.joined(separator: " · ")
        }
        if let count = record.chapterURLs?.count, count > 0 { return chapterCount(count) }
        return "Chapters not loaded yet"
    }
}

extension MangaExtensionStore {
    /// Whether the title's source is installed and turned on, so its chapters can load.
    func canRead(_ title: MangaTitleReference) -> Bool {
        guard let package = self.installed(title.source.extensionID), package.enabled else { return false }
        return package.sources.contains { $0.id == title.source.sourceID }
    }
}

// MARK: Loading sources

/// Loads the chapter lists of a series' linked sources so they can be compared.
@MainActor
final class LinkedSourcesLoader: ObservableObject {
    @Published private(set) var loading = Set<String>()
    @Published private(set) var errors: [String: String] = [:]
    var busy: Bool { !loading.isEmpty }

    /// Loads chapter lists three at a time and keeps each source's chapter summary.
    /// `olderThan` limits it to sources not checked within that many seconds.
    /// Quiet loads keep errors to themselves.
    func refresh(_ titles: [MangaTitleReference], extensions: MangaExtensionStore, reading: MangaReadingStore,
                 quiet: Bool = false, olderThan age: TimeInterval? = nil) async {
        let now = Date()
        let due = titles.filter { title in
            guard !loading.contains(title.id), extensions.canRead(title) else { return false }
            guard let age else { return true }
            guard let checked = reading.record(title.id)?.chapterDigest?.checkedAt else { return true }
            return now.timeIntervalSince(checked) > age
        }
        guard !due.isEmpty else { return }
        loading.formUnion(due.map(\.id))
        if !quiet { for title in due { errors[title.id] = nil } }
        await withTaskGroup(of: Void.self) { group in
            var queue = due.makeIterator()
            for _ in 0..<3 {
                guard let title = queue.next() else { break }
                group.addTask { await self.load(title, extensions: extensions, reading: reading, quiet: quiet) }
            }
            while await group.next() != nil {
                guard let title = queue.next() else { continue }
                group.addTask { await self.load(title, extensions: extensions, reading: reading, quiet: quiet) }
            }
        }
    }

    private func load(_ title: MangaTitleReference, extensions: MangaExtensionStore, reading: MangaReadingStore, quiet: Bool) async {
        defer { loading.remove(title.id) }
        do {
            try await Self.fetch(title, extensions: extensions, reading: reading)
            errors[title.id] = nil
        } catch is CancellationError {
        } catch {
            guard !quiet else { return }
            errors[title.id] = MangaExtensionError.needsWebsiteVerification(error)
                ? "Needs website verification. Open this source to verify."
                : error.localizedDescription
        }
    }
}

extension LinkedSourcesLoader {
    /// Load one source's details and chapter list, and keep them with its saved record.
    static func fetch(_ title: MangaTitleReference, extensions: MangaExtensionStore, reading: MangaReadingStore) async throws {
        let book = try await extensions.book(title)
        try Task.checkCancellation()
        let manga = title.manga.merging(book.manga)
        await reading.metadata(MangaTitleReference(source: title.source, manga: manga),
                               chapters: MangaChapterSequence.readingOrder(book.chapters))
    }
}

// MARK: Source selector

/// The source selector on a series page: the source that's open, how many are
/// linked, and a notice when another linked source has newer chapters.
struct LinkedSourcesBar: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let titleID: String
    /// Leaves out "Reading from" on pages that already say it.
    var compact = false
    /// Off leaves only the notice about a source with newer chapters, inside
    /// a card that is closed. The other sources are still checked.
    var showsSummary = true
    /// Part of another card, so it draws no surface of its own.
    var embedded = false
    let switchSource: (MangaTitleReference) -> Void
    @StateObject private var loader = LinkedSourcesLoader()
    @State private var comparing = false
    /// Other sources are checked in the background at most this often.
    private static let staleAfter: TimeInterval = 6 * 60 * 60

    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }

    var body: some View {
        let group = reading.group(containing: titleID)
        let sources = reading.linkedSources(of: titleID).filter { showMature || !$0.title.source.adult || $0.id == titleID }
        if let group, sources.count > 1, let current = sources.first(where: { $0.id == titleID }) {
            let comparison = MangaSourceComparison(sources: sources, syncsProgress: group.syncsProgress)
            let newer = comparison.newer(than: titleID)
            VStack(alignment: .leading, spacing: 0) {
                if showsSummary {
                    if embedded { Divider() }
                    Button { comparing = true } label: { summary(current, sources: sources, comparison: comparison) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Compares sources and switches between them")
                        .accessibilityIdentifier("linked-sources-selector")
                }
                if let newer, let leader = sources.first(where: { $0.id == newer.source.id }) {
                    Divider().padding(.leading, embedded ? 0 : 14)
                    notice(leader, chapters: newer.chapters)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(embedded ? Color.clear : Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(embedded ? .clear : Color.white.opacity(0.06)))
            .animation(AppMotion.content(reduceMotion), value: newer?.source.id)
            .task(id: group.members) {
                let others = sources.filter { $0.id != titleID }.map(\.title)
                await loader.refresh(others, extensions: extensions, reading: reading, quiet: true, olderThan: Self.staleAfter)
            }
            .sheet(isPresented: $comparing) {
                LinkedSourcesSheet(titleID: titleID, loader: loader, switchSource: switchSource)
            }
        }
    }

    private func summary(_ current: MangaReadingRecord, sources: [MangaReadingRecord], comparison: MangaSourceComparison) -> some View {
        HStack(spacing: 12) {
            SourceCoverStack(titles: sources.map(\.title), height: compact ? 38 : 44)
            VStack(alignment: .leading, spacing: 2) {
                if compact {
                    Text("\(sources.count) linked sources").font(.subheadline.weight(.semibold))
                } else {
                    Text("Reading from").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase).tracking(0.4)
                    Text(current.title.source.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                standing(current, sources: sources, comparison: comparison).font(.caption).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                if loader.busy { ProgressView().controlSize(.mini) }
                Text(compact ? "Compare" : "\(sources.count) sources").font(.caption.weight(.semibold)).monospacedDigit()
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold))
            }
            .foregroundStyle(MangaStyle.accent)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(MangaStyle.accent.opacity(0.12), in: Capsule())
        }
        .padding(.horizontal, embedded ? 0 : 12).padding(.vertical, 12).contentShape(Rectangle())
    }

    @ViewBuilder
    private func standing(_ current: MangaReadingRecord, sources: [MangaReadingRecord], comparison: MangaSourceComparison) -> some View {
        let row = comparison.row(current.id)
        if let leader = comparison.rows.first(where: \.isNewest), leader.id != current.id,
           let name = sources.first(where: { $0.id == leader.id })?.title.source.name {
            Text("Newest on \(name)" + (LinkedSourceText.latest(number: leader.latest, name: leader.latestName).map { " · " + $0 } ?? ""))
                .foregroundStyle(.secondary)
        } else if row?.isNewest == true {
            Label("Has the newest chapters", systemImage: "sparkles").foregroundStyle(MangaStyle.accent)
        } else if row?.comparable == true {
            Label("All sources up to date", systemImage: "checkmark.circle").foregroundStyle(.secondary)
        } else {
            Text(compact ? "Reading from \(current.title.source.name)" : "Compare chapters across sources").foregroundStyle(.secondary)
        }
    }

    private func notice(_ leader: MangaReadingRecord, chapters: Double) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(MangaStyle.accent)
            Text("**\(leader.title.source.name)** has \(LinkedSourceText.chapterGap(chapters)) more")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Switch") {
                Task { await reading.setPreferred(leader.id) }
                switchSource(leader.title)
            }
            .font(.caption.weight(.bold)).buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small)
            .tint(MangaStyle.accent).foregroundStyle(.black)
            .accessibilityLabel("Switch to \(leader.title.source.name)")
            .accessibilityIdentifier("linked-sources-switch-newer")
        }
        .padding(.horizontal, embedded ? 0 : 14).padding(.vertical, 10)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

// MARK: Compare and switch

/// Every source of a linked series side by side: newest chapters, gaps,
/// how far behind each is, and which keep shared progress. Tap one to read from it.
struct LinkedSourcesSheet: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.dismiss) private var dismiss
    /// The source open on the page behind the sheet.
    let titleID: String
    @ObservedObject var loader: LinkedSourcesLoader
    let switchSource: (MangaTitleReference) -> Void
    @State private var unlinking: MangaReadingRecord?
    @State private var linking = false

    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }

    var body: some View {
        let group = reading.group(containing: titleID)
        let sources = reading.linkedSources(of: titleID).filter { showMature || !$0.title.source.adult || $0.id == titleID }
        let comparison = MangaSourceComparison(sources: sources, syncsProgress: group?.syncsProgress ?? true)
        let name = sources.first?.title.manga.title ?? ""
        AppNavigationStack {
            List {
                Section {
                    ForEach(sources) { source in
                        row(source, info: comparison.row(source.id), preferred: group?.preferred == source.id, seriesName: name)
                    }
                } header: {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).textCase(nil).lineLimit(2)
                } footer: {
                    Text("Tap a source to read from it. The series opens with the source you choose.")
                }
                if let group {
                    Section {
                        Toggle(isOn: Binding(get: { group.syncsProgress },
                                             set: { on in Task { await reading.setSyncsProgress(on, group: group.id) } })) {
                            Label("Share read chapters", systemImage: "arrow.triangle.2.circlepath")
                        }.tint(MangaStyle.accent)
                    } footer: {
                        Text("When chapter numbers line up, reading a chapter on one source marks it read on the others. Sources numbered differently keep their own progress.")
                    }
                }
                Section {
                    Button { linking = true } label: { Label("Link another saved series…", systemImage: "link.badge.plus") }
                        .disabled(sources.count >= MangaSeriesGroup.maximumMembers)
                        .accessibilityIdentifier("linked-sources-link-another")
                    Button {
                        let titles = sources.map(\.title.manga.title)
                        dismiss()
                        navigator?.findReadingSource(titles: LibraryImportModel.unique(titles))
                    } label: { Label("Find it in your sources", systemImage: "magnifyingglass") }
                } footer: {
                    Text("Save the series from another source and choose Link to add it here.")
                }
            }
            .navigationTitle("Sources").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await loader.refresh(sources.map(\.title), extensions: extensions, reading: reading) }
                    } label: {
                        if loader.busy { ProgressView() } else { Label("Refresh all", systemImage: "arrow.clockwise") }
                    }
                    .disabled(loader.busy)
                    .accessibilityLabel("Refresh all sources")
                    .accessibilityIdentifier("linked-sources-refresh")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
            .refreshable { await loader.refresh(sources.map(\.title), extensions: extensions, reading: reading) }
            .task {
                // Sources never checked load once, so there's something to compare.
                let unchecked = sources.filter { $0.chapterDigest == nil }.map(\.title)
                await loader.refresh(unchecked, extensions: extensions, reading: reading, quiet: true)
            }
            .confirmationDialog(unlinking.map { "Unlink \($0.title.source.name)?" } ?? "Unlink source?",
                                isPresented: Binding(get: { unlinking != nil }, set: { if !$0 { unlinking = nil } }),
                                titleVisibility: .visible) {
                if let source = unlinking {
                    Button("Unlink", role: .destructive) { Task { await reading.unlink(source.id) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It stays in Saved as its own series, with its reading progress, bookmarks and categories.")
            }
            .sheet(isPresented: $linking) { LinkSeriesPicker(titleID: titleID) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func row(_ source: MangaReadingRecord, info: MangaSourceComparison.Row?, preferred: Bool, seriesName: String) -> some View {
        let current = source.id == titleID
        let readable = extensions.canRead(source.title)
        return Button { choose(source) } label: {
            HStack(alignment: .top, spacing: 12) {
                MangaCover(title: source.title, width: 46).frame(width: 46, height: 69)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(source.title.source.name).font(.headline).lineLimit(1)
                        if preferred {
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                                .accessibilityLabel("Preferred source")
                        }
                    }
                    if source.title.manga.title != seriesName {
                        Text(source.title.manga.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text(facts(source, info: info)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    standing(info)
                    if let info, info.missingCount > 0 {
                        Label("Missing \(LinkedSourceText.chapterCount(info.missingCount)) · \(LinkedSourceText.ranges(info.missing))",
                              systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                    }
                    if let info {
                        Label(info.shares ? "\(info.read) read · progress shared" : "\(info.read) read · own progress",
                              systemImage: info.shares ? "arrow.triangle.2.circlepath" : "person")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !readable {
                        Text("Source not installed or turned off").font(.caption).foregroundStyle(.orange)
                    } else if let error = loader.errors[source.id] {
                        Text(error).font(.caption).foregroundStyle(.orange).lineLimit(3)
                    }
                }
                Spacer(minLength: 4)
                Group {
                    if loader.loading.contains(source.id) { ProgressView() }
                    else if current { Image(systemName: "checkmark.circle.fill").foregroundStyle(MangaStyle.accent) }
                }.font(.title3).frame(width: 28)
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(current ? .isSelected : [])
        .swipeActions(edge: .trailing) {
            Button { unlinking = source } label: { Label("Unlink", systemImage: "link.badge.minus") }.tint(.red)
        }
        .contextMenu {
            if !current {
                Button("Read from \(source.title.source.name)", systemImage: "book") { choose(source) }
            }
            Button("Unlink from series", systemImage: "link.badge.minus", role: .destructive) { unlinking = source }
        }
    }

    private func facts(_ source: MangaReadingRecord, info: MangaSourceComparison.Row?) -> String {
        guard let info, info.loaded else { return "Not checked yet · Refresh to compare" }
        var parts: [String] = []
        if let latest = LinkedSourceText.latest(number: info.latest, name: info.latestName) { parts.append(latest) }
        if let count = info.count { parts.append(LinkedSourceText.chapterCount(count)) }
        if let updated = info.updatedAt { parts.append("Updated " + updated.formatted(.relative(presentation: .named))) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func standing(_ info: MangaSourceComparison.Row?) -> some View {
        if let info {
            if info.isNewest {
                Label(info.comparable ? "Newest chapters" : "Updated most recently", systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(MangaStyle.accent)
            } else if let behind = info.behind {
                Label("\(LinkedSourceText.chapterGap(behind)) behind", systemImage: "arrow.down.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange)
            } else if info.comparable {
                Label("Up to date", systemImage: "checkmark.circle").font(.caption.weight(.semibold)).foregroundStyle(.green)
            } else if info.loaded {
                Text("Numbered differently, so it can't be compared").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func choose(_ source: MangaReadingRecord) {
        if source.id != titleID {
            Task { await reading.setPreferred(source.id) }
            switchSource(source.title)
        }
        dismiss()
    }
}

// MARK: Linking saved series

/// Picks a saved series to join as another source, closest matches first.
struct LinkSeriesPicker: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var categories: SavedCategoryStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.dismiss) private var dismiss
    /// Any source of the series that others join.
    let titleID: String
    @State private var query = ""
    @State private var confirming: MangaLibraryEntry?
    @State private var working = false
    /// Closest matches, worked out once rather than on every keystroke.
    @State private var ranked: Ranked?
    private struct Ranked { let entries: [MangaLibraryEntry]; let best: [String: SeriesMatch] }

    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }

    var body: some View {
        let entries = reading.libraryEntries(showMature: showMature)
        let own = entries.first { $0.contains(titleID) }
        let ownCount = own?.sources.count ?? 1
        let others = entries.filter { !$0.contains(titleID) }
        let current = Dictionary(others.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let suggested = ranked?.entries.compactMap { current[$0.id] } ?? []
        let best = ranked?.best ?? [:]
        let suggestedIDs = Set(suggested.map(\.id))
        let rest = others.filter { !suggestedIDs.contains($0.id) }
            .sorted { $0.primary.title.manga.title.localizedStandardCompare($1.primary.title.manga.title) == .orderedAscending }
        AppNavigationStack {
            List {
                if query.isEmpty {
                    if !suggested.isEmpty {
                        Section {
                            ForEach(suggested) { row($0, ownCount: ownCount, match: best[$0.id]) }
                        } header: {
                            Text("Looks like the same series")
                        } footer: {
                            Text("Matched by catalog entries, other titles, authors and covers kept on this device. Check before linking.")
                        }
                    }
                    Section("Saved series") { ForEach(rest) { row($0, ownCount: ownCount) } }
                } else {
                    let found = (suggested + rest).filter(matches)
                    Section { ForEach(found) { row($0, ownCount: ownCount, match: best[$0.id]) } }
                    if found.isEmpty { ContentUnavailableView.search(text: query) }
                }
            }
            .searchable(text: $query, prompt: "Search saved series")
            .task(id: others.map(\.id)) {
                let found = suggestions(own: own, others: others)
                ranked = Ranked(entries: found.0, best: found.1)
            }
            .navigationTitle("Link a series").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(working) } }
            .confirmationDialog(confirming.map { "Link “\($0.primary.title.manga.title)”?" } ?? "Link series?",
                                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                                titleVisibility: .visible) {
                if let entry = confirming {
                    Button("Link as one series") { link(entry, own: own) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It joins this series as another source. Reading progress, bookmarks and categories are kept, and you can unlink it at any time.")
            }
        }
    }

    private func matches(_ entry: MangaLibraryEntry) -> Bool {
        entry.sources.contains { $0.title.manga.title.localizedCaseInsensitiveContains(query) || $0.title.source.name.localizedCaseInsensitiveContains(query) }
    }

    /// Every source of this series is compared; each other series keeps its best match, best first.
    private func suggestions(own: MangaLibraryEntry?, others: [MangaLibraryEntry]) -> ([MangaLibraryEntry], [String: SeriesMatch]) {
        let sources = own?.sources ?? reading.record(titleID).map { [$0] } ?? []
        var best: [String: SeriesMatch] = [:]
        var suggested: [MangaLibraryEntry] = []
        for source in sources {
            for found in catalog.matches(for: source.title, cover: catalog.cover(of: source.id), among: others) {
                if let known = best[found.entry.id] {
                    if found.match.score > known.score { best[found.entry.id] = found.match }
                } else {
                    best[found.entry.id] = found.match
                    suggested.append(found.entry)
                }
            }
        }
        suggested.sort { (best[$0.id]?.score ?? 0) > (best[$1.id]?.score ?? 0) }
        return (suggested, best)
    }

    private func row(_ entry: MangaLibraryEntry, ownCount: Int, match: SeriesMatch? = nil) -> some View {
        let fits = ownCount + entry.sources.count <= MangaSeriesGroup.maximumMembers
        return Button { confirming = entry } label: {
            HStack(spacing: 12) {
                MangaCover(title: entry.primary.title, width: match == nil ? 40 : 56)
                    .frame(width: match == nil ? 40 : 56, height: match == nil ? 60 : 84)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    if let match { MatchConfidenceLabel(confidence: match.confidence).scaleEffect(0.9, anchor: .leading) }
                    Text(entry.primary.title.manga.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                    Text(entry.sources.map(\.title.source.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(fits ? LinkedSourceText.summary(entry.primary) : "Too many sources to link")
                        .font(.caption2).foregroundStyle(fits ? Color.secondary : Color.orange).lineLimit(1)
                    if let match {
                        Text(match.reasons.map(\.label).joined(separator: " · ")).font(.caption2)
                            .foregroundStyle(match.reasons.contains(where: \.isCaution) ? Color.orange : Color.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if entry.hasSeveralSources { SeriesBadge(sources: entry.sources.count, compact: true) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!fits || working)
    }

    private func link(_ entry: MangaLibraryEntry, own: MangaLibraryEntry?) {
        let ids = (own?.memberIDs ?? [titleID]) + entry.memberIDs
        let preferred = own?.group?.preferred ?? titleID
        working = true
        Task {
            if await reading.link(ids, preferred: preferred) { categories.merge(ids) }
            working = false
            dismiss()
        }
    }
}

// MARK: Duplicate on save

/// A series about to be saved that looks like one already in Saved.
struct DuplicateSaveRequest: Identifiable {
    let id = UUID()
    let title: MangaTitleReference
    let chapters: [SourceMangaChapter]
    let matches: [MangaLibraryEntry]
    /// What suggests each match, by entry ID.
    var details: [String: SeriesMatch] = [:]
}

/// Asks before saving a possible duplicate: link it as another source of the
/// saved series, keep it as its own series, or leave it unsaved.
struct DuplicateSaveSheet: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var categories: SavedCategoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let request: DuplicateSaveRequest
    @State private var choice: String
    @State private var working = false
    /// Set once the person keeps it as its own series: its categories come next.
    @State private var filing: SeriesCategoryRequest?

    init(request: DuplicateSaveRequest) {
        self.request = request
        _choice = State(initialValue: request.matches.first?.id ?? "")
    }

    var body: some View {
        if let filing { SaveSeriesSheet(request: filing).transition(.opacity) } else { question }
    }

    private var question: some View {
        let match = request.matches.first(where: { $0.id == choice }) ?? request.matches.first
        let savedFrom = match.map { $0.sources.map(\.title.source.name).joined(separator: ", ") }
        return AppNavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 6) {
                        Image(systemName: "square.on.square").font(.title2.weight(.semibold)).foregroundStyle(MangaStyle.accent)
                            .frame(width: 54, height: 54).background(MangaStyle.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .accessibilityHidden(true)
                        Text("Already in your library?").font(.title3.bold())
                        Text(savedFrom.map { "This looks like a series you saved from \($0)." } ?? "This looks like a series you already saved.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    if let match {
                        HStack(alignment: .top, spacing: 14) {
                            card("In your library", title: match.primary.title, detail: existingDetail(match), accent: false)
                            card("Adding", title: request.title, detail: newDetail, accent: true)
                        }
                        .id(match.id).transition(.opacity)
                        if let detail = request.details[match.id] {
                            VStack(alignment: .leading, spacing: 8) {
                                MatchConfidenceLabel(confidence: detail.confidence)
                                MatchReasonChips(reasons: detail.reasons)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .id("why-" + match.id).transition(.opacity)
                        }
                        if request.matches.count > 1 { otherMatches }
                        actions(match)
                    }
                }
                .padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
                .animation(AppMotion.content(reduceMotion), value: choice)
            }
            .background(Theme.background)
            .navigationTitle("Possible duplicate").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(working) } }
        }
        .interactiveDismissDisabled(working)
    }

    private func card(_ caption: String, title: MangaTitleReference, detail: [String], accent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(caption).font(.caption2.weight(.bold)).textCase(.uppercase).tracking(0.5)
                .foregroundStyle(accent ? MangaStyle.accent : Color.secondary)
            Color.clear.aspectRatio(2.0 / 3, contentMode: .fit)
                .overlay { MangaCover(title: title, width: 170) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accent ? MangaStyle.accent.opacity(0.6) : Color.white.opacity(0.08), lineWidth: accent ? 2 : 1))
            Text(title.manga.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            ForEach(detail, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func existingDetail(_ match: MangaLibraryEntry) -> [String] {
        var lines = [match.hasSeveralSources ? "\(match.primary.title.source.name) +\(match.sources.count - 1)" : match.primary.title.source.name,
                     LinkedSourceText.summary(match.primary)]
        if let url = match.primary.lastChapterURL, let point = match.primary.position(for: url) { lines.append("Read to " + point.chapterName) }
        return lines
    }

    private var newDetail: [String] {
        var lines = [request.title.source.name]
        if request.chapters.isEmpty { lines.append("Chapters not loaded yet") }
        else {
            var text = LinkedSourceText.chapterCount(request.chapters.count)
            if let last = request.chapters.last, !last.name.isEmpty { text += " · Latest " + last.name }
            lines.append(text)
        }
        return lines
    }

    private var otherMatches: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Also similar").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(request.matches) { entry in
                        Button { choice = entry.id } label: {
                            MangaCover(title: entry.primary.title, width: 48).frame(width: 48, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(entry.id == choice ? MangaStyle.accent : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry.primary.title.manga.title + ", " + entry.primary.title.source.name)
                        .accessibilityAddTraits(entry.id == choice ? .isSelected : [])
                    }
                }.padding(.vertical, 2)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actions(_ match: MangaLibraryEntry) -> some View {
        let fits = match.sources.count < MangaSeriesGroup.maximumMembers
        return VStack(spacing: 10) {
            Button { link(match) } label: {
                Label("Link as another source", systemImage: "link").font(.headline).frame(maxWidth: .infinity).frame(minHeight: 50)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(MangaStyle.accent).foregroundStyle(.black)
            .disabled(working || !fits).accessibilityIdentifier("duplicate-link")
            Text(fits ? "One series in Saved with both sources. Progress, bookmarks and categories are kept, and nothing is replaced."
                      : "This series already has the most sources it can link.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { separate() } label: {
                Text("Add as a separate series").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(minHeight: 44)
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(working).accessibilityIdentifier("duplicate-separate")
            Button("Don't save") { dismiss() }.font(.subheadline).disabled(working).padding(.top, 2)
        }
    }

    private func link(_ match: MangaLibraryEntry) {
        working = true
        Task {
            await reading.save(request.title, saved: true, chapters: request.chapters, linkingTo: match.primary.id, confirmed: true)
            if reading.group(containing: request.title.id) != nil { categories.merge(match.memberIDs + [request.title.id]) }
            working = false
            dismiss()
        }
    }

    private func separate() {
        guard !reading.categoryPreference.asks else {
            withAnimation(AppMotion.content(reduceMotion)) {
                filing = SeriesCategoryRequest(title: request.title, chapters: request.chapters, confirmed: true)
            }
            return
        }
        working = true
        Task {
            await reading.save(request.title, chapters: request.chapters, in: reading.startingCategories(for: request.title.id), confirmed: true)
            working = false
            dismiss()
        }
    }
}
