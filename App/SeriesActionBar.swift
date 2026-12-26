import SwiftUI
import AnimeCore

/// The wide button of a series page's bottom bar: read, or what stands in its way.
struct SeriesBarAction {
    var title: String
    var detail: String?
    var symbol: String
    var identifier: String
    /// Chapters read, 0 to 1, drawn around the play symbol. Nil shows no ring.
    var progress: Double?
    /// Where the person stopped, for VoiceOver.
    var place = ""
    var loading = false
    var run: (() -> Void)?

    static var loadingChapters: Self { SeriesBarAction(title: "Loading chapters…", symbol: "book", identifier: "manga-read-loading", loading: true) }

    /// `place` is the last chapter opened and its page.
    static func reading(_ action: SeriesReadingAction, record: MangaReadingRecord?, chapters: [SourceMangaChapter], open: @escaping (SourceMangaChapter) -> Void) -> Self {
        let read = Set((record?.positions ?? []).filter(\.completed).map(\.chapterURL))
        let count = chapters.filter { read.contains($0.url) }.count
        let last = record?.lastChapterURL.flatMap { record?.position(for: $0) }
        let next = record?.position(for: action.chapter.url).flatMap { $0.completed ? nil : page($0) }
        return SeriesBarAction(title: action.title,
                               detail: [action.chapter.name, next].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                               symbol: action.kind == .reread ? "arrow.counterclockwise" : "play.fill", identifier: "manga-read",
                               progress: count > 0 && !chapters.isEmpty ? Double(count) / Double(chapters.count) : nil,
                               place: last.map { [$0.chapterName, $0.completed ? "Finished" : page($0)].compactMap { $0 }.joined(separator: " · ") } ?? "",
                               run: { open(action.chapter) })
    }
    private static func page(_ point: MangaReadingPosition) -> String? {
        point.pageCount > 0 ? "Page \(point.pageIndex + 1) of \(point.pageCount)" : nil
    }
}

extension View {
    /// Keeps the series bar at the bottom of the page. It fades while typing but
    /// stays in place: it may be holding the open reader.
    func seriesActionBar<Bar: View>(shown: Bool = true, @ViewBuilder _ bar: () -> Bar) -> some View {
        modifier(SeriesActionBarPlacement(shown: shown, bar: bar()))
    }
}

private struct SeriesActionBarPlacement<Bar: View>: ViewModifier {
    let shown: Bool
    let bar: Bar
    @State private var typing = false
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if shown {
                bar.frame(maxWidth: 560).padding(.horizontal, 14).padding(.top, 28).padding(.bottom, 4)
                    .frame(maxWidth: .infinity)
                    .background {
                        // Solid from the middle of the bar down, so no row shows through or under it.
                        LinearGradient(stops: [.init(color: Theme.background.opacity(0), location: 0), .init(color: Theme.background.opacity(0.75), location: 0.28),
                                               .init(color: Theme.background, location: 0.55), .init(color: Theme.background, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(.container, edges: .bottom).allowsHitTesting(false)
                    }
                    .opacity(typing ? 0 : 1).allowsHitTesting(!typing).accessibilityHidden(typing)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }
}

/// Always at the bottom of a series page: read, then the bookmark. On a series
/// linked to MangaBaka the bookmark shows its reading status and opens
/// everything about where it's kept: status, progress, updates and categories.
/// A source title that isn't linked gets Save and Link instead.
struct SeriesActionBar: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let action: SeriesBarAction
    /// The source title being read. Nil on a MangaBaka page without a source.
    let title: MangaTitleReference?
    var chapters: [SourceMangaChapter] = []
    /// Set on a MangaBaka page; a source page finds its series through the link.
    var series: MangaBakaSeries?
    /// Offers the MangaBaka series page, unless the page was opened from it.
    var offersSeriesPage = false

    @State private var saving: SeriesSaveRequest?
    @State private var linking = false
    /// Set when the link sheet linked a series, to save it once the sheet closes.
    @State private var linked: MangaBakaLinkChoice?
    @State private var categories = false
    @State private var editing: MangaBakaSeries?
    @State private var connecting = false
    @State private var unlinking: MangaSourceLink?
    @State private var working = false
    @State private var message: Message?
    /// Redraws the menu after the update switch changes, which is kept per link.
    @State private var switches = 0

    private struct Message: Equatable { let id = UUID(); let text: String; var failed = false }

    private var memberIDs: [String] { title.map { reading.memberIDs(of: $0.id) } ?? [] }
    private var saved: Bool { memberIDs.contains { reading.record($0)?.saved == true } }
    private var tracking: SeriesTracking { account.tracking(memberIDs: memberIDs, byTitle: links.linksByTitle) }
    private var sheetOpen: Bool { saving != nil || linking || categories || editing != nil || connecting }

    var body: some View {
        let tracking = tracking
        let link = tracking.link
        let trackedID = series?.id ?? link?.library.seriesID
        VStack(spacing: 8) {
            if let message { toast(message) }
            HStack(spacing: 6) {
                primary
                if !account.connected, series != nil || !tracking.isLocal {
                    side("Connect", symbol: "person.crop.circle.badge.plus", tint: .primary, narrow: title != nil) { connecting = true }
                        .accessibilityLabel("Connect MangaBaka").accessibilityIdentifier("series-connect")
                    if title != nil { saveButton(narrow: true) }
                } else if let trackedID {
                    manage(trackedID, link: link, tracking: tracking)
                } else {
                    saveButton(narrow: true)
                    side("Link", symbol: "link.badge.plus", tint: LinkStyle.tint, narrow: true) { linking = true }
                        .accessibilityLabel("Link to MangaBaka").accessibilityIdentifier("manga-link-to-library")
                }
            }
            .padding(7)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 33, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 33, style: .continuous).strokeBorder(.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain).accessibilityIdentifier("series-action-bar")
        .task { await links.load() }
        .task(id: "\(trackedID ?? 0)|\(account.connectionID)") {
            if let trackedID { await account.loadEntryIfNeeded(trackedID) }
        }
        .onChange(of: account.notice) { _, notice in
            guard let notice else { return }
            show(notice); account.notice = nil
        }
        .onChange(of: sheetOpen) { _, open in catalog.barSheetOpen = open }
        .onDisappear { catalog.barSheetOpen = false }
        .task(id: message?.id) {
            guard let message else { return }
            do { try await Task.sleep(for: .seconds(message.failed ? 6 : 2.5)) } catch { return }
            withAnimation(AppMotion.content(reduceMotion)) { self.message = nil }
        }
        .seriesSaveSheet($saving)
        .sheet(isPresented: $linking, onDismiss: finishLinking) {
            if let title { AppNavigationStack { MangaBakaLinkSheet(title: title) { linked = $0 } } }
        }
        .sheet(isPresented: $categories) {
            AppNavigationStack { SavedCategoryPicker(seriesIDs: memberIDs) }.presentationDetents([.medium, .large])
        }
        .sheet(item: $editing) { series in AppNavigationStack { MangaBakaTrackingView(series: series) } }
        .sheet(isPresented: $connecting) {
            AppNavigationStack { MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { connecting = false } } } }
        }
        .confirmationDialog("Remove the MangaBaka link?", isPresented: Binding(get: { unlinking != nil }, set: { if !$0 { unlinking = nil } }),
                            titleVisibility: .visible, presenting: unlinking) { link in
            Button("Remove link", role: .destructive) { Task { await links.setSource(nil, for: link.library) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Your saved series, reading progress and MangaBaka entry are kept.") }
    }

    // MARK: Read

    private var primary: some View {
        Button { action.run?() } label: {
            HStack(spacing: 11) {
                readSymbol
                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    if let detail = action.detail, !detail.isEmpty { Text(detail).font(.caption).opacity(0.75).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 9).padding(.trailing, 14).frame(maxWidth: .infinity).frame(height: 52)
            .foregroundStyle(Theme.onAccent)
            .background(MangaStyle.accent.opacity(action.run == nil ? 0.55 : 1))
            .clipShape(Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(action.run == nil)
        .accessibilityLabel([action.title, action.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(action.place)
        .accessibilityIdentifier(action.identifier)
    }

    /// The play symbol in a disc, with the chapters read drawn around it.
    private var readSymbol: some View {
        ZStack {
            Circle().fill(Theme.onAccent.opacity(0.12))
            if let progress = action.progress {
                Circle().inset(by: 1.5).stroke(Theme.onAccent.opacity(0.16), lineWidth: 3)
                Circle().inset(by: 1.5).trim(from: 0, to: min(1, max(0, progress)))
                    .stroke(Theme.onAccent.opacity(0.8), style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            if action.loading { ProgressView().controlSize(.small).tint(Theme.onAccent) }
            else { Image(systemName: action.symbol).font(.system(size: 13, weight: .bold)).offset(x: action.symbol == "play.fill" ? 1 : 0) }
        }.frame(width: 36, height: 36).accessibilityHidden(true)
    }

    // MARK: Side buttons

    /// Its own soft capsule beside Read. Two of them share the space of one and a half.
    private func sideLabel(_ text: String, symbol: String, tint: Color, narrow: Bool = false) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                .contentTransition(.symbolEffect(.replace))
            Text(text).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 7).foregroundStyle(tint).frame(width: narrow ? 58 : 80, height: 52)
        .background(tint.opacity(0.13), in: Capsule()).contentShape(Capsule())
    }
    private func side(_ text: String, symbol: String, tint: Color, narrow: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) { sideLabel(text, symbol: symbol, tint: tint, narrow: narrow) }.buttonStyle(.plain)
    }
    private func saveButton(narrow: Bool) -> some View {
        side(saved ? "Saved" : "Save", symbol: saved ? "bookmark.fill" : "bookmark", tint: saved ? MangaStyle.accent : .primary, narrow: narrow, run: save)
            .disabled(reading.loading || reading.unreadable)
            .accessibilityLabel(saved ? "Saved series" : "Save series")
            .accessibilityHint(saved ? "Changes its categories or removes it" : "Saves it to My Library and asks for categories")
            .accessibilityIdentifier("manga-save-title")
    }

    /// The bookmark of a linked series, showing its status.
    private func manage(_ id: Int, link: MangaSourceLink?, tracking: SeriesTracking) -> some View {
        let state = account.entries[id]?.state ?? tracking.state.entry?.state
        let status = state.flatMap(MangaBakaReadingStatus.init(rawValue:))
        let tone = TrackingStatusTone(reading: state)
        let look: (text: String, symbol: String, tint: Color) = {
            if tracking.syncFailed { return ("Not sent", "exclamationmark.triangle.fill", StatusPalette.orange) }
            guard let state else { return ("Track", "bookmark", .primary) }
            return (status == .planToRead ? "Planned" : status?.label ?? state.capitalized, "bookmark.fill", tone.color)
        }()
        return Menu {
            Section("MangaBaka status") {
                ForEach([MangaBakaReadingStatus.reading, .planToRead, .completed, .paused, .dropped, .rereading, .considering], id: \.self) { choice in
                    Button { set(choice, id: id) } label: {
                        Label(choice.label, systemImage: choice == status ? "checkmark" : TrackingStatusTone(reading: choice.rawValue).symbol(reading: true))
                    }.disabled(choice == status)
                }
            }
            Section {
                Button("Edit progress and score…", systemImage: "square.and.pencil") { edit(id) }
                    .accessibilityIdentifier("series-manage-edit")
                if let link {
                    Toggle(isOn: Binding(get: { _ = switches; return MangaProgressPolicy.updatesAutomatically(link) }, set: { on in
                        MangaProgressPolicy.setUpdatesAutomatically(on, for: link); switches += 1
                    })) { Label("Update as I read", systemImage: "arrow.triangle.2.circlepath") }
                        .accessibilityIdentifier("series-manage-automatic")
                    if tracking.syncFailed, let chapter = tracking.sync?.chapter {
                        Button("Send chapter \(SeriesTrackingText.chapter(chapter)) again", systemImage: "arrow.clockwise") { send(chapter, link: link) }
                    }
                }
            }
            if title != nil {
                Section("My Library") {
                    if saved {
                        SavedCategoryMenu(seriesIDs: memberIDs) { categories = true }
                        Button("Saved series…", systemImage: "bookmark.fill", action: save)
                    } else {
                        Button("Save to My Library", systemImage: "bookmark", action: save).accessibilityIdentifier("series-manage-save")
                    }
                }
            }
            if series == nil, let link {
                Section {
                    if offersSeriesPage {
                        Button("Open series page", systemImage: "books.vertical") { navigator?.open(LinkedSeriesRoute(link: link)) }
                    }
                    Button("Choose a different entry…", systemImage: "rectangle.2.swap") { linking = true }
                    Button("Remove MangaBaka link", systemImage: "link.badge.minus", role: .destructive) { unlinking = link }
                }
            }
        } label: {
            if working { ProgressView().frame(width: 80, height: 52) } else { sideLabel(look.text, symbol: look.symbol, tint: look.tint) }
        }
        .menuOrder(.fixed).buttonStyle(.plain).disabled(working)
        .accessibilityLabel("Linked to MangaBaka, " + (state == nil ? "not in your list" : tracking.syncFailed ? look.text : status?.label ?? look.text))
        .accessibilityHint("Changes status, progress and categories")
        .accessibilityIdentifier("series-manage")
    }

    private func toast(_ message: Message) -> some View {
        ActionMessage(text: message.text, failed: message.failed).accessibilityIdentifier("series-action-message")
    }

    // MARK: Actions

    private func show(_ text: String, failed: Bool = false) {
        withAnimation(AppMotion.content(reduceMotion)) { message = Message(text: text, failed: failed) }
    }
    private func save() {
        guard let title else { return }
        if saved { saving = .categories(SeriesCategoryRequest(title: title, saved: true)); return }
        let chapters = chapters, mature = contentPreferences.mangaBakaContent.allowsMatureSources
        Task {
            // The cover on screen counts too, so a series saved under another title is still recognized.
            let cover = await CoverFingerprints.ofShownCover(title, extensions: extensions)
            saving = await reading.beginSave(title, chapters: chapters, cover: cover, showMature: mature)
        }
    }
    private func finishLinking() {
        guard let choice = linked, let title else { return }
        linked = nil
        let chapters = chapters, mature = contentPreferences.mangaBakaContent.allowsMatureSources
        Task { saving = await reading.finishLink(choice, title: title, chapters: chapters, extensions: extensions, showMature: mature) }
    }
    private func run(_ work: @escaping () async throws -> Void) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await work() } catch is CancellationError {} catch {
                show(MangaBakaRunProblem(error)?.message ?? error.localizedDescription, failed: true)
            }
        }
    }
    private func set(_ status: MangaBakaReadingStatus, id: Int) {
        let chapter = MangaBakaTrackingCheck.localChapter(memberIDs.compactMap { reading.record($0) })
        run {
            try await account.setStatus(status, seriesID: id, readChapter: chapter)
            show("MangaBaka · " + status.label)
        }
    }
    private func edit(_ id: Int) {
        if let known = series ?? account.entries[id]?.series { editing = known; return }
        run { editing = try await account.api.details(id: id) }
    }
    private func send(_ chapter: Double, link: MangaSourceLink) {
        let connection = account.connectionID
        run {
            let value = try await account.advanceChapterProgress(for: link, chapter: chapter, expectedConnection: connection) { links.link(for: link.library) == link }
            show("MangaBaka is at chapter " + SeriesTrackingText.chapter(value))
        }
    }
}

private extension SeriesTracking {
    var isLocal: Bool { state == .local }
}

extension MangaReadingStore {
    /// A source linked to MangaBaka is saved too, asking first if it looks like a
    /// saved series. A new one is saved before its categories are asked for.
    func finishLink(_ choice: MangaBakaLinkChoice, title: MangaTitleReference, chapters: [SourceMangaChapter],
                    extensions: MangaExtensionStore, showMature: Bool) async -> SeriesSaveRequest? {
        if let other = choice.joins {
            // Both sources need a record to become one series.
            if record(other.id) == nil { await save(other, saved: true, chapters: [], confirmed: true) }
            if record(title.id)?.saved != true { await save(title, chapters: chapters, in: startingCategories(for: title.id), confirmed: true) }
            await link([other.id, title.id])
            return nil
        }
        guard choice.saves else { return nil }
        let cover = await CoverFingerprints.ofShownCover(title, extensions: extensions)
        return await beginSave(title, chapters: chapters, cover: cover, showMature: showMature, keepsSave: true)
    }
}

// MARK: On the MangaBaka page

/// One loaded chapter list per source, shared by the page's bar and its chapters tab.
@MainActor
final class SeriesBooks: ObservableObject {
    private var models: [String: MangaBookModel] = [:]
    func model(_ title: MangaTitleReference) -> MangaBookModel {
        if let known = models[title.id] { return known }
        let model = MangaBookModel(title)
        models[title.id] = model
        return model
    }
}

/// The bar of a linked series: it loads the source's chapters itself, so Read
/// works from every tab, before the chapter list was ever scrolled to.
struct LinkedSeriesBar: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var contentPreferences: AppStore
    @AppStorage("manga.chaptersNewestFirst") private var newestFirst = false
    @AppStorage(ChapterListPreferences.storageKey) private var chapterSettings = ""
    let title: MangaTitleReference
    let series: MangaBakaSeries
    @ObservedObject var model: MangaBookModel
    let showChapters: () -> Void
    @State private var reader: MangaReaderRoute?

    private var source: MangaSourceReference? { extensions.liveSource(title.source) }
    private var allowed: Bool { contentPreferences.mangaBakaContent.allowsMatureSources || !(title.source.adult || source?.adult == true) }
    private var current: MangaTitleReference { MangaTitleReference(source: source ?? title.source, manga: model.manga) }

    var body: some View {
        SeriesActionBar(action: action, title: current, chapters: model.chapters, series: series)
            .background { MangaReaderPresentation(route: $reader).allowsHitTesting(false) }
            .task(id: "\(title.id)|\(source != nil)|\(allowed)") {
                await extensions.load(refreshCatalog: false)
                guard !Task.isCancelled, source != nil, allowed else { return }
                await reading.load()
                await model.load(current, extensions: extensions, reading: reading)
            }
    }
    private var action: SeriesBarAction {
        let preferences = ChapterListPreferences(saved: chapterSettings.isEmpty ? nil : chapterSettings, legacyNewestFirst: newestFirst)
        let sequence = preferences.readingSequence(model.chapters, for: title.id), record = reading.record(title.id)
        if allowed, source != nil, let next = SeriesReadingAction(chapters: sequence, record: record) {
            return .reading(next, record: record, chapters: model.chapters) { chapter in
                reader = MangaReaderRoute(title: current, chapters: sequence, chapter: chapter)
            }
        }
        if extensions.loading || model.loading || (source != nil && allowed && !model.finished) { return .loadingChapters }
        if source == nil || !allowed {
            return SeriesBarAction(title: "Source unavailable", detail: title.source.name, symbol: "puzzlepiece.extension",
                                   identifier: "manga-read-unavailable", run: showChapters)
        }
        return .notLoaded(failed: model.error != nil, run: showChapters)
    }
}

extension SeriesBarAction {
    static func notLoaded(failed: Bool, run: @escaping () -> Void) -> Self {
        SeriesBarAction(title: failed ? "Chapters didn't load" : "No chapters yet", detail: failed ? "Tap to see why" : nil,
                        symbol: failed ? "exclamationmark.triangle" : "book", identifier: "manga-read-retry", run: run)
    }
}

extension MangaExtensionStore {
    /// The installed, enabled source behind a saved reference.
    func liveSource(_ reference: MangaSourceReference) -> MangaSourceReference? {
        guard let entry = installed(reference.extensionID), entry.enabled,
              let live = entry.sources.first(where: { $0.id == reference.sourceID }) else { return nil }
        return MangaSourceReference(installation: entry, source: live)
    }
}

extension ChapterListPreferences {
    /// What the reader steps through: the series in reading order, without hidden
    /// groups and with one version of each chapter in priority mode.
    func readingSequence(_ chapters: [SourceMangaChapter], for id: String) -> [SourceMangaChapter] {
        let options = options(for: id)
        guard options.groupMode == .priority || !options.hiddenGroups.isEmpty else { return chapters }
        let groupsOnly = ChapterListOptions(sort: .source, groupMode: options.groupMode, hiddenGroups: options.hiddenGroups, groupPriority: options.groupPriority)
        let sequence = ChapterList.arrange(chapters, options: groupsOnly, record: nil).chapters
        return sequence.isEmpty ? chapters : sequence
    }
}

// MARK: Automatic updates

extension MangaProgressPolicy {
    /// On for every linked series unless the person switched it off.
    static func updatesAutomatically(_ link: MangaSourceLink) -> Bool { choice(link) ?? true }
    static func choice(_ link: MangaSourceLink) -> Bool? { UserDefaults.standard.object(forKey: consentKey(for: link)) as? Bool }
    static func setUpdatesAutomatically(_ on: Bool, for link: MangaSourceLink) { UserDefaults.standard.set(on, forKey: consentKey(for: link)) }
}

/// What a tap just did, over the page it was done on.
struct ActionMessage: View {
    let text: String
    var failed = false
    var body: some View {
        Label(text, systemImage: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.footnote.weight(.medium)).foregroundStyle(failed ? StatusPalette.orange : .primary).lineLimit(3)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .transition(.opacity)
    }
}
