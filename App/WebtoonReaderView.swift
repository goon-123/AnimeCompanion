import SwiftUI
import UIKit
import AnimeCore

enum WebtoonNextChapterLoad: Equatable {
    case idle, loading
    case failed(String, needsVerification: Bool)

    var needsVerification: Bool {
        if case .failed(_, let needed) = self { return needed }
        return false
    }
    var failed: Bool {
        if case .failed = self { return true }
        return false
    }
}

@MainActor
final class WebtoonReaderModel: ObservableObject {
    typealias PageLoader = @MainActor (MangaExtensionStore, MangaSourceReference, SourceMangaChapter) async throws -> [SourceMangaImage]
    let title: MangaTitleReference
    let chapters: [SourceMangaChapter]
    @Published private(set) var chapter: SourceMangaChapter
    @Published private(set) var strip = WebtoonPageStrip()
    @Published var loading = false
    @Published var error: String?
    @Published var needsVerification = false
    @Published private(set) var nextLoad = WebtoonNextChapterLoad.idle
    @Published private(set) var preparedNext: PreparedChapter?
    struct PreparedChapter {
        let chapter: SourceMangaChapter
        let pages: [SourceMangaImage]
        let revision: String
    }
    @Published var controls = true
    @Published var autoScroll = false
    @Published var currentPage = 0
    @Published var jump: WebtoonJump?
    private(set) var initial: MangaReadingPosition?
    private(set) var layoutID = UUID()
    private var reading: MangaReadingStore?
    private var generation = UUID()
    var onCompleted: ((MangaTitleReference, SourceMangaChapter) -> Void)?
    private var completedReports = Set<String>()
    private var unsaved: [String: MangaReadingPosition] = [:]
    private var saveTask: Task<Void, Never>?
    private var nextTask: (id: UUID, chapter: SourceMangaChapter, task: Task<Void, Never>)?
    private var nextTimeout: Task<Void, Never>?
    private let nextChapterLimit: Duration
    private let pageLoader: PageLoader
    private var startAtBeginning = false
    private var chapterIndex: Int { chapters.firstIndex(of: chapter) ?? 0 }
    var pageCount: Int { strip.chapter(url: chapter.url)?.count ?? 0 }
    var hasNext: Bool { chapterIndex + 1 < chapters.count }
    var hasPrevious: Bool { chapterIndex > 0 }
    var hasNextAtEnd: Bool { followingChapter != nil }
    private var autoLoadNextChapter = true
    private var followingChapter: SourceMangaChapter? {
        guard let tail = strip.chapters.last, let index = chapters.firstIndex(of: tail.chapter),
              chapters.indices.contains(index + 1) else { return nil }
        return chapters[index + 1]
    }
    init(_ route: MangaReaderRoute, nextChapterLimit: Duration = .seconds(30),
         pageLoader: @escaping PageLoader = { try await $0.pages($1, chapter: $2) }) {
        title = route.title; chapters = route.chapters; chapter = route.chapter; startAtBeginning = route.startAtBeginning
        self.nextChapterLimit = nextChapterLimit; self.pageLoader = pageLoader
    }
    func load(extensions: MangaExtensionStore, reading: MangaReadingStore) async {
        guard !loading, strip.pages.isEmpty else { return }
        if self.reading == nil { setAutoLoad(reading.state.preferences.autoLoadNextChapter) }
        self.reading = reading
        let token = UUID(); generation = token
        loading = true; error = nil; needsVerification = false
        defer { if generation == token { loading = false } }
        do {
            let list = try await loadPages(chapter, extensions: extensions)
            guard generation == token else { return }
            showPages(list)
        } catch is CancellationError {} catch {
            if generation == token {
                self.error = error.localizedDescription
                needsVerification = MangaExtensionError.needsWebsiteVerification(error)
            }
        }
    }
    private func loadPages(_ chapter: SourceMangaChapter, extensions: MangaExtensionStore) async throws -> [SourceMangaImage] {
        let list = try await pageLoader(extensions, title.source, chapter)
        try Task.checkCancellation()
        guard !list.isEmpty else { throw WebtoonReaderError.empty }
        guard list.count <= 5000 else { throw MangaExtensionError.oversized }
        return list
    }
    private func showPages(_ list: [SourceMangaImage]) {
        let saved = reading?.record(title.id)?.position(for: chapter.url)
        initial = !startAtBeginning && (saved?.pageCount ?? 0) > 0 ? saved?.clamped(to: list.count) : nil
        currentPage = initial?.pageIndex ?? 0
        var pages = WebtoonPageStrip()
        pages.append(chapter, pages: list)
        strip = pages
        startAtBeginning = false
    }
    func position(in segment: WebtoonPageStrip.Chapter, page: Int, fraction: Double, displayPage: Int, complete: Bool,
                  finished: WebtoonPageStrip.Chapter?, preloadWith extensions: MangaExtensionStore?) {
        guard let current = strip.chapter(url: segment.chapter.url), current.range == segment.range else { return }
        if let finished, unsaved[finished.chapter.url]?.completed != true, !completedReports.contains(finished.chapter.url) {
            let url = finished.chapter.url
            let anchor = unsaved[url] ?? reading?.record(title.id)?.position(for: url)
            remember(finished, page: anchor?.pageIndex ?? finished.count - 1, fraction: anchor?.fraction ?? 1, complete: true)
        }
        if chapter != segment.chapter { chapter = segment.chapter; jump = nil }
        if currentPage != displayPage { currentPage = displayPage }
        remember(segment, page: page, fraction: fraction, complete: complete)
        if let extensions { prepareNext(extensions: extensions) }
        guard saveTask == nil else { return }
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)); try Task.checkCancellation() } catch { return }
            guard let self else { return }
            self.saveTask = nil
            await self.savePositions()
        }
    }
    private func remember(_ segment: WebtoonPageStrip.Chapter, page: Int, fraction: Double, complete: Bool) {
        let whereRead = segment.chapter
        let point = MangaReadingPosition(chapterURL: whereRead.url, chapterName: whereRead.name, pageIndex: page,
            pageCount: segment.count, fraction: fraction, completed: complete || completedReports.contains(whereRead.url))
        unsaved[whereRead.url] = point
        if complete && completedReports.insert(whereRead.url).inserted { onCompleted?(title, whereRead) }
    }
    func goToPage(_ index: Int) {
        guard let segment = strip.chapter(url: chapter.url) else { return }
        currentPage = min(max(0, index), segment.count - 1)
        jump = WebtoonJump(page: segment.range.lowerBound + currentPage, fraction: 0)
    }
    func flush() async {
        saveTask?.cancel(); saveTask = nil
        await savePositions()
    }
    private func savePositions() async {
        guard let reading, !unsaved.isEmpty else { return }
        let points = unsaved.values.sorted { $0.updatedAt < $1.updatedAt }
        unsaved.removeAll()
        if !(await reading.progress(title, positions: points)) {
            for point in points where unsaved[point.chapterURL] == nil { unsaved[point.chapterURL] = point }
        }
    }
    func select(_ value: SourceMangaChapter, extensions: MangaExtensionStore, fromBeginning: Bool = false) async {
        guard value != chapter else { return }
        autoScroll = false
        let token = generation
        if let pending = nextTask, pending.chapter == value { await pending.task.value }
        guard generation == token, value != chapter, !Task.isCancelled else { return }
        await flush()
        guard generation == token, value != chapter, !Task.isCancelled else { return }
        let ready = strip.chapter(url: value.url).map { Array(strip.pages[$0.range]) }
            ?? preparedNext.flatMap { $0.chapter == value && $0.revision == extensions.searchRevision(title.source) ? $0.pages : nil }
        cancelPrefetch()
        nextLoad = .idle
        autoScroll = false; controls = true
        initial = nil; currentPage = 0; jump = nil; error = nil; needsVerification = false
        generation = UUID(); layoutID = UUID(); loading = false; chapter = value
        startAtBeginning = fromBeginning
        if let ready { showPages(ready) }
        else { strip = WebtoonPageStrip() }
    }
    func prepareNext(extensions: MangaExtensionStore, approaching tailURL: String? = nil, retry: Bool = false) {
        guard autoLoadNextChapter, let tail = strip.chapters.last, let next = followingChapter,
              nextTask == nil, preparedNext == nil else { return }
        guard retry || (nextLoad == .idle && (tailURL ?? chapter.url) == tail.chapter.url) else { return }
        requestNext(next, extensions: extensions, restartOnChange: true)
    }
    private func requestNext(_ next: SourceMangaChapter, extensions: MangaExtensionStore, restartOnChange: Bool) {
        let id = UUID()
        let revision = extensions.searchRevision(title.source)
        nextLoad = .loading
        let task = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            do {
                let values = try await MangaRuntime.$quietSourceLoad.withValue(true) {
                    try await MangaRuntime.$readerContinuation.withValue(true) {
                        try await self.loadPages(next, extensions: extensions)
                    }
                }
                guard self.nextTask?.id == id else { return }
                guard revision == extensions.searchRevision(self.title.source) else {
                    self.finishNext(.idle)
                    if restartOnChange { self.requestNext(next, extensions: extensions, restartOnChange: false) }
                    else { self.nextLoad = .failed("The source session changed while loading. Try again.", needsVerification: false) }
                    return
                }
                self.preparedNext = PreparedChapter(chapter: next, pages: values, revision: revision)
                self.finishNext(.idle)
            } catch {
                guard self.nextTask?.id == id else { return }
                self.finishNext(.failed(error.localizedDescription, needsVerification: MangaExtensionError.needsWebsiteVerification(error)))
            }
        }
        nextTask = (id, next, task)
        nextTimeout = Task { [weak self, nextChapterLimit] in
            do { try await Task.sleep(for: nextChapterLimit) } catch { return }
            guard let self, self.nextTask?.id == id else { return }
            self.nextTask?.task.cancel()
            self.finishNext(.failed("The source is taking too long to load this chapter.", needsVerification: false))
        }
    }
    private func finishNext(_ state: WebtoonNextChapterLoad) {
        nextTimeout?.cancel(); nextTimeout = nil
        nextTask = nil
        nextLoad = state
    }
    func leave() {
        generation = UUID()
        cancelPrefetch()
    }
    func cancelPrefetch() {
        nextTask?.task.cancel()
        preparedNext = nil
        finishNext(.idle)
    }
    func setAutoLoad(_ enabled: Bool) {
        guard autoLoadNextChapter != enabled else { return }
        autoLoadNextChapter = enabled
        if !enabled {
            cancelPrefetch()
            strip.truncate(after: chapter.url)
        }
    }
    func preparedChapter(in extensions: MangaExtensionStore) -> PreparedChapter? {
        guard let preparedNext, preparedNext.revision == extensions.searchRevision(title.source) else { return nil }
        return preparedNext
    }
    @discardableResult
    func appendPrepared(after url: String, extensions: MangaExtensionStore) -> Bool {
        guard autoLoadNextChapter, strip.chapters.last?.chapter.url == url,
              let ready = preparedChapter(in: extensions), strip.append(ready.chapter, pages: ready.pages) else { return false }
        preparedNext = nil
        return true
    }
    func sourceRevisionChanged(extensions: MangaExtensionStore) {
        if preparedNext != nil && preparedChapter(in: extensions) == nil {
            preparedNext = nil
            prepareNext(extensions: extensions)
        }
    }
    func move(_ offset: Int, extensions: MangaExtensionStore) async {
        let index = chapterIndex + offset
        guard chapters.indices.contains(index) else { return }
        await select(chapters[index], extensions: extensions, fromBeginning: offset > 0)
    }
}

private enum WebtoonReaderError: LocalizedError {
    case empty
    var errorDescription: String? { "This source returned no pages for the chapter. Try refreshing it." }
}

struct WebtoonReaderView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    private let dismissReader: () -> Void
    // The presenting SwiftUI hierarchy can stop updating behind the custom
    // full-screen controller. Observe the window that actually hosts the reader.
    private weak var scene: UIWindowScene?
    @State private var windowActive: Bool
    @StateObject private var model: WebtoonReaderModel
    @StateObject private var progressSync = MangaProgressSyncModel()
    @State private var progressSettings = false
    @State private var preferences = WebtoonPreferences()
    @State private var loadedPreferences = false
    @State private var settings = false
    @State private var speedIndicator = ReaderSpeedIndicator()
    @State private var chapters = false
    @State private var website = false
    @State private var autoVerified = false
    @State private var closing = false
    @State private var pageJump = false
    @State private var pageNumber = ""
    @State private var restarting = false
    @State private var finishingChapter = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var originalIdleTimer = false
    @State private var capturedIdleTimer = false
    init(route: MangaReaderRoute, scene: UIWindowScene, dismiss: @escaping () -> Void) {
        self.scene = scene
        _windowActive = State(initialValue: scene.activationState == .foregroundActive)
        _model = StateObject(wrappedValue: WebtoonReaderModel(route))
        dismissReader = dismiss
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.pageCount > 0 { canvas.id(model.layoutID).ignoresSafeArea() }
            else if model.loading { ProgressView("Loading chapter…").foregroundStyle(.white) }
            else if let error = model.error {
                ContentUnavailableView {
                    Label("Chapter unavailable", systemImage: "exclamationmark.circle")
                } description: {
                    VStack(spacing: 8) {
                        Text(model.title.source.name).font(.subheadline.bold())
                            .accessibilityIdentifier("webtoon-error-source")
                        Text(error).accessibilityIdentifier("webtoon-error-description")
                    }
                } actions: {
                    MangaSourceUpdateButton(source: model.title.source) { await model.load(extensions: extensions, reading: reading) }
                    Button("Try again") { Task { await model.load(extensions: extensions, reading: reading) } }.buttonStyle(.bordered)
                    Button(model.needsVerification ? "Verify on website" : "Open source website", systemImage: "globe") { website = true }
                        .accessibilityIdentifier("webtoon-source-website")
                }.foregroundStyle(.white)
            }
            if model.controls || model.pageCount == 0 { chrome.transition(.opacity) }
            ReaderSpeedIndicatorView(indicator: speedIndicator)
        }.environment(\.colorScheme, .dark).tint(MangaStyle.accent).statusBarHidden(!model.controls && model.pageCount > 0)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.controls)
            .accessibilityAction(.escape) { close() }
            .persistentSystemOverlays(model.controls ? .visible : .hidden)
            .task(id: model.layoutID) {
                await reading.load()
                await links.load()
                let tracker = progressSync, accountStore = account, linkStore = links, readingStore = reading
                model.onCompleted = { title, chapter in
                    guard UIApplication.shared.applicationState == .active else { return }
                    tracker.completed(title: title, chapter: chapter, sharing: readingStore.sourcesSharingProgress(with: title.id),
                                      account: accountStore, links: linkStore)
                }
                if !loadedPreferences { preferences = reading.state.preferences; loadedPreferences = true }
                await model.load(extensions: extensions, reading: reading)
            }
            .onAppear {
                windowActive = scene?.activationState == .foregroundActive
                if !capturedIdleTimer { originalIdleTimer = UIApplication.shared.isIdleTimerDisabled; capturedIdleTimer = true }
                updateAwake()
            }
            .onChange(of: preferences.autoLoadNextChapter) { _, enabled in model.setAutoLoad(enabled) }
            .onChange(of: extensions.searchRevision(model.title.source)) { _, _ in
                model.sourceRevisionChanged(extensions: extensions)
            }
            .onChange(of: preferences.keepAwake) { _, _ in updateAwake() }
            .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification, object: scene)) { _ in
                windowActive = false
                model.autoScroll = false
                speedIndicator.hide()
                model.cancelPrefetch()
                UIApplication.shared.isIdleTimerDisabled = originalIdleTimer
                Task { await model.flush(); await savePreferences() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification, object: scene)) { _ in
                windowActive = true
                updateAwake()
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = originalIdleTimer
                model.autoScroll = false; model.leave()
                Task { await model.flush(); await savePreferences() }
            }
            .onChange(of: settings || chapters || website || pageJump || restarting || progressSettings) { _, presented in
                // Auto-scroll stays on and waits: `readerInteractionAllowed` stops the page.
                if presented { speedIndicator.hide() }
            }
            .alert("Go to page", isPresented: $pageJump) {
                TextField("Page number", text: $pageNumber).keyboardType(.numberPad)
                Button("Go") { if let page = Int(pageNumber) { model.goToPage(page - 1) } }
                    .disabled(Int(pageNumber).map { !(1...max(1, model.pageCount)).contains($0) } ?? true)
                Button("Cancel", role: .cancel) {}
            } message: { Text("Enter a page from 1 to \(model.pageCount).") }
            .confirmationDialog("Read this chapter from the beginning?", isPresented: $restarting, titleVisibility: .visible) {
                Button("Start at page 1") { model.goToPage(0) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Your position in this chapter will resume from page 1.") }
            .sheet(isPresented: $settings, onDismiss: {
                if model.autoScroll { model.controls = false }
                Task { await savePreferences() }
            }) {
                WebtoonSettingsView(preferences: $preferences, autoScroll: $model.autoScroll)
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $progressSettings) {
                if let activeProgressLink { MangaProgressSettingsView(link: activeProgressLink, chapters: model.chapters).id(MangaProgressPolicy.consentKey(for: activeProgressLink)) }
                else { Text("Link this source to your MangaBaka library to update progress.").padding() }
            }
            .sheet(isPresented: $chapters) { chapterPicker }
            .sheet(isPresented: $website) {
                MangaSourceSessionView(source: model.title.source, verifying: model.needsVerification || model.nextLoad.needsVerification) {
                    if model.nextLoad.needsVerification { model.prepareNext(extensions: extensions, retry: true) }
                    else { Task { await model.load(extensions: extensions, reading: reading) } }
                }
            }
            .onChange(of: model.needsVerification) { _, needed in
                guard needed, !autoVerified, !settings, !chapters, !progressSettings else { return }
                autoVerified = true
                website = true
            }
    }
    private var canvas: some View {
        let store = extensions, source = model.title.source, layoutID = model.layoutID
        return WebtoonCanvas(source: source, version: extensions.imageVersion(source),
            layoutID: layoutID, activeChapterURL: model.chapter.url, strip: model.strip, initial: model.initial, jump: model.jump,
            preferences: preferences, autoScroll: model.autoScroll, autoScrollWaits: model.controls,
            scrollingAllowed: readerInteractionAllowed,
            preloadingAllowed: readerInteractionAllowed,
            hasNext: model.hasNextAtEnd, nextLoad: model.nextLoad,
            nextOpening: model.preparedChapter(in: extensions)?.pages.first,
            loader: { try await store.imageData(source, image: $0) },
            onPosition: { segment, page, fraction, displayPage, complete, finished in
                guard !closing, model.layoutID == layoutID else { return }
                model.position(in: segment, page: page, fraction: fraction, displayPage: displayPage, complete: complete, finished: finished,
                    preloadWith: readerInteractionAllowed ? extensions : nil)
            },
            onApproachTail: { chapterURL in
                if readerInteractionAllowed { model.prepareNext(extensions: extensions, approaching: chapterURL) }
            },
            onAdvance: { chapterURL in
                guard readerInteractionAllowed && model.layoutID == layoutID else { return false }
                return model.appendPrepared(after: chapterURL, extensions: extensions)
            },
            onTap: { model.controls.toggle() },
            onDrag: { if model.controls { model.controls = false } },
            onHoldChanged: { active in
                if active { model.controls = false } else { speedIndicator.hide() }
            },
            onHoldSpeed: { speed, settled in
                if settled {
                    preferences.holdScrollSpeed = speed
                    Task { await savePreferences() }
                } else { speedIndicator.show(speed) }
            },
            onAutoStop: { model.autoScroll = false; model.controls = true },
            onRetryNext: {
                if !preferences.autoLoadNextChapter { Task { await model.move(1, extensions: extensions) } }
                else if model.nextLoad.needsVerification { website = true }
                else { model.prepareNext(extensions: extensions, retry: true) }
            })
    }
    private var chrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { close() } label: { Image(systemName: "chevron.left") }
                    .readerCircle().disabled(closing).accessibilityLabel("Back to chapters").accessibilityIdentifier("webtoon-close")
                Spacer(minLength: 0)
                Button { chapters = true } label: {
                    HStack(spacing: 9) {
                        VStack(spacing: 3) {
                            Text(model.chapter.name).font(.subheadline.bold()).lineLimit(1)
                            Text(model.title.manga.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Image(systemName: "chevron.down").font(.caption)
                    }.padding(.horizontal, 16).padding(.vertical, 10).readerControlSurface(in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("webtoon-chapters")
                Spacer(minLength: 0)
                Button { settings = true } label: { Image(systemName: "slider.horizontal.3") }
                    .readerCircle().accessibilityLabel("Reader settings").accessibilityIdentifier("webtoon-settings")
            }.padding(.horizontal, 16).padding(.top, 8)
            if let message = reading.error {
                Text(message).font(.caption).padding(12).readerControlSurface(in: Capsule()).padding(.top, 8)
            }
            if let message = progressSync.message {
                HStack {
                    Text(message).font(.caption)
                    if progressSync.failed { Button("Retry") { progressSync.retry(account: account, links: links) }.font(.caption.bold()) }
                }.padding(12).readerControlSurface(in: Capsule()).padding(.horizontal, 16).padding(.top, 8)
            }
            Spacer()
            if model.pageCount > 0 {
                readingPanel.padding(.horizontal, 16).padding(.bottom, 12)
            }
        }.foregroundStyle(.white).environment(\.colorScheme, .dark)
    }
    private var activeProgressLink: MangaSourceLink? {
        let all = Array(links.state.links.values)
        let enabled = Set(all.filter { UserDefaults.standard.bool(forKey: MangaProgressPolicy.consentKey(for: $0)) }.map(MangaProgressPolicy.consentKey))
        return MangaProgressPolicy.automaticLink(for: model.title.id, accountID: account.profile?.id, links: all, enabledKeys: enabled)
            ?? MangaProgressPolicy.link(for: model.title.id, accountID: account.profile?.id, links: all)
    }
    private var readerInteractionAllowed: Bool { !settings && !chapters && !website && !pageJump && !restarting && !progressSettings && !closing && windowActive }
    private var readingPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                Button { Task { await model.move(-1, extensions: extensions) } } label: { Image(systemName: "backward.end.fill").frame(width: 44, height: 44) }
                    .disabled(!model.hasPrevious).accessibilityLabel("Previous chapter").accessibilityIdentifier("webtoon-previous-chapter")
                Spacer(minLength: 0)
                Button { pageNumber = String(model.currentPage + 1); pageJump = true } label: {
                    VStack(spacing: 3) {
                        Text("\(model.currentPage + 1) / \(model.pageCount)").font(.subheadline.monospacedDigit().bold())
                            .accessibilityIdentifier("webtoon-page-counter")
                        Text("Go to page").font(.caption2).foregroundStyle(.secondary)
                    }.frame(minHeight: 44)
                }.accessibilityLabel("Go to page").accessibilityValue("\(model.currentPage + 1) / \(model.pageCount)").accessibilityIdentifier("webtoon-go-to-page")
                Spacer(minLength: 0)
                Button { Task { await model.move(1, extensions: extensions) } } label: { Image(systemName: "forward.end.fill").frame(width: 44, height: 44) }
                    .disabled(!model.hasNext).accessibilityLabel("Next chapter").accessibilityIdentifier("webtoon-next-chapter")
                readerOptions
            }
            Slider(value: Binding(get: { Double(model.currentPage) }, set: { value in
                model.goToPage(Int(value.rounded()))
            }), in: 0...Double(max(1, model.pageCount - 1)), step: 1).disabled(model.pageCount == 1).accessibilityLabel("Page")
                .accessibilityValue("Page \(model.currentPage + 1) of \(model.pageCount)").accessibilityIdentifier("webtoon-page-scrubber")
            Divider().overlay(.white.opacity(0.08))
            scrollControls
        }.padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 620)
            .readerControlSurface(in: RoundedRectangle(cornerRadius: 24)).buttonStyle(.plain)
    }
    private var readerOptions: some View {
        Menu {
            Button("Read from beginning", systemImage: "backward.end") { restarting = true }
            Button(model.hasNext ? "Mark read & next chapter" : "Mark chapter as read", systemImage: "checkmark.circle") {
                guard !finishingChapter else { return }
                let chapter = model.chapter
                finishingChapter = true; model.autoScroll = false
                Task {
                    await model.flush()
                    await reading.mark(model.title, chapter: chapter, read: true)
                    if reading.record(model.title.id)?.position(for: chapter.url)?.completed == true {
                        progressSync.completed(title: model.title, chapter: chapter,
                                               sharing: reading.sourcesSharingProgress(with: model.title.id), account: account, links: links)
                    }
                    if model.chapter.url == chapter.url, reading.record(model.title.id)?.position(for: chapter.url)?.completed == true, model.hasNext {
                        await model.move(1, extensions: extensions)
                    }
                    finishingChapter = false
                }
            }.disabled(finishingChapter || reading.loading || reading.unreadable)
            if activeProgressLink != nil {
                Button("MangaBaka progress", systemImage: "checkmark.circle") { progressSettings = true }
            }
            Button("Open source website", systemImage: "globe") { website = true }
            if let url = model.title.source.webURL(for: model.chapter.url) {
                ShareLink(item: url) { Label("Share chapter", systemImage: "square.and.arrow.up") }
            }
            Button("Hide controls", systemImage: "eye.slash") { model.controls = false }
        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
            .accessibilityLabel("Reader actions").accessibilityIdentifier("webtoon-actions")
    }
    @ViewBuilder private var scrollControls: some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: 6) { scrollToggle; speedControls }
        } else {
            HStack(spacing: 10) { scrollToggle; Spacer(minLength: 0); speedControls }
        }
    }
    private var scrollToggle: some View {
        Button {
            model.autoScroll.toggle()
            // It waits while the controls are up, so starting it puts them away.
            if model.autoScroll { model.controls = false }
        } label: {
            Label(model.autoScroll ? "Stop auto-scroll" : "Auto-scroll", systemImage: model.autoScroll ? "stop.fill" : "play.fill")
                .font(.caption.bold()).frame(minHeight: 44)
        }.accessibilityIdentifier("webtoon-auto-scroll-toggle")
            .accessibilityValue(model.autoScroll ? "On" : "Off")
    }
    private var speedControls: some View {
        HStack(spacing: 6) {
            Button { preferences.autoScrollSpeed = WebtoonScrollSpeed.slower(than: preferences.autoScrollSpeed) } label: { Image(systemName: "minus").frame(width: 40, height: 44) }
                .disabled(preferences.autoScrollSpeed <= WebtoonScrollSpeed.levels[0])
                .accessibilityLabel("Scroll slower").accessibilityIdentifier("webtoon-scroll-slower")
            WebtoonSpeedMenu(name: "Auto-scroll speed", speed: $preferences.autoScrollSpeed)
            Button { preferences.autoScrollSpeed = WebtoonScrollSpeed.faster(than: preferences.autoScrollSpeed) } label: { Image(systemName: "plus").frame(width: 40, height: 44) }
                .disabled(preferences.autoScrollSpeed >= WebtoonPreferences.scrollSpeedRange.upperBound)
                .sensoryFeedback(.selection, trigger: preferences.autoScrollSpeed) { _, _ in preferences.speedHaptics }
                .accessibilityLabel("Scroll faster").accessibilityIdentifier("webtoon-scroll-faster")
        }.buttonStyle(.plain)
    }
    private var chapterPicker: some View {
        MangaReaderChapterPicker(title: model.title.manga.title, chapters: model.chapters, current: model.chapter,
            record: reading.record(model.title.id), onSelect: { chapter in
                chapters = false; Task { await model.select(chapter, extensions: extensions) }
            }, onDone: { chapters = false })
    }
    /// Never before the saved ones are in: closing early must not replace them with defaults.
    private func savePreferences() async {
        guard loadedPreferences else { return }
        await reading.preferences(preferences)
    }
    private func updateAwake() { UIApplication.shared.isIdleTimerDisabled = windowActive && preferences.keepAwake ? true : originalIdleTimer }
    private func close() {
        guard !closing else { return }
        closing = true
        model.leave()
        dismissReader()
    }
}

private extension View {
    func readerCircle() -> some View {
        font(.system(size: 17, weight: .semibold)).frame(width: 46, height: 46)
            .readerControlSurface(in: Circle()).buttonStyle(.plain)
    }
}

private struct WebtoonSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var preferences: WebtoonPreferences
    @Binding var autoScroll: Bool
    var body: some View {
        AppNavigationStack {
            Form { WebtoonSettingsSections(preferences: $preferences, autoScroll: $autoScroll) }
                .navigationTitle("Webtoon reader").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.environment(\.colorScheme, .dark).tint(MangaStyle.accent)
    }
}

/// The reader's preferences, for its own sheet and for Settings. Auto-scroll
/// itself is switched on only while reading.
struct WebtoonSettingsSections: View {
    @Binding var preferences: WebtoonPreferences
    var autoScroll: Binding<Bool>? = nil
    @AppStorage(MangaAnimation.enabledKey) private var animatedImages = true
    var body: some View {
        Section {
            Picker("Background", selection: $preferences.background) {
                Text("Black").tag(WebtoonPreferences.Background.black)
                Text("Charcoal").tag(WebtoonPreferences.Background.charcoal)
                Text("Paper").tag(WebtoonPreferences.Background.paper)
            }.pickerStyle(.segmented).settingsAnchor(.readerDisplay)
            VStack(alignment: .leading, spacing: 10) {
                LabeledContent("Side padding", value: "\(Int(preferences.sidePadding * 100))%")
                Slider(value: $preferences.sidePadding, in: 0...0.12, step: 0.01).accessibilityIdentifier("webtoon-side-padding")
            }
            Toggle("Play animated images", isOn: $animatedImages).settingsAnchor(.readerAnimation).accessibilityIdentifier("webtoon-animated-images")
        } header: { Text("Display") }
        footer: { Text("Animated GIF, WebP and PNG pages and covers play while they are on screen.") }
        Section {
            Toggle("Automatically load next chapter", isOn: $preferences.autoLoadNextChapter)
                .settingsAnchor(.readerNextChapter).accessibilityIdentifier("webtoon-load-next-chapter")
        } header: { Text("Chapters") }
        Section {
            Toggle("Hold to scroll", isOn: $preferences.holdToScroll).settingsAnchor(.readerHold).accessibilityIdentifier("webtoon-hold-to-scroll")
            if preferences.holdToScroll {
                WebtoonSpeedRow(name: "Hold speed", speed: $preferences.holdScrollSpeed, identifier: "webtoon-hold-speed")
                Picker("Speed up by sliding", selection: $preferences.holdInverted) {
                    Text("Down").tag(false)
                    Text("Up").tag(true)
                }.accessibilityIdentifier("webtoon-hold-direction")
                Toggle("Haptic feedback", isOn: $preferences.speedHaptics).accessibilityIdentifier("webtoon-speed-haptics")
            }
        } header: { Text("Hold to scroll") }
        footer: { Text("Hold a finger on the page to scroll. Slide it \(preferences.holdInverted ? "up" : "down") to go faster or \(preferences.holdInverted ? "down" : "up") to go slower, and lift it to stop. The reader remembers the speed.") }
        Section {
            if let autoScroll { Toggle("Auto-scroll", isOn: autoScroll).accessibilityIdentifier("webtoon-auto-scroll") }
            WebtoonSpeedRow(name: "Auto-scroll speed", speed: $preferences.autoScrollSpeed, identifier: "webtoon-auto-speed").settingsAnchor(.readerAutoScroll)
        } header: { Text("Auto-scroll") }
        footer: { Text("Rest a finger on the page to pause or move around; it carries on when you let go. A quick tap opens the controls, and it waits until you tap them away. Leaving the app turns it off.") }
        Section {
            Toggle("Keep screen awake", isOn: $preferences.keepAwake).settingsAnchor(.readerAwake)
            Label("Tap to show or hide controls", systemImage: "hand.tap")
            Label("Pinch or double-tap to zoom", systemImage: "arrow.up.left.and.arrow.down.right")
            Label("Swipe right anywhere to go back", systemImage: "arrow.right")
        } header: { Text("Comfort & gestures") }
    }
}

/// A speed in settings: its level, and a slider that stops at each one.
private struct WebtoonSpeedRow: View {
    let name: String
    @Binding var speed: Double
    let identifier: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent(name) { Text(WebtoonScrollSpeed.label(speed)).monospacedDigit().accessibilityIdentifier(identifier) }
            Slider(value: Binding(get: { Double(WebtoonScrollSpeed.nearestIndex(to: speed)) }, set: { value in
                let level = Int(value.rounded())
                // Opening settings doesn't move a speed set between two levels.
                if level != WebtoonScrollSpeed.nearestIndex(to: speed) { speed = WebtoonScrollSpeed.levels[level] }
            }), in: 0...Double(WebtoonScrollSpeed.levels.count - 1), step: 1)
                .accessibilityLabel(name).accessibilityValue(WebtoonScrollSpeed.label(speed))
                .accessibilityIdentifier(identifier + "-slider")
        }
    }
}

private struct WebtoonSpeedMenu: View {
    let name: String
    @Binding var speed: Double
    var body: some View {
        Menu {
            Picker(name, selection: $speed) {
                ForEach(WebtoonScrollSpeed.levels, id: \.self) { Text(WebtoonScrollSpeed.label($0)).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(WebtoonScrollSpeed.label(speed)).monospacedDigit()
                Image(systemName: "chevron.down").font(.caption2)
            }.font(.caption.bold()).frame(minWidth: 52, minHeight: 44)
        }.accessibilityLabel(name).accessibilityValue(WebtoonScrollSpeed.label(speed))
            .accessibilityIdentifier("webtoon-scroll-speed")
    }
}
