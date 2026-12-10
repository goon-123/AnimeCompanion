import SwiftUI
import UIKit
import ImageIO

/// Frames of an animated cover or reader page (GIF, animated WebP, APNG or a
/// HEIC sequence), decoded on demand at the size its first frame was prepared
/// at. Short animations keep every decoded frame; long ones keep none, so a
/// tall animated strip never holds hundreds of full-size bitmaps.
final class MangaAnimation: @unchecked Sendable {
    static let enabledKey = "manga.animatedImages"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    /// Frame decoding for every animation on screen shares two workers.
    static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Manga animation frames"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private static let animatedTypes: Set<String> = ["com.compuserve.gif", "org.webmproject.webp", "public.png", "public.heics", "public.avis"]
    private static let maximumFrames = 1_000
    private static let cacheBudget = 16_000_000

    let count: Int
    let delays: [Double]
    /// 0 plays forever.
    let loopCount: Int
    /// Bytes this animation may keep decoded, for cache accounting.
    let memoryCost: Int
    let preferredFrameRate: Float
    private let source: CGImageSource
    private let options: CFDictionary
    private let keepsFrames: Bool
    private let first: CGImage
    private let lock = NSLock()
    private var frames: [Int: CGImage] = [:]
    private var observer: NSObjectProtocol?

    /// `nil` unless the source is a multi-frame animation format.
    init?(source: CGImageSource, maxPixelSize: Int, first: CGImage) {
        let count = CGImageSourceGetCount(source)
        guard count > 1, count <= Self.maximumFrames,
              let type = CGImageSourceGetType(source) as String?, Self.animatedTypes.contains(type) else { return nil }
        var delays: [Double] = []
        delays.reserveCapacity(count)
        for index in 0..<count {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            delays.append(Self.delay(properties))
        }
        let container = CGImageSourceCopyProperties(source, nil) as? [CFString: Any] ?? [:]
        self.count = count
        self.delays = delays
        self.loopCount = Self.loops(container)
        self.source = source
        self.first = first
        self.options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize)
        ] as CFDictionary
        let frameBytes = first.bytesPerRow * first.height
        keepsFrames = frameBytes * count <= Self.cacheBudget
        memoryCost = keepsFrames ? frameBytes * count : frameBytes * 2
        preferredFrameRate = Float(min(60, max(10, 1 / max(0.016, delays.min() ?? 0.1))))
        frames[0] = first
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                                          object: nil, queue: nil) { [weak self] _ in self?.trim() }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func cachedFrame(_ index: Int) -> CGImage? {
        lock.lock(); defer { lock.unlock() }
        return frames[index]
    }
    /// Decodes off the main thread; ImageIO composites each frame onto the
    /// canvas (GIF disposal, WebP blending), so frames are drawn whole.
    func frame(_ index: Int) -> CGImage? {
        lock.lock(); defer { lock.unlock() }
        if let frame = frames[index] { return frame }
        guard index >= 0, index < count, let image = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { return nil }
        if keepsFrames { frames[index] = image }
        return image
    }
    /// `frame(_:)` on the shared decode workers.
    func decoded(_ index: Int) async -> MangaFrame? {
        await withCheckedContinuation { continuation in
            Self.queue.addOperation { [self] in continuation.resume(returning: frame(index).map(MangaFrame.init(image:))) }
        }
    }
    private func trim() {
        lock.lock(); defer { lock.unlock() }
        frames = [0: first]
    }
    /// Browsers treat delays under 11 ms as 100 ms; so do we.
    private static func delay(_ properties: [CFString: Any]) -> Double {
        let containers: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime)
        ]
        for (container, unclamped, clamped) in containers {
            guard let values = properties[container] as? [CFString: Any] else { continue }
            let value = (values[unclamped] as? NSNumber)?.doubleValue ?? (values[clamped] as? NSNumber)?.doubleValue ?? 0
            return value < 0.011 || !value.isFinite ? 0.1 : min(value, 60)
        }
        return 0.1
    }
    private static func loops(_ properties: [CFString: Any]) -> Int {
        let containers: [(CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFLoopCount),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPLoopCount),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGLoopCount),
            (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSLoopCount)
        ]
        for (container, key) in containers {
            if let values = properties[container] as? [CFString: Any], let loops = values[key] as? NSNumber {
                return max(0, loops.intValue)
            }
        }
        return 0
    }
}

/// Shows a still image, or plays an animation while the view is on screen.
/// Leaving the window (scrolling away, closing the screen) stops playback.
final class MangaAnimationView: UIView {
    var gravity: CALayerContentsGravity = .resizeAspectFill { didSet { layer.contentsGravity = gravity } }
    private(set) var animation: MangaAnimation?
    private var link: CADisplayLink?
    private var index = 0
    private var elapsed: CFTimeInterval = 0
    private var lastTimestamp: CFTimeInterval = 0
    private var upcoming: (index: Int, image: CGImage)?
    private var decoding = false
    private var loops = 0
    private var finished = false
    private var generation = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.contentsGravity = gravity
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    deinit { link?.invalidate() }

    func show(_ still: CGImage, animation: MangaAnimation?) {
        stop()
        generation &+= 1
        self.animation = animation
        index = 0; elapsed = 0; lastTimestamp = 0; upcoming = nil; decoding = false; loops = 0; finished = false
        layer.contents = still
        updatePlayback()
    }
    override func didMoveToWindow() { super.didMoveToWindow(); updatePlayback() }
    override var isHidden: Bool { didSet { updatePlayback() } }
    func stop() { link?.invalidate(); link = nil }

    private func updatePlayback() {
        guard window != nil, !isHidden, animation != nil, !finished, MangaAnimation.enabled else { stop(); return }
        guard link == nil, let animation else { return }
        let link = CADisplayLink(target: MangaAnimationTicker(self), selector: #selector(MangaAnimationTicker.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 60, preferred: animation.preferredFrameRate)
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTimestamp = 0
        prefetch()
    }
    fileprivate func tick(_ link: CADisplayLink) {
        guard let animation else { stop(); return }
        if lastTimestamp == 0 { lastTimestamp = link.timestamp; return }
        elapsed += min(0.25, max(0, link.timestamp - lastTimestamp))
        lastTimestamp = link.timestamp
        let delay = animation.delays[index]
        guard elapsed >= delay else { return }
        // A frame still decoding holds the current one instead of skipping.
        guard let upcoming else { elapsed = delay; prefetch(); return }
        layer.contents = upcoming.image
        if upcoming.index == 0 { loops += 1 }
        index = upcoming.index
        self.upcoming = nil
        elapsed = max(0, elapsed - delay)
        if elapsed >= animation.delays[index] { elapsed = 0 }
        prefetch()
    }
    private func prefetch() {
        guard let animation, upcoming == nil, !decoding, !finished else { return }
        var target = index + 1
        if target >= animation.count {
            if animation.loopCount > 0, loops + 1 >= animation.loopCount { finished = true; stop(); return }
            target = 0
        }
        if let cached = animation.cachedFrame(target) { upcoming = (target, cached); return }
        decoding = true
        let token = generation
        Task { [weak self] in
            let frame = await animation.decoded(target)
            guard let self, self.generation == token else { return }
            self.decoding = false
            if let image = frame?.image { self.upcoming = (target, image) } else { self.finished = true; self.stop() }
        }
    }
}

struct MangaFrame: @unchecked Sendable { let image: CGImage }

/// CADisplayLink retains its target; this keeps the view free to deallocate.
@MainActor private final class MangaAnimationTicker: NSObject {
    weak var view: MangaAnimationView?
    init(_ view: MangaAnimationView) { self.view = view }
    @objc func tick(_ link: CADisplayLink) {
        guard let view else { link.invalidate(); return }
        view.tick(link)
    }
}

/// SwiftUI wrapper for animated covers.
struct MangaAnimatedImage: UIViewRepresentable {
    let still: CGImage
    let animation: MangaAnimation
    var gravity: CALayerContentsGravity = .resizeAspectFill
    func makeUIView(context: Context) -> MangaAnimationView {
        let view = MangaAnimationView()
        view.isAccessibilityElement = false
        return view
    }
    func updateUIView(_ view: MangaAnimationView, context: Context) {
        view.gravity = gravity
        if view.animation !== animation { view.show(still, animation: animation) }
    }
    static func dismantleUIView(_ view: MangaAnimationView, coordinator: ()) { view.stop() }
}
