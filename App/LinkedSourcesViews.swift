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

/// What the sources sheet asked for. The page does it once the sheet has closed.
enum SourceSheetAction {
    case read(MangaTitleReference)
    case search
    case migrate
    case web(SeriesWebPage)
    /// The open source's own series page.
    case page
    /// Forgets which source the MangaBaka entry reads from.
    case removeLink
}

/// The sources a series page compares: every linked one, or just the open title.
@MainActor
struct SeriesSourceSet {
    let sources: [MangaReadingRecord]
    let group: MangaSeriesGroup?
    let comparison: MangaSourceComparison

    /// `chapters` stand in for a title that isn't saved, which has no record yet.
    init(titleID: String, title: MangaTitleReference?, chapters: [SourceMangaChapter], reading: MangaReadingStore, showMature: Bool) {
        group = reading.group(containing: titleID)
        var sources = reading.linkedSources(of: titleID).filter { showMature || !$0.title.source.adult || $0.id == titleID }
        if !sources.contains(where: { $0.id == titleID }), let title {
            var record = MangaReadingRecord(title: title)
            if !chapters.isEmpty { record.setChapters(chapters) }
            sources.insert(record, at: 0)
        }
        self.sources = sources
        comparison = MangaSourceComparison(sources: sources, syncsProgress: group?.syncsProgress ?? true)
    }
    func name(_ id: String) -> String { sources.first { $0.id == id }?.title.source.name ?? "Another source" }
    /// How the other sources compare with the one being read. Notable when another has more to read.
    func hint(for id: String) -> (text: String, notable: Bool) {
        guard sources.count > 1 else { return ("Find, link or switch sources", false) }
        switch comparison.hint(for: id) {
        case .newer(let source, let chapters):
            let count = LinkedSourceText.number(chapters)
            return ("\(name(source)) has \(count) newer \(chapters == 1 ? "chapter" : "chapters")", true)
        case .moreChapters(let source, let more):
            return ("\(name(source)) lists \(more.formatted()) more \(more == 1 ? "chapter" : "chapters")", true)
        case .upToDate: return ("Reading from the most up-to-date source", false)
        case .differentNumbering: return ("Linked sources number chapters differently", false)
        case nil: return ("Compare \(sources.count) linked sources", false)
        }
    }
}

extension LinkedSourcesLoader {
    /// Checks the other sources quietly, each at most every six hours.
    func checkOthers(than title: MangaTitleReference, in set: SeriesSourceSet, extensions: MangaExtensionStore, reading: MangaReadingStore) async {
        let others = set.sources.filter { $0.id != title.id }.map(\.title)
        guard !others.isEmpty else { return }
        await refresh(others, extensions: extensions, reading: reading, quiet: true, olderThan: 6 * 60 * 60)
    }
}

/// The source's own icon, or a book when it isn't installed.
struct SourceIcon: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    let source: MangaSourceReference
    var size: CGFloat = 24
    var body: some View {
        if let entry = extensions.installed(source.extensionID)?.descriptor {
            MangaExtensionIcon(entry: entry, size: size).accessibilityHidden(true)
        } else {
            Image(systemName: "book.closed.fill").font(.system(size: size * 0.45)).foregroundStyle(.secondary)
                .frame(width: size, height: size).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: size * 0.25))
                .accessibilityHidden(true)
        }
    }
}

/// Under a source page's cover: the source control, then the way to the series'
/// MangaBaka page when it's linked. With one source there is nothing to compare,
/// so the control is "Manage source"; with more it names the one being read and
/// says when another has more to read. Opens the sources sheet.
struct SourceSelector: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    let title: MangaTitleReference
    let chapters: [SourceMangaChapter]
    @ObservedObject var loader: LinkedSourcesLoader
    /// Opens the linked MangaBaka series. Nil when there is none.
    var openMangaBaka: (() -> Void)? = nil
    let open: () -> Void

    var body: some View {
        let set = SeriesSourceSet(titleID: title.id, title: title, chapters: chapters, reading: reading,
                                  showMature: contentPreferences.mangaBakaContent.allowsMatureSources)
        let hint = set.hint(for: title.id), several = set.sources.count > 1
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                Button(action: open) {
                    HStack(spacing: 7) {
                        SourceIcon(source: title.source, size: 22)
                        Text(several ? title.source.name : "Manage source").font(.footnote.weight(.semibold)).lineLimit(1)
                        SourceCount(count: set.sources.count)
                        if loader.busy { ProgressView().controlSize(.mini) }
                        if several { Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary) }
                    }
                    .padding(.leading, 6).padding(.trailing, 12).frame(minHeight: 34)
                    .background(.primary.opacity(0.10), in: Capsule())
                    .frame(minHeight: 44).foregroundStyle(.primary).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(SourceMenuDescription(name: title.source.name, count: set.sources.count, hint: hint.text, managesOne: true))
                if let openMangaBaka {
                    Button(action: openMangaBaka) {
                        HStack(spacing: 6) {
                            Image(systemName: "link").font(.caption.weight(.bold))
                            Text("MangaBaka").font(.footnote.weight(.semibold)).lineLimit(1)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).opacity(0.7)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .background(LinkStyle.tint.opacity(0.18), in: Capsule())
                        .frame(minHeight: 44).foregroundStyle(LinkStyle.tint).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).layoutPriority(1)
                    .accessibilityLabel("Linked to MangaBaka").accessibilityHint("Opens the MangaBaka page of this series")
                    .accessibilityIdentifier("manga-open-mangabaka")
                }
            }
            if hint.notable {
                Text(hint.text).font(.caption).foregroundStyle(MangaStyle.accent).onTapGesture(perform: open).accessibilityHidden(true)
            }
        }
        .task(id: set.group?.members ?? []) { await loader.checkOthers(than: title, in: set, extensions: extensions, reading: reading) }
    }
}

/// "+2" beside the source's name when the series has others.
struct SourceCount: View {
    let count: Int
    var body: some View {
        if count > 1 {
            Text("+\(count - 1)").font(.caption2.weight(.bold)).monospacedDigit()
                .padding(.horizontal, 6).padding(.vertical, 2).background(.primary.opacity(0.12), in: Capsule())
        }
    }
}

/// The pill and the card read the same to VoiceOver.
struct SourceMenuDescription: ViewModifier {
    let name: String, count: Int, hint: String
    /// The control reads "Manage source" while there is only one.
    var managesOne = false
    func body(content: Content) -> some View {
        content.accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel((managesOne && count < 2 ? "Manage source, " : "Source, ") + name + (count > 1 ? ", \(count) linked sources" : ""))
            .accessibilityValue(hint)
            .accessibilityHint("Compares, switches and manages sources")
            .accessibilityIdentifier("manga-source-menu")
    }
}

// MARK: Compare, switch and manage

/// Everything about a series' sources in one sheet: how they compare, then
/// finding, linking, moving and unlinking them, then how they share progress.
/// Tapping a source reads from it; the preferred source is a separate choice.
struct LinkedSourcesSheet: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.dismiss) private var dismiss
    /// The source open on the page behind the sheet.
    let titleID: String
    /// The open title and its chapters, for a series that isn't saved.
    var title: MangaTitleReference? = nil
    var chapters: [SourceMangaChapter] = []
    /// The series' entry on MangaBaka's website, when it's linked.
    var mangaBakaPage: SeriesWebPage? = nil
    /// Opened from the series' MangaBaka page, which reads from this source.
    var onMangaBaka = false
    @ObservedObject var loader: LinkedSourcesLoader
    /// Reloads the open title on its page, so the page and the sheet agree.
    var refreshCurrent: (() async -> Void)? = nil
    /// Called just before the sheet closes; the page acts after it has.
    let perform: (SourceSheetAction) -> Void
    @State private var refreshingCurrent = false
    @State private var unlinking: MangaReadingRecord?
    @State private var linking = false
    @State private var removingLink = false

    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }

    var body: some View {
        let set = SeriesSourceSet(titleID: titleID, title: title, chapters: chapters, reading: reading, showMature: showMature)
        AppNavigationStack {
            List {
                comparison(set)
                management(set)
                if let group = set.group { progress(group) }
            }
            .navigationTitle("Sources").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { Task { await refresh(set) } } label: {
                        if busy { ProgressView() } else { Label("Refresh all", systemImage: "arrow.clockwise") }
                    }
                    .disabled(busy)
                    .accessibilityLabel("Refresh all sources")
                    .accessibilityIdentifier("linked-sources-refresh")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("linked-sources-done")
                }
            }
            .refreshable { await refresh(set) }
            .task {
                // Sources never checked load once, so there's something to compare.
                let unchecked = set.sources.filter { $0.chapterDigest == nil && $0.id != titleID }.map(\.title)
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
                Text("It stays in My Library as its own series, with its reading progress, bookmarks and categories.")
            }
            .confirmationDialog("Remove linked reading source?", isPresented: $removingLink, titleVisibility: .visible) {
                Button("Remove link", role: .destructive) { finish(.removeLink) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Your saved manga and chapter history are kept. You can link another source later.") }
            .sheet(isPresented: $linking) { LinkSeriesPicker(titleID: titleID) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("linked-sources-sheet")
    }

    private var busy: Bool { loader.busy || refreshingCurrent }
    private func finish(_ action: SourceSheetAction) { perform(action); dismiss() }
    private func refresh(_ set: SeriesSourceSet) async {
        guard !busy else { return }
        let others = set.sources.map(\.title).filter { refreshCurrent == nil || $0.id != titleID }
        async let rest: Void = loader.refresh(others, extensions: extensions, reading: reading)
        if let refreshCurrent {
            refreshingCurrent = true
            await refreshCurrent()
            refreshingCurrent = false
        }
        await rest
    }

    // MARK: Comparison

    @ViewBuilder private func comparison(_ set: SeriesSourceSet) -> some View {
        let name = set.sources.first { $0.id == titleID }?.title.manga.title ?? set.sources.first?.title.manga.title ?? ""
        Section {
            ForEach(set.sources) { row($0, set: set, seriesName: name) }
        } header: {
            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).textCase(nil).lineLimit(2)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if set.sources.count > 1 { Text("Tap a source to read from it. The series opens with its preferred source.") }
                if set.comparison.hasDifferentNumbering {
                    Text("Some of these sources number chapters differently, so AniNext can't tell which is further ahead or what's missing. Counts, dates and progress are still shown.")
                        .accessibilityIdentifier("linked-sources-numbering")
                }
            }
        }
    }

    private func row(_ source: MangaReadingRecord, set: SeriesSourceSet, seriesName: String) -> some View {
        let current = source.id == titleID, info = set.comparison.row(source.id)
        let readable = extensions.canRead(source.title)
        let preferred = set.group?.preferred == source.id
        return HStack(alignment: .top, spacing: 6) {
            Button { choose(source) } label: {
                HStack(alignment: .top, spacing: 12) {
                    MangaCover(title: source.title, width: 56).frame(width: 56, height: 82)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            SourceIcon(source: source.title.source, size: 22)
                            Text(source.title.source.name).font(.headline).lineLimit(1)
                            Text(source.title.source.language.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        if source.title.manga.title != seriesName {
                            Text(source.title.manga.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        labels(info, current: current, preferred: preferred, readable: readable)
                        facts(source, info: info)
                        standing(info, in: set, current: current)
                        if readable, let error = loader.errors[source.id] {
                            Text(error).font(.caption).foregroundStyle(.orange).lineLimit(3)
                        }
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(current ? .isSelected : [])
            .accessibilityHint(current ? "" : "Reads from this source")
            .accessibilityIdentifier("linked-source-" + source.title.source.id)
            VStack(spacing: 4) {
                rowMenu(source, set: set, current: current, preferred: preferred)
                if loader.loading.contains(source.id) || current && refreshingCurrent { ProgressView().controlSize(.small) }
                else if current { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(MangaStyle.accent).accessibilityHidden(true) }
            }.frame(width: 34)
        }
        .padding(.vertical, 4)
        .listRowBackground(current ? MangaStyle.accent.opacity(0.10) : nil)
        .swipeActions(edge: .trailing) {
            if set.group != nil {
                Button { unlinking = source } label: { Label("Unlink", systemImage: "link.badge.minus") }.tint(.red)
            }
        }
    }

    private func rowMenu(_ source: MangaReadingRecord, set: SeriesSourceSet, current: Bool, preferred: Bool) -> some View {
        Menu {
            if !current { Button("Read from \(source.title.source.name)", systemImage: "book") { choose(source) } }
            if set.group != nil, !preferred {
                Button("Make preferred", systemImage: "star") { Task { await reading.setPreferred(source.id) } }
            }
            if let page = SeriesWebPage.source(source.title, extensions: extensions) {
                Button("Open website", systemImage: "globe") { finish(.web(page)) }
            }
            if set.group != nil {
                Divider()
                Button("Unlink from series", systemImage: "link.badge.minus", role: .destructive) { unlinking = source }
            }
        } label: {
            Image(systemName: "ellipsis").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 34, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Options for \(source.title.source.name)")
        .accessibilityIdentifier("linked-source-options-" + source.title.source.id)
    }

    /// The highest chapter, the most entries, the fewest gaps and the newest upload are different things, so each has its own label.
    @ViewBuilder private func labels(_ info: MangaSourceComparison.Row?, current: Bool, preferred: Bool, readable: Bool) -> some View {
        if current || preferred || !readable || info?.hasLatestChapter == true || info?.hasMostChapters == true
            || info?.isMostComplete == true || info?.isMostRecent == true {
            MangaBakaFlowLayout(spacing: 5) {
                if current { tag("Currently selected", MangaStyle.accent) }
                if preferred { tag("Preferred source", StatusPalette.yellow, symbol: "star.fill") }
                if !readable { tag("Source unavailable", StatusPalette.orange) }
                if info?.hasLatestChapter == true { tag("Latest chapter", StatusPalette.green) }
                if info?.isMostComplete == true { tag("Most complete", StatusPalette.green) }
                if info?.hasMostChapters == true { tag("Most chapters", StatusPalette.blue) }
                if info?.isMostRecent == true { tag("Recently updated", StatusPalette.blue) }
            }
        }
    }
    private func tag(_ text: String, _ tint: Color, symbol: String? = nil) -> some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).font(.system(size: 8, weight: .bold)) }
            Text(text)
        }
        .font(.caption2.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
        .padding(.horizontal, 7).padding(.vertical, 3).background(tint.opacity(0.14), in: Capsule())
    }

    @ViewBuilder private func facts(_ source: MangaReadingRecord, info: MangaSourceComparison.Row?) -> some View {
        if let info, info.loaded {
            let latest = LinkedSourceText.latest(number: info.latest, name: info.latestName)
            let count = info.count.map { LinkedSourceText.chapterCount($0) + (info.repeated > 0 ? " (\(info.repeated.formatted()) repeated)" : "") }
            Text([latest.map { "Latest " + $0 }, count].compactMap { $0 }.joined(separator: " · "))
                .font(.caption.weight(.medium)).monospacedDigit().lineLimit(2)
            Text(["\(info.read.formatted()) read", info.unread.map { "\($0.formatted()) unread" }].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Text([info.updatedAt.map { "Released " + $0.formatted(.relative(presentation: .named)) },
                  info.checkedAt.map { "checked " + $0.formatted(.relative(presentation: .named)) }].compactMap { $0 }.joined(separator: " · "))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        } else {
            Text("Not checked yet. Refresh to compare.").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Where a source stands against the one being read, only when their numbering lines up.
    @ViewBuilder private func standing(_ info: MangaSourceComparison.Row?, in set: SeriesSourceSet, current: Bool) -> some View {
        if let info, info.loaded, set.sources.count > 1 {
            if !current, let own = set.comparison.row(titleID), own.loaded {
                if own.comparable, info.comparable, let mine = own.latest, let theirs = info.latest {
                    let gap = theirs - mine
                    if gap != 0 {
                        Label(LinkedSourceText.chapterGap(abs(gap)) + (gap > 0 ? " ahead of " : " behind ") + set.name(titleID),
                              systemImage: gap > 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.caption.weight(.medium)).foregroundStyle(gap > 0 ? StatusPalette.green : StatusPalette.orange)
                    } else {
                        Label("Same latest chapter as " + set.name(titleID), systemImage: "equal").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Label("Can't be compared with \(set.name(titleID)) by chapter", systemImage: "number").font(.caption).foregroundStyle(.secondary)
                }
            }
            if info.missingCount > 0 {
                Label("Missing \(LinkedSourceText.chapterCount(info.missingCount)): \(LinkedSourceText.ranges(info.missing))", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(StatusPalette.orange)
            }
        }
    }

    // MARK: Management

    @ViewBuilder private func management(_ set: SeriesSourceSet) -> some View {
        let saved = set.sources.contains(where: \.saved)
        Section {
            if onMangaBaka {
                Button { finish(.page) } label: { action("Open \(set.name(titleID)) page", "book") }
                    .accessibilityIdentifier("manga-open-source-page")
            }
            Button { finish(.search) } label: {
                action("Search all sources", "sparkle.magnifyingglass", note: onMangaBaka ? "Change the source this page reads from" : nil)
            }.accessibilityIdentifier("manga-source-global-search")
            if saved {
                Button { linking = true } label: { action("Link another saved series", "link.badge.plus") }
                    .disabled(set.sources.count >= MangaSeriesGroup.maximumMembers).accessibilityIdentifier("manga-link-series")
                Button { finish(.migrate) } label: { action("Migrate to another source", "arrow.triangle.swap", note: "Moves progress, bookmarks and categories") }
                    .accessibilityIdentifier("manga-source-migrate")
            }
            if let group = set.group, set.sources.count > 1 {
                Picker(selection: Binding(get: { group.preferred }, set: { id in Task { await reading.setPreferred(id) } })) {
                    ForEach(set.sources) { Text($0.title.source.name).tag($0.id) }
                } label: { action("Preferred source", "star") }
                    .accessibilityIdentifier("linked-sources-preferred")
                Menu {
                    ForEach(set.sources) { source in Button(source.title.source.name, role: .destructive) { unlinking = source } }
                } label: { action("Unlink a source", "link.badge.minus") }
                    .accessibilityIdentifier("linked-sources-unlink")
            }
            if let open = set.sources.first(where: { $0.id == titleID }), let page = SeriesWebPage.source(open.title, extensions: extensions) {
                Button { finish(.web(page)) } label: { action("Open in WebView", "globe", note: page.name + " website") }
                    .accessibilityIdentifier("manga-source-webview")
            }
            if let mangaBakaPage {
                Button { finish(.web(mangaBakaPage)) } label: { action("Open MangaBaka page", "books.vertical") }
                    .accessibilityIdentifier("manga-source-mangabaka-web")
            }
            if onMangaBaka {
                Button(role: .destructive) { removingLink = true } label: {
                    Label { Text("Remove link to MangaBaka") } icon: { Image(systemName: "link.badge.minus") }.foregroundStyle(.red)
                }.accessibilityIdentifier("manga-remove-source-link")
            }
        } header: { Text("Manage sources") } footer: {
            if !saved { Text("Save this series to link it with others or move it to another source.") }
        }
    }
    private func action(_ text: String, _ symbol: String, note: String? = nil) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(text).foregroundStyle(.primary)
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        } icon: { Image(systemName: symbol).foregroundStyle(MangaStyle.accent) }
    }

    private func progress(_ group: MangaSeriesGroup) -> some View {
        Section {
            Toggle(isOn: Binding(get: { group.syncsProgress }, set: { on in Task { await reading.setSyncsProgress(on, group: group.id) } })) {
                Label("Share read chapters", systemImage: "arrow.triangle.2.circlepath")
            }.tint(MangaStyle.accent).accessibilityIdentifier("linked-sources-share-progress")
        } header: { Text("Reading progress") } footer: {
            Text("When chapter numbers line up, reading a chapter on one source marks it read on the others. Sources numbered differently keep their own progress.")
        }
    }

    private func choose(_ source: MangaReadingRecord) {
        if source.id != titleID { finish(.read(source.title)) } else { dismiss() }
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
                        .buttonStyle(SheetTap(.plain))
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
            .buttonStyle(SheetTap(.borderedProminent)).buttonBorderShape(.capsule).tint(MangaStyle.accent).foregroundStyle(.black)
            .disabled(working || !fits).accessibilityIdentifier("duplicate-link")
            Text(fits ? "One series in Saved with both sources. Progress, bookmarks and categories are kept, and nothing is replaced."
                      : "This series already has the most sources it can link.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { separate() } label: {
                Text("Add as a separate series").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(minHeight: 44)
            }
            .buttonStyle(SheetTap(.bordered)).buttonBorderShape(.capsule).disabled(working).accessibilityIdentifier("duplicate-separate")
            Button("Don't save") { dismiss() }.buttonStyle(SheetTap(.borderless)).font(.subheadline).disabled(working).padding(.top, 2)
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
