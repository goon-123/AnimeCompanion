import SwiftUI
import UIKit
import AnimeCore

struct WebtoonJump: Equatable {
    let id = UUID()
    let page: Int
    let fraction: Double
}

/// A window of reusable page views, rather than a chapter-sized bitmap stack.
/// Long source images are displayed as GPU-sized slices with zero page spacing.
@MainActor
struct WebtoonCanvas: UIViewRepresentable {
    let source: MangaSourceReference
    let version: String
    let layoutID: UUID
    let activeChapterURL: String
    let strip: WebtoonPageStrip
    let initial: MangaReadingPosition?
    let jump: WebtoonJump?
    let preferences: WebtoonPreferences
    let autoScroll: Bool
    let scrollingAllowed: Bool
    let scrubbing: Bool
    let hasNext: Bool
    let prepared: WebtoonPreparedChapter?
    let preparingNext: Bool
    let nextError: String?
    let nextNeedsVerification: Bool
    let loader: @Sendable (SourceMangaImage) async throws -> Data
    let onPosition: (WebtoonPageStrip.Chapter, Int, Int, Double, Bool) -> Void
    let onChapterEnd: (String) -> Void
    let onTap: () -> Void
    let onDrag: () -> Void
    let onHoldChanged: (Bool) -> Void
    let onAutoStop: () -> Void
    let onNext: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WebtoonScrollView {
        let scroll = WebtoonScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1; scroll.maximumZoomScale = 3
        scroll.showsVerticalScrollIndicator = false; scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceVertical = true
        scroll.accessibilityIdentifier = "webtoon-canvas"
        context.coordinator.attach(scroll)
        return scroll
    }
    func updateUIView(_ view: WebtoonScrollView, context: Context) { context.coordinator.update(self) }
    static func dismantleUIView(_ view: WebtoonScrollView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: WebtoonCanvas
        weak var scroll: WebtoonScrollView?
        let content = UIView()
        private let end = WebtoonEndView()
        private var layoutID: UUID?
        private var pages: [SourceMangaImage] = []
        private var ratios: [Double] = []
        private var offsets: [CGFloat] = []
        private var cells: [Int: WebtoonPageView] = [:]
        private var tasks: [Int: (UUID, Task<Void, Never>)] = [:]
        private var warmed = Set<Int>()
        private var decodedAhead = Set<Int>()
        private var retrying = Set<Int>()
        private var focus: Int?
        private var direction = 1
        private var openingTask: Task<Void, Never>?
        private var openingURL: String?
        private var openingSettled = false
        private var openingBitmap: MangaBitmap?
        private var continuation = WebtoonChapterContinuation()
        private var intentChapter: String?
        private var failures = Set<Int>()
        private var succeeded = Set<Int>()
        private var generation = UUID()
        private var pending: (Int, Double)?
        private var lastJump: UUID?
        private var layingOut = false
        private var layoutScheduled = false
        private var windowDirty = true
        private var windowRange: ClosedRange<Int>?
        private var lastWidth: CGFloat = 0
        private var lastReport = 0.0
        private var displayLink: CADisplayLink?
        private var motion = WebtoonScrollMotion()
        private weak var holdGesture: UILongPressGestureRecognizer?
        private var holding = false
        init(_ parent: WebtoonCanvas) { self.parent = parent }
        func attach(_ scroll: WebtoonScrollView) {
            self.scroll = scroll; scroll.addSubview(content); content.addSubview(end)
            scroll.onSizeChange = { [weak self] in
                guard let self, let scroll = self.scroll else { return }
                if self.lastWidth > 0 && abs(self.lastWidth - scroll.bounds.width) < 1 {
                    self.windowDirty = true; self.window(); self.report(force: true)
                } else { self.layout(preserving: self.anchor()) }
            }
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.delegate = self; tap.cancelsTouchesInView = false; scroll.addGestureRecognizer(tap)
            let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
            double.numberOfTapsRequired = 2; double.delegate = self; scroll.addGestureRecognizer(double); tap.require(toFail: double)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.35; hold.allowableMovement = 18
            hold.delegate = self; hold.cancelsTouchesInView = false
            scroll.addGestureRecognizer(hold); holdGesture = hold
            tap.require(toFail: hold); double.require(toFail: hold)
            end.action = { [weak self] in self?.parent.onNext() }
        }
        func update(_ value: WebtoonCanvas) {
            let appearanceChanged = parent.preferences.sidePadding != value.preferences.sidePadding || parent.preferences.background != value.preferences.background
            let endedScrub = parent.scrubbing && !value.scrubbing
            let scrollModeChanged = parent.autoScroll != value.autoScroll || parent.preferences.autoScrollSpeed != value.preferences.autoScrollSpeed
            let interactionChanged = parent.scrollingAllowed != value.scrollingAllowed
            let preparedChanged = parent.prepared != value.prepared
            let sourceChanged = parent.version != value.version
            let reset = layoutID != value.layoutID
            let previousAnchor = anchor()
            parent = value
            scroll?.accessibilityValue = value.activeChapterURL
            if interactionChanged && !value.scrollingAllowed { continuation.clearReadingIntent() }
            if reset || sourceChanged {
                endHold()
                stopLoads(); stopOpening(); generation = UUID()
                cells.values.forEach { $0.removeFromSuperview() }; cells.removeAll()
                layoutID = value.layoutID; pages = value.strip.pages; ratios = Array(repeating: 1.7, count: pages.count)
                offsets = []; failures.removeAll(); succeeded.removeAll(); warmed.removeAll(); lastJump = nil
                decodedAhead.removeAll(); retrying.removeAll(); focus = nil; direction = 1
                intentChapter = nil; continuation.reset(chapter: "")
                layoutScheduled = false; windowDirty = true; windowRange = nil
                pending = !reset ? previousAnchor.map { ($0.0, Double($0.1)) } : nil
                if pending == nil {
                    pending = (min(max(0, value.initial?.pageIndex ?? 0), max(0, pages.count - 1)), value.initial?.fraction ?? 0)
                }
                scroll?.setZoomScale(1, animated: false); lastWidth = 0
                layout(preserving: nil)
            } else if pages.count < value.strip.pages.count {
                // A new chapter extends this scroll view without touching the
                // displayed cells, zoom level, offset or current gesture.
                ratios.append(contentsOf: repeatElement(1.7, count: value.strip.pages.count - pages.count))
                let firstNewPage = pages.count
                pages = value.strip.pages
                if let openingBitmap, value.strip.chapter(at: firstNewPage)?.chapter.url == openingURL {
                    ratios[firstNewPage] = openingBitmap.ratio
                }
                layout(preserving: previousAnchor)
            } else if pages.count > value.strip.pages.count {
                let count = value.strip.pages.count
                for index in Array(tasks.keys) where index >= count { tasks.removeValue(forKey: index)?.1.cancel() }
                for index in Array(cells.keys) where index >= count { cells.removeValue(forKey: index)?.removeFromSuperview() }
                pages = value.strip.pages; ratios = Array(ratios.prefix(count))
                failures = failures.filter { $0 < count }; succeeded = succeeded.filter { $0 < count }
                warmed = warmed.filter { $0 < count }; decodedAhead = decodedAhead.filter { $0 < count }
                retrying = retrying.filter { $0 < count }
                if let target = pending, target.0 >= count { pending = nil }
                intentChapter = nil; continuation.reset(chapter: "")
                layout(preserving: previousAnchor.flatMap { $0.0 < count ? $0 : nil })
            } else if appearanceChanged { layout(preserving: anchor()) }
            if let jump = value.jump, jump.id != lastJump, !pages.isEmpty {
                lastJump = jump.id; pending = (min(max(0, jump.page), pages.count - 1), min(1, max(0, jump.fraction)))
                continuation.clearReadingIntent()
                windowDirty = true
                applyPending(); window()
            }
            holdGesture?.isEnabled = value.scrollingAllowed && value.preferences.holdToScroll
            if !value.scrollingAllowed || !value.preferences.holdToScroll { endHold() }
            if !value.preferences.autoLoadNextChapter { stopOpening() }
            if endedScrub || interactionChanged || scrollModeChanged || preparedChanged { windowDirty = true }
            updateMotion()
            window()
            configureFooter()
            if endedScrub || interactionChanged || preparedChanged { report(force: true) }
        }
        private func updateMotion() {
            if parent.scrollingAllowed && (parent.autoScroll || holding) && displayLink == nil {
                motion.reset()
                let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
                let maximum = Float(scroll?.window?.screen.maximumFramesPerSecond ?? 60)
                link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, maximum), maximum: maximum, preferred: maximum)
                link.add(to: .main, forMode: .common); displayLink = link
            } else if !parent.scrollingAllowed || (!parent.autoScroll && !holding) { stopMotion() }
        }
        private func stopMotion() {
            displayLink?.invalidate(); displayLink = nil; motion.reset()
        }
        private func endHold() {
            guard holding else { return }
            holding = false; stopMotion()
            // A sheet, scene change or chapter update can cancel a recognizer
            // during updateUIView. Publish its UI state on the next run loop.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }; self.parent.onHoldChanged(self.holding)
            }
        }
        private func columnWidth(_ scroll: UIScrollView) -> CGFloat {
            min(820, scroll.bounds.width * CGFloat(1 - parent.preferences.sidePadding * 2))
        }
        private func anchor() -> (Int, CGFloat)? {
            guard let scroll, !pages.isEmpty, offsets.count == pages.count + 1 else { return nil }
            let y = max(0, scroll.contentOffset.y / scroll.zoomScale)
            let index = index(at: y)
            return (index, min(1, max(0, (y - offsets[index]) / max(1, offsets[index + 1] - offsets[index]))))
        }
        private func index(at y: CGFloat) -> Int {
            WebtoonReadingPosition.page(at: y, offsets: offsets, pages: pages.indices)
        }
        private func layout(preserving anchor: (Int, CGFloat)?) {
            guard let scroll, scroll.bounds.width > 0, !layingOut else { return }
            layingOut = true
            layoutScheduled = false
            let resized = lastWidth == 0 || abs(lastWidth - scroll.bounds.width) >= 1
            let oldOffset = scroll.contentOffset
            let oldAnchorY = anchor.flatMap { index, fraction -> CGFloat? in
                guard offsets.indices.contains(index + 1) else { return nil }
                return offsets[index] + fraction * (offsets[index + 1] - offsets[index])
            }
            // Image arrivals must not reset zoom or restart scroll momentum.
            // Only a real viewport-width change resets the zoom transform.
            if resized && scroll.zoomScale != 1 { scroll.setZoomScale(1, animated: false) }
            let zoom = scroll.zoomScale
            lastWidth = scroll.bounds.width
            let width = columnWidth(scroll)
            offsets = [0]
            for ratio in ratios { offsets.append(offsets.last! + width * CGFloat(ratio)) }
            let tailStart = parent.strip.chapters.last?.range.lowerBound ?? 0
            let tailHeight = (offsets.last ?? 0) - offsets[tailStart]
            let footerHeight = pages.isEmpty ? 0 : max(180, scroll.bounds.height / zoom - tailHeight + 60)
            let size = CGSize(width: scroll.bounds.width, height: (offsets.last ?? 0) + footerHeight)
            // Set bounds/center rather than frame while UIScrollView owns a
            // nonidentity zoom transform.
            content.bounds.size = size
            content.center = CGPoint(x: size.width * zoom / 2, y: size.height * zoom / 2)
            let scaledSize = CGSize(width: size.width * zoom, height: size.height * zoom)
            if scroll.contentSize != scaledSize { scroll.contentSize = scaledSize }
            let x = (scroll.bounds.width - width) / 2
            for (index, cell) in cells where index < pages.count {
                cell.frame = CGRect(x: x, y: offsets[index], width: width, height: offsets[index + 1] - offsets[index])
            }
            end.frame = CGRect(x: x + 20, y: offsets.last ?? 0, width: max(0, width - 40), height: footerHeight)
            let background: UIColor
            switch parent.preferences.background {
            case .black: background = .black
            case .charcoal: background = UIColor(white: 0.10, alpha: 1)
            case .paper: background = UIColor(red: 0.94, green: 0.92, blue: 0.86, alpha: 1)
            }
            scroll.backgroundColor = background; content.backgroundColor = background
            end.label.textColor = parent.preferences.background == .paper ? .black : .white
            if let (index, fraction) = anchor, let oldAnchorY, index < pages.count, pending == nil, !scroll.isZooming {
                let y = offsets[index] + fraction * (offsets[index + 1] - offsets[index])
                let correction = (y - oldAnchorY) * zoom
                // Most arriving images are below the viewport: their height
                // changes require no offset write at all. Preserve top bounce.
                if resized || abs(correction) > 0.25 {
                    let targetY = resized ? clamp(y * zoom) : oldOffset.y + correction
                    scroll.contentOffset = CGPoint(x: resized ? 0 : oldOffset.x, y: targetY)
                }
            }
            layingOut = false
            windowDirty = true
            applyPending(); window(); report(force: true)
        }
        private func scheduleLayout() {
            guard !layoutScheduled else { return }
            layoutScheduled = true
            let token = generation
            // Coalesce image completions in one run loop into one geometry pass.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token, self.layoutScheduled else { return }
                self.layout(preserving: self.anchor())
            }
        }
        private func clamp(_ y: CGFloat) -> CGFloat {
            guard let scroll else { return 0 }
            return min(max(0, y), max(0, scroll.contentSize.height - scroll.bounds.height))
        }
        private func applyPending() {
            guard let scroll, let (page, fraction) = pending, offsets.count == pages.count + 1, page < pages.count else { return }
            let height = offsets[page + 1] - offsets[page]
            let y = offsets[page] + CGFloat(fraction) * height
            layingOut = true
            scroll.contentOffset = CGPoint(x: 0, y: clamp(y * scroll.zoomScale))
            layingOut = false
            if cells[page]?.hasImage == true { pending = nil; windowDirty = true; report(force: true) }
        }
        private func window() {
            guard let scroll, !layingOut, !pages.isEmpty, offsets.count == pages.count + 1, scroll.bounds.height > 0 else { return }
            let scale = max(1, scroll.zoomScale)
            let top = max(0, scroll.contentOffset.y / scale), viewport = scroll.bounds.height / scale
            let first = index(at: max(0, top - viewport * 0.6))
            let last = index(at: top + viewport * 1.6)
            let range = first...last
            let visible = CGRect(x: 0, y: max(0, top - viewport * 0.4), width: content.bounds.width, height: viewport * 1.8)
            let current = pending?.0 ?? index(at: top)
            let focusChanged = focus != current
            if let focus, focusChanged { direction = current > focus ? 1 : -1 }
            focus = current
            if !windowDirty && !focusChanged && windowRange == range {
                updateTiles(in: visible)
                return
            }
            windowDirty = false; windowRange = range
            let distance = WebtoonReadAhead.distance(viewport: viewport, speed: parent.autoScroll || holding ? parent.preferences.autoScrollSpeed : 0)
            let ahead: ClosedRange<Int>
            if direction > 0 {
                ahead = first...min(pages.count - 1, max(current + WebtoonReadAhead.pages, index(at: top + distance)))
            } else {
                ahead = max(0, min(current - WebtoonReadAhead.pages, index(at: top - distance)))...last
            }
            let keepCells = index(at: top - viewport * 1.2)...index(at: top + viewport * 2.2)
            for index in Array(cells.keys) where !keepCells.contains(index) && index != pending?.0 {
                cells.removeValue(forKey: index)?.removeFromSuperview()
            }
            let keepLoads = max(0, ahead.lowerBound - 3)...min(pages.count - 1, ahead.upperBound + 3)
            for index in Array(tasks.keys) where !keepLoads.contains(index) && index != pending?.0 {
                tasks.removeValue(forKey: index)?.1.cancel()
            }
            var needed = Set(range)
            if let pending { needed.insert(pending.0) }
            let width = columnWidth(scroll), x = (scroll.bounds.width - width) / 2
            let nearest = needed.sorted { lhs, rhs in
                let left = abs(lhs - current), right = abs(rhs - current)
                return left == right ? (lhs - rhs) * direction > 0 : left < right
            }
            for index in nearest {
                if cells[index] == nil {
                    let segment = parent.strip.chapter(at: index)
                    let number = segment?.localPage(index) ?? index
                    let cell = WebtoonPageView(number: number + 1)
                    cell.frame = CGRect(x: x, y: offsets[index], width: width, height: offsets[index + 1] - offsets[index])
                    cell.retry = { [weak self] in self?.retry(index) }
                    content.insertSubview(cell, belowSubview: end); cells[index] = cell
                    if number == 0, segment?.chapter.url == openingURL, let openingBitmap {
                        cell.show(openingBitmap); succeeded.insert(index); self.openingBitmap = nil
                    } else if failures.contains(index) { cell.failed() }
                }
                if cells[index]?.hasImage == false, !failures.contains(index), tasks[index] == nil,
                   tasks.count < WebtoonReadAhead.concurrentLoads, !parent.scrubbing || index == current {
                    load(index, mode: .visible, refresh: retrying.remove(index) != nil)
                }
            }
            updateTiles(in: visible)
            guard parent.scrollingAllowed, !parent.scrubbing, cells[current]?.hasImage == true else { return }
            prepareOpening(scroll: scroll)
            guard ahead.contains(current) else { return }
            for index in stride(from: current, through: direction > 0 ? ahead.upperBound : ahead.lowerBound, by: direction) {
                guard tasks.count < WebtoonReadAhead.concurrentLoads else { break }
                guard !needed.contains(index), tasks[index] == nil, !failures.contains(index) else { continue }
                let decode = abs(index - current) <= 3
                if decode ? !decodedAhead.contains(index) : !warmed.contains(index) {
                    load(index, mode: decode ? .decoded : .bytes)
                }
            }
        }
        private func prepareOpening(scroll: UIScrollView) {
            guard parent.preferences.autoLoadNextChapter, let next = parent.prepared, let first = next.pages.first else { return }
            guard openingURL != next.chapter.url else { return }
            stopOpening()
            openingURL = next.chapter.url
            let key = MangaImageKey(source: parent.source.id, version: parent.version, page: first)
            let width = imageWidth(scroll), loader = parent.loader, chapterURL = next.chapter.url
            openingTask = Task(priority: .utility) { [weak self] in
                let bitmap = try? await MangaImagePipeline.shared.image(key: key, width: width) {
                    try await MangaRuntime.$attended.withValue(false) { try await loader(first) }
                }
                guard let self, !Task.isCancelled, self.openingURL == chapterURL else { return }
                self.openingTask = nil; self.openingSettled = true
                // Once appended, a visible request shares the same pipeline
                // flight and will receive the bitmap itself.
                if self.parent.strip.chapter(url: chapterURL) == nil { self.openingBitmap = bitmap }
                self.configureFooter()
                self.report(force: true)
            }
        }
        private func stopOpening() {
            openingTask?.cancel(); openingTask = nil
            openingURL = nil; openingSettled = false; openingBitmap = nil
        }
        private func configureFooter() {
            end.configure(hasNext: parent.hasNext, automatic: parent.preferences.autoLoadNextChapter,
                          loading: parent.preparingNext || (parent.prepared != nil && !openingSettled),
                          error: parent.nextError, needsVerification: parent.nextNeedsVerification)
        }
        private func updateTiles(in visible: CGRect) {
            for cell in cells.values {
                cell.updateVisibleTiles(in: visible.offsetBy(dx: -cell.frame.minX, dy: -cell.frame.minY))
            }
        }
        private func imageWidth(_ scroll: UIScrollView) -> Int {
            Int(columnWidth(scroll) * min(3, scroll.window?.screen.scale ?? UIScreen.main.scale))
        }
        private enum PageLoad: Equatable { case visible, decoded, bytes }
        private func load(_ index: Int, mode: PageLoad, refresh: Bool = false) {
            guard let scroll, pages.indices.contains(index) else { return }
            let token = generation, flight = UUID(), page = pages[index], loader = parent.loader
            let key = MangaImageKey(source: parent.source.id, version: parent.version, page: page)
            let width = imageWidth(scroll)
            if mode == .visible { cells[index]?.loading() }
            let task = Task(priority: mode == .visible ? .userInitiated : .utility) { [weak self] in
                do {
                    let bitmap: MangaBitmap?
                    switch mode {
                    case .visible:
                        bitmap = try await MangaImagePipeline.shared.image(key: key, width: width, refresh: refresh) { try await loader(page) }
                    case .decoded:
                        bitmap = try await MangaImagePipeline.shared.image(key: key, width: width) {
                            try await MangaRuntime.$attended.withValue(false) { try await loader(page) }
                        }
                    case .bytes:
                        try await MangaImagePipeline.shared.prefetchBytes(for: key) {
                            try await MangaRuntime.$attended.withValue(false) { try await loader(page) }
                        }
                        bitmap = nil
                    }
                    guard let self, self.generation == token, self.tasks[index]?.0 == flight else { return }
                    self.tasks.removeValue(forKey: index)
                    self.warmed.insert(index)
                    if let bitmap {
                        self.decodedAhead.insert(index)
                        let changedSize = abs(self.ratios[index] - bitmap.ratio) > 0.0001
                        self.ratios[index] = bitmap.ratio; self.failures.remove(index); self.succeeded.insert(index)
                        self.cells[index]?.show(bitmap)
                        if changedSize { self.scheduleLayout() }
                    }
                    if !self.layoutScheduled { self.applyPending() }
                    self.windowDirty = true; self.window(); self.report(force: true)
                } catch {
                    guard let self, self.generation == token, self.tasks[index]?.0 == flight else { return }
                    self.tasks.removeValue(forKey: index)
                    self.warmed.insert(index)
                    if mode == .visible {
                        self.failures.insert(index); self.cells[index]?.failed()
                    } else if mode == .decoded { self.decodedAhead.insert(index) }
                    self.windowDirty = true; self.window(); self.report(force: true)
                }
            }
            tasks[index] = (flight, task)
        }
        private func retry(_ index: Int) {
            failures.remove(index); retrying.insert(index)
            self.cells[index]?.loading(); windowDirty = true; window()
        }
        private func recordReadingMotion() {
            guard let scroll, !pages.isEmpty, offsets.count == pages.count + 1,
                  let segment = parent.strip.chapter(at: index(at: max(0, scroll.contentOffset.y / scroll.zoomScale))) else { return }
            useContinuation(for: segment.chapter.url)
            continuation.didScroll()
        }
        private func useContinuation(for chapter: String) {
            guard intentChapter != chapter else { return }
            intentChapter = chapter
            continuation.reset(chapter: chapter)
        }
        private func report(force: Bool = false) {
            guard let scroll, !layingOut, !layoutScheduled, !pages.isEmpty, offsets.count == pages.count + 1 else { return }
            let now = CACurrentMediaTime()
            guard force || now - lastReport > 0.20 else { return }; lastReport = now
            let page = index(at: max(0, scroll.contentOffset.y / scroll.zoomScale))
            guard cells[page]?.hasImage == true, pending == nil, let segment = parent.strip.chapter(at: page) else { return }
            let token = generation
            DispatchQueue.main.async { [weak self] in
                guard let self, let scroll = self.scroll, self.generation == token, self.pending == nil,
                      self.parent.strip.chapter(at: page)?.chapter.url == segment.chapter.url else { return }
                let zoom = scroll.zoomScale
                let top = max(0, scroll.contentOffset.y / zoom), viewport = scroll.bounds.height / zoom
                guard self.index(at: top) == page else { return }
                self.useContinuation(for: segment.chapter.url)
                let bottom = top + viewport, chapterEnd = self.offsets[segment.range.upperBound]
                let isTail = segment.range.upperBound == self.pages.count
                let maxTop = isTail ? scroll.contentSize.height / zoom - viewport : chapterEnd + 180 - viewport
                let display = WebtoonReadingPosition.displayPage(top: top, viewport: viewport,
                    maxScrollY: max(0, maxTop - self.offsets[segment.range.lowerBound]), offsets: self.offsets, pages: segment.range)
                let fraction = min(1, max(0, (top - self.offsets[page]) / max(1, self.offsets[page + 1] - self.offsets[page])))
                let closeToEnd = bottom >= chapterEnd - 2
                let firstVisible = self.index(at: top - 0.5), lastVisible = self.index(at: max(top, bottom - 1))
                let ready = closeToEnd && WebtoonChapterContinuation.readingTailReady(from: page,
                    chapter: segment.range, visible: firstVisible...lastVisible, loaded: self.succeeded, failures: self.failures)
                let completesHere = isTail && (!self.parent.preferences.autoLoadNextChapter || !self.parent.hasNext)
                let complete = completesHere && ready && self.continuation.hasReadingIntent && self.parent.scrollingAllowed && zoom <= 1.01
                self.parent.onPosition(segment, segment.localPage(page), segment.localPage(display), Double(fraction), complete)
                let atEnd = bottom >= min(chapterEnd + 60, scroll.contentSize.height / zoom) - 1
                let prepared = self.parent.prepared != nil
                if self.continuation.claim(chapter: segment.chapter.url, enabled: self.parent.preferences.autoLoadNextChapter,
                    hasNext: isTail && self.parent.hasNext && prepared, atEnd: atEnd, readingTailReady: ready,
                    allowed: self.parent.scrollingAllowed, zoomed: zoom > 1.01) {
                    self.parent.onChapterEnd(segment.chapter.url)
                }
            }
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !layingOut else { return }
            if pending == nil, parent.scrollingAllowed, !scrollView.isZooming,
               scrollView.isDragging || scrollView.isDecelerating || parent.autoScroll || holding {
                recordReadingMotion()
            }
            window(); report()
        }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { guard !layingOut else { return }; window(); report(force: true) }
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { pending = nil; endHold(); stopMotion(); parent.onDrag() }
        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { continuation.clearReadingIntent(); endHold(); stopMotion(); parent.onDrag() }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { report(force: true) } }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { report(force: true) }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view { if current is UIControl { return false }; view = current.superview }
            return true
        }
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            if recognizer === holdGesture {
                return parent.scrollingAllowed && parent.preferences.holdToScroll && !UIAccessibility.isVoiceOverRunning && scroll?.isDragging == false && scroll?.isZooming == false
            }
            return true
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            (recognizer === holdGesture && other === scroll?.panGestureRecognizer) || (other === holdGesture && recognizer === scroll?.panGestureRecognizer)
        }
        @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                guard parent.scrollingAllowed, parent.preferences.holdToScroll, let scroll, !scroll.isDragging, !scroll.isZooming else { return }
                scroll.setContentOffset(scroll.contentOffset, animated: false)
                pending = nil; holding = true; windowDirty = true
                parent.onHoldChanged(true); updateMotion(); window()
            case .ended, .cancelled, .failed:
                endHold()
            default: break
            }
        }
        @objc private func tapped() { parent.onTap() }
        @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
            guard let scroll else { return }
            if scroll.zoomScale > 1 { scroll.setZoomScale(1, animated: true) }
            else {
                let point = recognizer.location(in: content), scale: CGFloat = 2
                scroll.zoom(to: CGRect(x: point.x - scroll.bounds.width / scale / 2, y: point.y - scroll.bounds.height / scale / 2,
                    width: scroll.bounds.width / scale, height: scroll.bounds.height / scale), animated: true)
            }
        }
        @objc private func tick(_ link: CADisplayLink) {
            guard let scroll, parent.scrollingAllowed, parent.autoScroll || holding, !scroll.isDragging, !scroll.isDecelerating, !scroll.isZooming else { motion.reset(); return }
            guard !pages.isEmpty else { return }
            let page = index(at: max(0, scroll.contentOffset.y / scroll.zoomScale))
            guard cells[page]?.hasImage == true else {
                motion.reset()
                if failures.contains(page) { endHold(); stopMotion(); parent.onAutoStop() }
                return
            }
            let maximum = max(0, scroll.contentSize.height - scroll.bounds.height)
            // UIScrollView rounds offsets to physical pixels. Accumulate the
            // fractional target instead of losing small steps at slow speeds
            // or high refresh rates. Resync after an external layout/position change.
            let next = motion.next(timestamp: link.timestamp, offset: Double(scroll.contentOffset.y),
                speed: parent.preferences.autoScrollSpeed, maximum: Double(maximum))
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: CGFloat(next)), animated: false)
            if next >= Double(maximum) - 0.5 {
                report()
                let waitingForNext = parent.preferences.autoLoadNextChapter && parent.hasNext && parent.nextError == nil
                    && continuation.hasReadingIntent && scroll.zoomScale <= 1.01
                if waitingForNext { motion.reset() }
                else { endHold(); stopMotion(); parent.onAutoStop(); report(force: true) }
            }
        }
        private func stopLoads() { tasks.values.forEach { $0.1.cancel() }; tasks.removeAll() }
        func stop() {
            generation = UUID(); layoutScheduled = false; windowRange = nil
            endHold(); stopMotion(); stopLoads(); stopOpening()
            cells.values.forEach { $0.removeFromSuperview() }; cells.removeAll()
            scroll?.delegate = nil; scroll?.onSizeChange = nil
        }
    }
}

final class WebtoonScrollView: UIScrollView {
    var onSizeChange: (() -> Void)?
    private var previous = CGSize.zero
    override func layoutSubviews() {
        super.layoutSubviews()
        if previous != bounds.size { previous = bounds.size; onSizeChange?() }
    }
}

private final class WebtoonPageView: UIView {
    private let number: Int
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let message = UILabel()
    private let button = UIButton(type: .system)
    private var bitmap: MangaBitmap?
    /// Animated pages play in one view while any part is on screen.
    private var animated: MangaAnimationView?
    private var tiles: [Int: UIImageView] = [:]
    private var reusableTiles: [UIImageView] = []
    private var tileRange: ClosedRange<Int>?
    private var tileWidth: CGFloat = 0
    private var visibleRect = CGRect.null
    var retry: (() -> Void)?
    private(set) var hasImage = false
    init(number: Int) {
        self.number = number; super.init(frame: .zero)
        clipsToBounds = true
        accessibilityIdentifier = "webtoon-page-\(number - 1)"
        spinner.color = .lightGray; addSubview(spinner)
        message.text = "This page could not load."; message.textColor = .lightGray; message.textAlignment = .center; message.font = .systemFont(ofSize: 14)
        addSubview(message)
        button.setTitle("Retry page \(number)", for: .normal); button.tintColor = UIColor(red: 0.69, green: 0.77, blue: 1, alpha: 1)
        button.accessibilityIdentifier = "webtoon-retry-\(number - 1)"
        button.addTarget(self, action: #selector(retryTapped), for: .touchUpInside); addSubview(button)
        loading()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    func loading() { message.isHidden = true; button.isHidden = true; spinner.startAnimating(); setNeedsLayout() }
    func failed() { spinner.stopAnimating(); message.isHidden = false; button.isHidden = false; setNeedsLayout() }
    func show(_ bitmap: MangaBitmap) {
        recycleTiles(except: nil)
        removeAnimation()
        self.bitmap = bitmap; tileRange = nil
        spinner.stopAnimating(); message.isHidden = true; button.isHidden = true
        hasImage = true
        updateVisibleTiles(in: visibleRect)
        setNeedsLayout()
    }
    func updateVisibleTiles(in rect: CGRect) {
        visibleRect = rect
        guard let bitmap, bounds.width > 0, !bitmap.tiles.isEmpty else { return }
        let visible = bounds.intersection(rect)
        guard !visible.isNull, !visible.isEmpty else {
            if !tiles.isEmpty { recycleTiles(except: nil) }
            tileRange = nil
            removeAnimation()
            return
        }
        if let animation = bitmap.animation, MangaAnimation.enabled {
            if !tiles.isEmpty { recycleTiles(except: nil) }
            tileRange = nil
            let view: MangaAnimationView
            if let animated { view = animated } else {
                view = MangaAnimationView()
                view.gravity = .resize
                view.isAccessibilityElement = true
                view.accessibilityLabel = "Page \(number)"
                view.accessibilityIdentifier = "webtoon-page-image-\(number - 1)"
                addSubview(view); animated = view
                view.show(bitmap.image, animation: animation)
            }
            view.frame = bounds
            return
        }
        removeAnimation()
        let scale = bounds.width / CGFloat(bitmap.image.width)
        let tileHeight = 2048 * scale
        let first = max(0, min(bitmap.tiles.count - 1, Int(floor(visible.minY / tileHeight))))
        let last = max(first, min(bitmap.tiles.count - 1, Int(floor(visible.maxY / tileHeight))))
        let range = first...last
        guard tileRange != range || tileWidth != bounds.width else { return }
        tileRange = range; tileWidth = bounds.width
        recycleTiles(except: range)
        for index in range {
            let view: UIImageView
            if let existing = tiles[index] { view = existing }
            else {
                view = reusableTiles.popLast() ?? UIImageView()
                view.image = UIImage(cgImage: bitmap.tiles[index])
                view.contentMode = .scaleToFill; view.isAccessibilityElement = true
                view.accessibilityLabel = "Page \(number)"
                view.accessibilityIdentifier = index == 0 ? "webtoon-page-image-\(number - 1)" : nil
                addSubview(view); tiles[index] = view
            }
            view.frame = CGRect(x: 0, y: CGFloat(index * 2048) * scale,
                                width: bounds.width, height: CGFloat(bitmap.tiles[index].height) * scale)
        }
    }
    private func removeAnimation() {
        animated?.stop(); animated?.removeFromSuperview(); animated = nil
    }
    private func recycleTiles(except range: ClosedRange<Int>?) {
        for index in Array(tiles.keys) where range?.contains(index) != true {
            guard let view = tiles.removeValue(forKey: index) else { continue }
            view.removeFromSuperview(); view.image = nil
            if reusableTiles.count < 4 { reusableTiles.append(view) }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        updateVisibleTiles(in: visibleRect)
        let center = min(max(90, bounds.height / 2), 300)
        spinner.center = CGPoint(x: bounds.midX, y: center)
        message.frame = CGRect(x: 12, y: center - 25, width: max(0, bounds.width - 24), height: 25)
        button.frame = CGRect(x: 20, y: center + 8, width: max(0, bounds.width - 40), height: 44)
    }
    @objc private func retryTapped() { retry?() }
}

private final class WebtoonEndView: UIView {
    let label = UILabel()
    private let subtitle = UILabel()
    private let button = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    var action: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center; label.font = .systemFont(ofSize: 17, weight: .semibold)
        subtitle.textAlignment = .center; subtitle.font = .systemFont(ofSize: 13); subtitle.textColor = .gray; subtitle.numberOfLines = 2
        button.backgroundColor = UIColor(red: 0.69, green: 0.77, blue: 1, alpha: 1); button.setTitleColor(.black, for: .normal)
        button.layer.cornerRadius = 22; button.accessibilityIdentifier = "webtoon-next-retry"
        button.addTarget(self, action: #selector(tapped), for: .touchUpInside)
        [label, subtitle, button, spinner].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    func configure(hasNext: Bool, automatic: Bool, loading: Bool, error: String?, needsVerification: Bool) {
        label.text = error != nil && automatic ? "Couldn’t load the next chapter" : "End of chapter"
        subtitle.text = automatic ? error : nil
        button.isHidden = automatic && hasNext && error == nil
        button.setTitle(automatic && error != nil ? (needsVerification ? "Verify on website" : "Retry")
                        : hasNext ? "Next chapter" : "Back to chapters", for: .normal)
        if automatic && hasNext && loading { spinner.startAnimating() } else { spinner.stopAnimating() }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: 0, y: 5, width: bounds.width, height: 27)
        subtitle.frame = CGRect(x: 0, y: 33, width: bounds.width, height: 30)
        spinner.center = CGPoint(x: bounds.midX, y: 51)
        button.frame = CGRect(x: max(0, (bounds.width - 280) / 2), y: 68, width: min(280, bounds.width), height: 44)
    }
    @objc private func tapped() { action?() }
}
