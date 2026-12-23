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
    /// The reader's controls are up: auto-scroll stays on and waits.
    var autoScrollWaits = false
    let scrollingAllowed: Bool
    let preloadingAllowed: Bool
    let hasNext: Bool
    let nextLoad: WebtoonNextChapterLoad
    var nextOpening: SourceMangaImage? = nil
    let loader: @Sendable (SourceMangaImage) async throws -> Data
    let onPosition: (WebtoonPageStrip.Chapter, Int, Double, Int, Bool, WebtoonPageStrip.Chapter?) -> Void
    let onApproachTail: (String) -> Void
    var onAdvance: (String) -> Bool = { _ in false }
    let onTap: () -> Void
    let onDrag: () -> Void
    let onHoldChanged: (Bool) -> Void
    /// The speed while a hold is on, and once more, `settled`, when it was changed.
    var onHoldSpeed: (_ speed: Double, _ settled: Bool) -> Void = { _, _ in }
    let onAutoStop: () -> Void
    let onRetryNext: () -> Void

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
        private var heights: [CGFloat] = []
        private var cells: [Int: WebtoonPageView] = [:]
        private var chapterBreaks: [Int: WebtoonChapterBreakView] = [:]
        private var chapterStarts = Set<Int>()
        private var breakHeight: CGFloat = 0
        private var tasks: [Int: (UUID, Task<Void, Never>)] = [:]
        private var openingTask: Task<Void, Never>?
        private var openingPage: SourceMangaImage?
        private var openingIndex: Int?
        private var openingBitmap: MangaBitmap?
        private var warmed = Set<Int>()
        private var cancelledOnce = Set<Int>()
        private var prefetchFocus: Int?
        private var direction = 1
        private var displayedPage: Int?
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
        private var pace = WebtoonScrollPace()
        private let touches = ReaderTouchObserver(target: nil, action: nil)
        private var cover = (checked: 0.0, shown: false)
        private var holdSpeed: WebtoonHoldSpeed?
        private let haptics = UISelectionFeedbackGenerator()
        private var continuation = WebtoonChapterContinuation()
        private var continuationChapter: String?
        private var awaitingCompletion = Set<String>()
        private var requestedTail: String?
        private weak var holdGesture: UILongPressGestureRecognizer?
        private var holding = false
        init(_ parent: WebtoonCanvas) { self.parent = parent }
        func attach(_ scroll: WebtoonScrollView) {
            self.scroll = scroll; scroll.addSubview(content); content.addSubview(end)
            scroll.onSizeChange = { [weak self] in
                guard let self else { return }
                self.layout(preserving: self.anchor())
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
            touches.delegate = self
            touches.changed = { [weak self] _ in self?.touchesChanged() }
            touches.isCoasting = { [weak self] in self?.scroll?.isDecelerating == true || self?.scroll?.isZoomBouncing == true }
            scroll.onWindowChange = { [weak self] in self?.observeTouches() }
            end.action = { [weak self] in self?.parent.onRetryNext() }
        }
        func update(_ value: WebtoonCanvas) {
            let appearanceChanged = parent.preferences.sidePadding != value.preferences.sidePadding || parent.preferences.background != value.preferences.background
            let preloadingChanged = parent.preloadingAllowed != value.preloadingAllowed
            let continuationChanged = parent.nextOpening != value.nextOpening || parent.nextLoad != value.nextLoad
                || parent.preferences.autoLoadNextChapter != value.preferences.autoLoadNextChapter
            let speedChanged = parent.autoScroll != value.autoScroll || parent.preferences.autoScrollSpeed != value.preferences.autoScrollSpeed
                || parent.preferences.holdScrollSpeed != value.preferences.holdScrollSpeed
            let breakSizeChanged = scroll.map { breakHeight != WebtoonChapterBreakView.height(for: $0.traitCollection) } ?? false
            let sourceChanged = parent.version != value.version
            let reset = layoutID != value.layoutID
            let previousAnchor = anchor()
            parent = value
            scroll?.accessibilityValue = value.activeChapterURL
            end.configure(hasNext: value.hasNext, automatic: value.preferences.autoLoadNextChapter, load: value.nextLoad)
            if reset || sourceChanged {
                endHold()
                stopLoads(); generation = UUID()
                cells.values.forEach { $0.removeFromSuperview() }; cells.removeAll()
                chapterBreaks.values.forEach { $0.removeFromSuperview() }; chapterBreaks.removeAll()
                layoutID = value.layoutID; pages = value.strip.pages; ratios = Array(repeating: 1.7, count: pages.count)
                offsets = []; heights = []; failures.removeAll(); succeeded.removeAll(); warmed.removeAll(); cancelledOnce.removeAll()
                if reset { lastJump = nil }
                prefetchFocus = nil; direction = 1; displayedPage = nil
                continuationChapter = value.activeChapterURL
                continuation.reset(chapter: value.activeChapterURL)
                awaitingCompletion.removeAll(); requestedTail = nil
                layoutScheduled = false; windowDirty = true; windowRange = nil
                pending = !reset ? previousAnchor.map { ($0.page, Double($0.fraction)) } : nil
                if pending == nil {
                    pending = (min(max(0, value.initial?.pageIndex ?? 0), max(0, pages.count - 1)), value.initial?.fraction ?? 0)
                }
                scroll?.setZoomScale(1, animated: false); lastWidth = 0
                layout(preserving: nil)
            } else if pages.count < value.strip.pages.count {
                // A new chapter extends this scroll view without touching the
                // displayed cells, zoom level, offset or current gesture.
                ratios.append(contentsOf: repeatElement(1.7, count: value.strip.pages.count - pages.count))
                pages = value.strip.pages
                layout(preserving: previousAnchor)
            } else if pages.count > value.strip.pages.count {
                let count = value.strip.pages.count
                for index in Array(tasks.keys) where index >= count { tasks.removeValue(forKey: index)?.1.cancel() }
                for index in Array(cells.keys) where index >= count { cells.removeValue(forKey: index)?.removeFromSuperview() }
                pages = value.strip.pages
                ratios.removeSubrange(count...)
                succeeded = succeeded.filter { $0 < count }
                failures = failures.filter { $0 < count }
                warmed = warmed.filter { $0 < count }
                cancelledOnce = cancelledOnce.filter { $0 < count }
                awaitingCompletion.remove(value.activeChapterURL)
                continuation.reset(chapter: value.activeChapterURL)
                layout(preserving: previousAnchor)
            } else if appearanceChanged || breakSizeChanged { layout(preserving: anchor()) }
            if let jump = value.jump, jump.id != lastJump, !pages.isEmpty {
                // Stop any deceleration from the previous pan before jumping.
                if let scroll, scroll.isDecelerating { scroll.setContentOffset(scroll.contentOffset, animated: false) }
                lastJump = jump.id; pending = (min(max(0, jump.page), pages.count - 1), min(1, max(0, jump.fraction)))
                continuation.clearReadingIntent()
                windowDirty = true
                applyPending(); window()
            }
            // While auto-scrolling, a held finger pauses instead.
            let holds = value.scrollingAllowed && value.preferences.holdToScroll && !value.autoScroll
            if holdGesture?.isEnabled != holds { holdGesture?.isEnabled = holds }
            if !holds { endHold() }
            if !value.preloadingAllowed {
                requestedTail = nil
                continuation.clearReadingIntent()
                warmed.removeAll()
            }
            if preloadingChanged || continuationChanged || speedChanged { windowDirty = true }
            warmOpening()
            updateMotion()
            window()
            if continuationChanged || (preloadingChanged && value.preloadingAllowed) {
                requestedTail = nil
                report(force: true)
            }
        }
        private func updateMotion() {
            if parent.scrollingAllowed && (parent.autoScroll || holding) && displayLink == nil {
                // A failed jump must not keep pinning the viewport after
                // the user starts scrolling again.
                if let pending, failures.contains(pending.0) { cancelPendingJump() }
                rest()
                let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
                let maximum = Float(scroll?.window?.screen.maximumFramesPerSecond ?? 60)
                link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, maximum), maximum: maximum, preferred: maximum)
                link.add(to: .main, forMode: .common); displayLink = link
            } else if !parent.scrollingAllowed || (!parent.autoScroll && !holding) { stopMotion() }
        }
        private func stopMotion() {
            displayLink?.invalidate(); displayLink = nil; rest()
        }
        /// The next movement starts from standing still, where the page is now.
        private func rest() { motion.reset(); pace.reset() }
        /// Auto-scroll waits, without being turned off, while a finger is on the
        /// page, the controls or a menu are open, or the page moves by itself.
        private var suspended: Bool {
            guard let scroll else { return true }
            if scroll.isDragging || scroll.isDecelerating || scroll.isZooming || scroll.isZoomBouncing { return true }
            return !holding && (parent.autoScrollWaits || touches.isDown || covered)
        }
        /// Whether a menu or another popup is over the page. SwiftUI doesn't say
        /// reliably when a menu closes, so this looks at what a tap would reach,
        /// a few times a second. Anything unclear counts as not covered.
        private var covered: Bool {
            let now = CACurrentMediaTime()
            guard now - cover.checked > 0.1 else { return cover.shown }
            cover = (now, false)
            guard let scroll, let window = scroll.window, let root = readerView else { return false }
            let middle = scroll.convert(CGPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: window)
            if let hit = window.hitTest(middle, with: nil), !hit.isDescendant(of: root), !root.isDescendant(of: hit) { cover.shown = true }
            return cover.shown
        }
        /// The view of the screen this page is on, controls included.
        private var readerView: UIView? {
            var responder: UIResponder? = scroll
            while let current = responder, !(current is UIViewController) { responder = current.next }
            return (responder as? UIViewController)?.view
        }
        private var scrollSpeed: Double { holding ? holdSpeed?.speed ?? parent.preferences.holdScrollSpeed : parent.preferences.autoScrollSpeed }
        private func touchesChanged() {
            rest()
        }
        /// Watches the whole reader, so using its controls pauses too.
        private func observeTouches() {
            touches.view?.removeGestureRecognizer(touches)
            guard let scroll, scroll.window != nil else { return }
            (readerView ?? scroll).addGestureRecognizer(touches)
        }
        private func endHold() {
            guard holding else { return }
            let settled = holdSpeed.flatMap { $0.changed ? WebtoonScrollSpeed.rounded($0.speed) : nil }
            holding = false; holdSpeed = nil; stopMotion()
            scroll?.panGestureRecognizer.isEnabled = true
            // A sheet, scene change or chapter update can cancel a recognizer
            // during updateUIView. Publish its UI state on the next run loop.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let settled { self.parent.onHoldSpeed(settled, true) }
                self.parent.onHoldChanged(self.holding)
            }
        }
        private func columnWidth(_ scroll: UIScrollView) -> CGFloat {
            min(820, scroll.bounds.width * CGFloat(1 - parent.preferences.sidePadding * 2))
        }
        private struct Anchor {
            let page: Int
            let fraction: CGFloat
            let pastImage: CGFloat

            func offset(tops: [CGFloat], heights: [CGFloat]) -> CGFloat {
                tops[page] + fraction * heights[page] + pastImage
            }
        }
        private func anchor() -> Anchor? {
            guard let scroll, !pages.isEmpty, offsets.count == pages.count + 1 else { return nil }
            let y = max(0, scroll.contentOffset.y / scroll.zoomScale)
            let index = index(at: y)
            let relative = max(0, y - offsets[index])
            return Anchor(page: index, fraction: min(1, relative / max(1, heights[index])), pastImage: max(0, relative - heights[index]))
        }
        private func index(at y: CGFloat) -> Int {
            // UIScrollView rounds offsets to physical pixels. A jump can land
            // just before an image boundary; keep its displayed page correct.
            let aligned = y + 0.5
            var low = 0, high = max(0, pages.count - 1)
            while low < high {
                let mid = (low + high + 1) / 2
                if offsets[mid] <= aligned { low = mid } else { high = mid - 1 }
            }
            return low
        }
        private func layout(preserving anchor: Anchor?) {
            guard let scroll, scroll.bounds.width > 0, !layingOut else { return }
            layingOut = true
            layoutScheduled = false
            let resized = lastWidth == 0 || abs(lastWidth - scroll.bounds.width) >= 1
            let oldOffset = scroll.contentOffset
            let oldAnchorY = anchor.map { $0.offset(tops: offsets, heights: heights) }
            // Image arrivals must not reset zoom or restart scroll momentum.
            // Only a real viewport-width change resets the zoom transform.
            if resized && scroll.zoomScale != 1 { scroll.setZoomScale(1, animated: false) }
            let zoom = scroll.zoomScale
            lastWidth = scroll.bounds.width
            let width = columnWidth(scroll)
            breakHeight = WebtoonChapterBreakView.height(for: scroll.traitCollection)
            chapterStarts = Set(parent.strip.chapters.dropFirst().map(\.range.lowerBound))
            heights = ratios.map { width * CGFloat($0) }
            offsets = []
            var endOfImage: CGFloat = 0
            for (index, height) in heights.enumerated() {
                if chapterStarts.contains(index) { endOfImage += breakHeight }
                offsets.append(endOfImage)
                endOfImage += height
            }
            offsets.append(endOfImage)
            let tailStart = parent.strip.chapters.last?.range.lowerBound ?? 0
            let tailHeight = (offsets.last ?? 0) - offsets[tailStart]
            let footerHeight = pages.isEmpty ? 0 : max(120, scroll.bounds.height / zoom - tailHeight + 60)
            let size = CGSize(width: scroll.bounds.width, height: (offsets.last ?? 0) + footerHeight)
            // Set bounds/center rather than frame while UIScrollView owns a
            // nonidentity zoom transform.
            content.bounds.size = size
            content.center = CGPoint(x: size.width * zoom / 2, y: size.height * zoom / 2)
            let scaledSize = CGSize(width: size.width * zoom, height: size.height * zoom)
            if scroll.contentSize != scaledSize { scroll.contentSize = scaledSize }
            let x = (scroll.bounds.width - width) / 2
            for (index, cell) in cells where index < pages.count {
                cell.frame = CGRect(x: x, y: offsets[index], width: width, height: heights[index])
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
            if let anchor, let oldAnchorY, anchor.page < pages.count, pending == nil, !scroll.isZooming {
                let y = anchor.offset(tops: offsets, heights: heights)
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
            let y = offsets[page] + CGFloat(fraction) * heights[page]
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
            let last = index(at: min(offsets.last!, top + viewport * 1.6))
            let range = first...last
            let visible = CGRect(x: 0, y: max(0, top - viewport * 0.4), width: content.bounds.width, height: viewport * 1.8)
            let current = index(at: top)
            let priority = pending?.0 ?? current
            let focusChanged = prefetchFocus != priority
            if let previous = prefetchFocus, focusChanged { direction = priority > previous ? 1 : -1 }
            prefetchFocus = priority
            // Per-frame scrolling only updates the small visible tile window.
            if !windowDirty && !focusChanged && windowRange == range {
                updateTiles(in: visible)
                return
            }
            windowDirty = false; windowRange = range
            var needed = Set(range)
            if let pending { needed.insert(pending.0) }
            let retained = index(at: max(0, top - viewport * 1.2))...index(at: min(offsets.last!, top + viewport * 2.2))
            for index in Array(cells.keys) where !retained.contains(index) && index != pending?.0 {
                cells.removeValue(forKey: index)?.removeFromSuperview()
            }
            let speed = parent.autoScroll || holding ? scrollSpeed / Double(scale) : 0
            let distance = WebtoonReadAhead.distance(viewport: viewport, speed: speed)
            let ahead = min(pages.count - 1, max(priority + WebtoonReadAhead.pages, index(at: top + viewport + distance)))
            let behind = max(0, min(priority - WebtoonReadAhead.pages, index(at: top - distance)))
            let warmRange = direction > 0 || speed > 0
                ? max(0, first - 2)...ahead : behind...min(pages.count - 1, last + 2)
            for index in Array(tasks.keys) where !needed.contains(index) &&
                (index < warmRange.lowerBound - 4 || index > warmRange.upperBound + 4) {
                tasks.removeValue(forKey: index)?.1.cancel()
            }
            if tasks[priority] == nil, !failures.contains(priority), cells[priority]?.hasImage != true,
               tasks.count >= WebtoonReadAhead.concurrentLoads,
               let furthest = tasks.keys.max(by: { abs($0 - priority) < abs($1 - priority) }) {
                tasks.removeValue(forKey: furthest)?.1.cancel()
            }
            let width = columnWidth(scroll)
            let x = (scroll.bounds.width - width) / 2
            updateChapterBreaks(in: first...min(last + 1, pages.count - 1), x: x, width: width)
            func nearer(_ left: Int, _ right: Int) -> Bool {
                let leftDistance = abs(left - priority), rightDistance = abs(right - priority)
                return leftDistance == rightDistance ? (left - right) * direction > 0 : leftDistance < rightDistance
            }
            for index in needed.sorted(by: nearer) {
                if cells[index] == nil {
                    let number = parent.strip.chapter(at: index)?.localPage(index) ?? index
                    let cell = WebtoonPageView(number: number + 1)
                    cell.frame = CGRect(x: x, y: offsets[index], width: width, height: heights[index])
                    cell.retry = { [weak self] in self?.retry(index) }
                    content.insertSubview(cell, belowSubview: end); cells[index] = cell
                    if failures.contains(index) { cell.failed() }
                    else if index == openingIndex, let openingBitmap {
                        cell.show(openingBitmap)
                        if abs(ratios[index] - openingBitmap.ratio) > 0.0001 {
                            ratios[index] = openingBitmap.ratio
                            scheduleLayout()
                        }
                        succeeded.insert(index)
                        stopOpening()
                    } else { cell.loading() }
                }
                if cells[index]?.hasImage == false, !failures.contains(index), tasks[index] == nil,
                   (index != openingIndex || openingTask == nil), tasks.count < WebtoonReadAhead.concurrentLoads,
                   pending == nil || index == priority || failures.contains(priority) {
                    load(index, prefetch: index != priority)
                }
            }
            updateTiles(in: visible)
            // Warming describes the current neighborhood only. The pipeline
            // may evict pages from earlier in the session at any time.
            warmed = warmed.filter { warmRange.contains($0) }
            guard parent.preloadingAllowed, pending == nil, cells[priority]?.hasImage == true else { return }
            // Leave a slot for a newly visible page, even on a slow source.
            for index in warmRange.sorted(by: nearer) {
                if tasks.count >= WebtoonReadAhead.concurrentLoads - 1 { break }
                if cells[index] == nil, !warmed.contains(index), !failures.contains(index), tasks[index] == nil {
                    load(index, prefetch: true, bytesOnly: true)
                }
            }
        }
        private func updateChapterBreaks(in range: ClosedRange<Int>, x: CGFloat, width: CGFloat) {
            for index in Array(chapterBreaks.keys) where !range.contains(index) {
                chapterBreaks.removeValue(forKey: index)?.removeFromSuperview()
            }
            for index in range where chapterStarts.contains(index) {
                if chapterBreaks[index] == nil,
                   let previous = parent.strip.chapter(at: index - 1), let next = parent.strip.chapter(at: index) {
                    let marker = WebtoonChapterBreakView(previous: previous.chapter.name, next: next.chapter.name)
                    content.insertSubview(marker, belowSubview: end)
                    chapterBreaks[index] = marker
                }
                let marker = chapterBreaks[index]
                marker?.foreground = end.label.textColor
                marker?.frame = CGRect(x: x, y: offsets[index] - breakHeight, width: width, height: breakHeight)
            }
        }
        private func imageEnd(of segment: WebtoonPageStrip.Chapter) -> CGFloat {
            let last = segment.range.upperBound - 1
            return offsets[last] + heights[last]
        }
        private func isNearEnd(of segment: WebtoonPageStrip.Chapter, top: CGFloat, viewport: CGFloat) -> Bool {
            imageEnd(of: segment) - top <= viewport * 2.5
        }
        private func warmOpening() {
            guard parent.preloadingAllowed, parent.preferences.autoLoadNextChapter else { stopOpening(); return }
            guard let page = parent.nextOpening else {
                if let index = openingIndex, !pages.indices.contains(index) { stopOpening() }
                return
            }
            guard let scroll, openingPage != page || openingIndex != pages.count else { return }
            stopOpening()
            let index = pages.count
            openingPage = page; openingIndex = index
            let token = generation, loader = parent.loader, width = imageWidth(scroll)
            let key = MangaImageKey(source: parent.source.id, version: parent.version, page: page)
            openingTask = Task(priority: .utility) { [weak self] in
                let bitmap = try? await MangaImagePipeline.shared.image(key: key, width: width, prefetch: true) {
                    try await MangaRuntime.$quietSourceLoad.withValue(true) {
                        try await MangaRuntime.$readerContinuation.withValue(true) { try await loader(page) }
                    }
                }
                guard let self, !Task.isCancelled, self.generation == token, self.openingIndex == index else { return }
                self.openingTask = nil
                if let bitmap, self.pages.indices.contains(index), self.cells[index] != nil {
                    self.stopOpening()
                    self.show(bitmap, at: index)
                } else {
                    self.openingBitmap = bitmap
                    self.windowDirty = true
                    self.window()
                }
            }
        }
        private func stopOpening() {
            openingTask?.cancel(); openingTask = nil; openingBitmap = nil; openingPage = nil; openingIndex = nil
        }
        private func updateTiles(in visible: CGRect) {
            for cell in cells.values {
                cell.updateVisibleTiles(in: visible.offsetBy(dx: -cell.frame.minX, dy: -cell.frame.minY))
            }
        }
        private func imageWidth(_ scroll: UIScrollView) -> Int {
            Int(columnWidth(scroll) * min(3, scroll.window?.screen.scale ?? UIScreen.main.scale))
        }
        private func load(_ index: Int, refresh: Bool = false, prefetch: Bool = false, bytesOnly: Bool = false) {
            guard let scroll, pages.indices.contains(index) else { return }
            let token = generation, flight = UUID(), page = pages[index], loader = parent.loader
            let key = MangaImageKey(source: parent.source.id, version: parent.version, page: page)
            let width = imageWidth(scroll)
            if !bytesOnly { cells[index]?.loading() }
            let task = Task { [weak self] in
                defer {
                    if let self, self.generation == token, self.tasks[index]?.0 == flight {
                        self.tasks.removeValue(forKey: index)
                        self.windowDirty = true
                        self.window()
                        self.report(force: true)
                    }
                }
                do {
                    if bytesOnly {
                        try await MangaImagePipeline.shared.prefetchBytes(for: key) {
                            try await MangaRuntime.$quietSourceLoad.withValue(true) { try await loader(page) }
                        }
                        guard let self, self.isCurrent(index, token: token, flight: flight) else { return }
                        self.warmed.insert(index)
                        self.cancelledOnce.remove(index)
                    } else {
                        let bitmap = try await MangaImagePipeline.shared.image(key: key, width: width, refresh: refresh, prefetch: prefetch) {
                            try await loader(page)
                        }
                        guard let self, self.isCurrent(index, token: token, flight: flight) else { return }
                        self.cancelledOnce.remove(index)
                        self.show(bitmap, at: index)
                    }
                } catch is CancellationError {
                    guard let self, self.isCurrent(index, token: token, flight: flight) else { return }
                    if !self.cancelledOnce.insert(index).inserted { self.loadFailed(index, bytesOnly: bytesOnly) }
                } catch {
                    guard let self, self.isCurrent(index, token: token, flight: flight) else { return }
                    self.loadFailed(index, bytesOnly: bytesOnly)
                }
            }
            tasks[index] = (flight, task)
        }
        private func loadFailed(_ index: Int, bytesOnly: Bool) {
            if bytesOnly || cells[index] == nil { warmed.insert(index) }
            else {
                succeeded.remove(index)
                failures.insert(index)
                cells[index]?.failed()
            }
        }
        private func isCurrent(_ index: Int, token: UUID, flight: UUID) -> Bool {
            !Task.isCancelled && generation == token && tasks[index]?.0 == flight
        }
        private func show(_ bitmap: MangaBitmap, at index: Int) {
            let changedSize = abs(ratios[index] - bitmap.ratio) > 0.0001
            ratios[index] = bitmap.ratio
            failures.remove(index)
            succeeded.insert(index)
            warmed.insert(index)
            cells[index]?.show(bitmap)
            windowDirty = true
            if changedSize || layoutScheduled { scheduleLayout() }
            else { applyPending(); window(); report(force: true) }
        }
        private func retry(_ index: Int) {
            failures.remove(index); cancelledOnce.remove(index)
            tasks.removeValue(forKey: index)?.1.cancel(); windowDirty = true; load(index, refresh: true)
        }
        private func report(force: Bool = false) {
            guard let scroll, !layingOut, !pages.isEmpty, offsets.count == pages.count + 1 else { return }
            let now = CACurrentMediaTime()
            guard force || now - lastReport > 0.20 else { return }; lastReport = now
            let y = max(0, scroll.contentOffset.y / scroll.zoomScale)
            let page = index(at: y)
            guard let segment = parent.strip.chapter(at: page) else { return }
            let token = generation
            let tail = segment.chapter.url
            if parent.hasNext && parent.nextLoad == .idle && parent.preloadingAllowed,
               pending == nil || failures.contains(page), segment.range.upperBound == pages.count, requestedTail != tail,
               isNearEnd(of: segment, top: y, viewport: scroll.bounds.height / scroll.zoomScale) {
                requestedTail = tail
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == token, self.requestedTail == tail else { return }
                    self.parent.onApproachTail(tail)
                }
            }
            guard cells[page]?.hasImage == true, pending == nil else { return }
            let width = imageWidth(scroll)
            if displayedPage != page {
                displayedPage = page
                let key = MangaImageKey(source: parent.source.id, version: parent.version, page: pages[page])
                Task { await MangaImagePipeline.shared.didDisplay(key, width: width) }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, let scroll = self.scroll, self.generation == token, self.pending == nil,
                      self.parent.strip.chapter(at: page)?.range == segment.range,
                      self.index(at: max(0, scroll.contentOffset.y / scroll.zoomScale)) == page else { return }
                self.reportPosition(in: segment, page: page, scroll: scroll)
            }
        }
        private func updateReadingChapter(_ url: String) {
            guard continuationChapter != url else { return }
            continuationChapter = url
            continuation.reset(chapter: url)
        }
        private func readMovement(in scroll: UIScrollView) {
            guard pending == nil, parent.scrollingAllowed, !scroll.isZooming, scroll.zoomScale < 1.01,
                  !pages.isEmpty, offsets.count == pages.count + 1,
                  let segment = parent.strip.chapter(at: index(at: max(0, scroll.contentOffset.y))) else { return }
            updateReadingChapter(segment.chapter.url)
            continuation.didScroll()
        }
        private func reportPosition(in segment: WebtoonPageStrip.Chapter, page: Int, scroll: UIScrollView) {
            let url = segment.chapter.url
            updateReadingChapter(url)
            let top = max(0, scroll.contentOffset.y / scroll.zoomScale)
            let viewport = scroll.bounds.height / scroll.zoomScale
            let bottom = top + viewport
            let fraction = min(1, max(0, (top - offsets[page]) / max(1, heights[page])))
            let chapterEnd = imageEnd(of: segment)
            let isTail = segment.range.upperBound == pages.count
            let maximum = isTail ? scroll.contentSize.height / scroll.zoomScale : chapterEnd + 60
            let chapterScroll = max(0, maximum - viewport - offsets[segment.range.lowerBound])
            let display = WebtoonReadingPosition.displayPage(top: top, viewport: viewport, maxScrollY: chapterScroll,
                                                            offsets: offsets, pages: segment.range)
            let allowed = parent.scrollingAllowed && parent.preloadingAllowed && !scroll.isZooming && scroll.zoomScale < 1.01
            let automatic = parent.preferences.autoLoadNextChapter && parent.hasNext
            let atEnd = bottom >= min(chapterEnd + 60, maximum) - 1
            var complete = false
            if isTail && atEnd && allowed && continuation.hasReadingIntent {
                let visible = page...index(at: max(top, bottom - 1))
                let ready = WebtoonChapterContinuation.readingTailReady(from: page, chapter: segment.range,
                    visible: visible, loaded: succeeded, failures: failures)
                complete = ready && !automatic
                if parent.nextOpening != nil {
                    var claim = continuation
                    if claim.claim(chapter: url, enabled: automatic, hasNext: parent.hasNext, atEnd: atEnd,
                                   readingTailReady: ready, allowed: allowed, zoomed: scroll.zoomScale >= 1.01), parent.onAdvance(url) {
                        continuation = claim
                        awaitingCompletion.insert(url)
                    }
                }
            }
            var finished: WebtoonPageStrip.Chapter?
            if segment.range.lowerBound > 0, let previous = parent.strip.chapter(at: segment.range.lowerBound - 1),
               awaitingCompletion.remove(previous.chapter.url) != nil {
                finished = previous
            }
            parent.onPosition(segment, segment.localPage(page), Double(fraction), segment.localPage(display), complete, finished)
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !layingOut else { return }
            if scrollView.isDragging || scrollView.isDecelerating { readMovement(in: scrollView) }
            window(); report()
        }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { guard !layingOut else { return }; window(); report(force: true) }
        private func cancelPendingJump() {
            guard pending != nil else { return }
            pending = nil
            windowDirty = true
            window()
        }
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            cancelPendingJump()
            endHold(); rest(); parent.onDrag()
        }
        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            continuation.clearReadingIntent(); endHold(); rest(); parent.onDrag()
        }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            // At a restored bottom the pan can finish without changing the offset.
            if scrollView.panGestureRecognizer.translation(in: scrollView).y < 0 {
                readMovement(in: scrollView)
            }
            if !decelerate { report(force: true) }
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { report(force: true) }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if recognizer === touches { return true }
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
            recognizer === touches || other === touches || (recognizer === holdGesture && other === scroll?.panGestureRecognizer) || (other === holdGesture && recognizer === scroll?.panGestureRecognizer)
        }
        @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                guard parent.scrollingAllowed, parent.preferences.holdToScroll, let scroll, !scroll.isDragging, !scroll.isZooming else { return }
                scroll.setContentOffset(scroll.contentOffset, animated: false)
                cancelPendingJump()
                holding = true
                // The finger sets the speed from here on, so it can't drag the page.
                scroll.panGestureRecognizer.isEnabled = false
                holdSpeed = WebtoonHoldSpeed(speed: parent.preferences.holdScrollSpeed, at: Double(recognizer.location(in: scroll.window).y),
                                            inverted: parent.preferences.holdInverted)
                if parent.preferences.speedHaptics { haptics.prepare() }
                parent.onHoldSpeed(parent.preferences.holdScrollSpeed, false)
                windowDirty = true; window()
                parent.onHoldChanged(true); updateMotion()
            case .changed:
                guard holding, var speed = holdSpeed else { return }
                let before = speed.speed
                let reached = speed.move(to: Double(recognizer.location(in: scroll?.window).y))
                holdSpeed = speed
                guard speed.speed != before else { return }
                parent.onHoldSpeed(WebtoonScrollSpeed.rounded(speed.speed), false)
                if reached {
                    windowDirty = true
                    if parent.preferences.speedHaptics { haptics.selectionChanged(); haptics.prepare() }
                }
            case .ended, .cancelled, .failed:
                endHold()
            default: break
            }
        }
        /// Only a tap that was meant as one: resting a finger to pause the page, or
        /// catching it as it coasts, leaves the controls alone.
        @objc private func tapped() {
            if let touch = touches.last,
               !ReaderTap.isIntended(duration: touch.ended - touch.began, travel: touch.travel, fingers: touch.fingers,
                                     autoScrolling: parent.autoScroll && !parent.autoScrollWaits, stoppedThePage: touch.stoppedThePage) { return }
            parent.onTap()
        }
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
            guard let scroll, parent.scrollingAllowed, parent.autoScroll || holding, !suspended else { rest(); return }
            guard !pages.isEmpty else { return }
            if let pending {
                rest()
                if failures.contains(pending.0) { endHold(); stopMotion(); parent.onAutoStop() }
                return
            }
            let page = index(at: max(0, scroll.contentOffset.y / scroll.zoomScale))
            guard cells[page]?.hasImage == true else {
                rest()
                if failures.contains(page) { endHold(); stopMotion(); parent.onAutoStop() }
                return
            }
            let maximum = max(0, scroll.contentSize.height - scroll.bounds.height)
            // UIScrollView rounds offsets to physical pixels. Accumulate the
            // fractional target instead of losing small steps at slow speeds
            // or high refresh rates. Resync after an external layout/position change.
            let next = motion.next(timestamp: link.timestamp, offset: Double(scroll.contentOffset.y),
                speed: pace.next(timestamp: link.timestamp, target: scrollSpeed), maximum: Double(maximum))
            if next > Double(scroll.contentOffset.y) {
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: CGFloat(next)), animated: false)
                readMovement(in: scroll)
            }
            if next >= Double(maximum) - 0.5 {
                let bottom = scroll.contentSize.height / scroll.zoomScale
                let visible = page...index(at: max(0, bottom - 1))
                if parent.preferences.autoLoadNextChapter && parent.hasNext && !parent.nextLoad.failed,
                   !failures.contains(where: visible.contains) {
                    readMovement(in: scroll); rest(); report()
                } else { endHold(); stopMotion(); parent.onAutoStop(); report(force: true) }
            }
        }
        private func stopLoads() { stopOpening(); tasks.values.forEach { $0.1.cancel() }; tasks.removeAll() }
        func stop() {
            generation = UUID(); layoutScheduled = false; windowRange = nil
            endHold(); stopMotion(); stopLoads()
            cells.values.forEach { $0.removeFromSuperview() }; cells.removeAll()
            chapterBreaks.values.forEach { $0.removeFromSuperview() }; chapterBreaks.removeAll()
            touches.view?.removeGestureRecognizer(touches); touches.changed = nil
            scroll?.delegate = nil; scroll?.onSizeChange = nil; scroll?.onWindowChange = nil
        }
    }
}

final class WebtoonScrollView: UIScrollView {
    var onSizeChange: (() -> Void)?
    var onWindowChange: (() -> Void)?
    override func didMoveToWindow() { super.didMoveToWindow(); onWindowChange?() }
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

private final class WebtoonChapterBreakView: UIView {
    private let labels: [UILabel]
    var foreground: UIColor = .white {
        didSet { for label in labels { label.textColor = foreground } }
    }

    static func height(for traits: UITraitCollection) -> CGFloat {
        UIFontMetrics(forTextStyle: .headline).scaledValue(for: 140, compatibleWith: traits)
    }

    init(previous: String, next: String) {
        labels = ["Finished", previous, "Current", next].map { text in
            let label = UILabel()
            label.text = text
            label.textAlignment = .center
            label.font = .preferredFont(forTextStyle: .headline)
            label.adjustsFontForContentSizeCategory = true
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            return label
        }
        super.init(frame: .zero)
        let stack = UIStackView(arrangedSubviews: labels)
        stack.axis = .vertical
        stack.spacing = 3
        stack.setCustomSpacing(24, after: labels[1])
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        isAccessibilityElement = true
        accessibilityIdentifier = "webtoon-chapter-break"
        accessibilityLabel = "Finished \(previous). Current \(next)."
        accessibilityTraits = .header
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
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
    func configure(hasNext: Bool, automatic: Bool, load: WebtoonNextChapterLoad) {
        subtitle.text = nil
        button.isHidden = true
        spinner.stopAnimating()
        if !automatic {
            label.text = "End of chapter"
            button.isHidden = !hasNext
            button.setTitle("Next chapter", for: .normal)
            return
        }
        switch load {
        case .idle:
            label.text = hasNext ? nil : "End of chapter"
        case .loading:
            label.text = "Loading next chapter…"
            spinner.startAnimating()
        case .failed(let message, let needsVerification):
            label.text = "Couldn’t load the next chapter"
            subtitle.text = message
            button.isHidden = false
            button.setTitle(needsVerification ? "Verify on website" : "Retry", for: .normal)
        }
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
