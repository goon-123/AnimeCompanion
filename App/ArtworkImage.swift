import SwiftUI
import ImageIO
import AnimeCore

// CGImage is immutable after creation. This wrapper is the only unchecked bridge
// between the decoding actor and SwiftUI; mutable UIKit image objects are not shared.
struct ArtworkBitmap: @unchecked Sendable {
    let image: CGImage
    let expiresAt: Date
}

/// Decoded images a view can read on its first frame. A cover that scrolls
/// back into view, or a screen that opens again, shows its picture at once
/// instead of a placeholder. NSCache is thread-safe and gives memory back when
/// the system needs it.
final class DecodedImageMemory<Key: Hashable & Sendable, Value>: @unchecked Sendable {
    private final class Entry { let value: Value; init(_ value: Value) { self.value = value } }
    private let cache = NSCache<DecodedImageKey, Entry>()
    /// `share`: the fraction of the device's memory this cache may hold, as 1 / share.
    init(countLimit: Int, maximumCost: Int, share: UInt64) {
        cache.countLimit = countLimit
        cache.totalCostLimit = Int(min(UInt64(maximumCost), ProcessInfo.processInfo.physicalMemory / share))
    }
    func value(for key: Key) -> Value? { cache.object(forKey: DecodedImageKey(key))?.value }
    func insert(_ value: Value, for key: Key, cost: Int) { cache.setObject(Entry(value), forKey: DecodedImageKey(key), cost: cost) }
    func remove(_ key: Key) { cache.removeObject(forKey: DecodedImageKey(key)) }
    func removeAll() { cache.removeAllObjects() }
}

private final class DecodedImageKey: NSObject {
    let value: AnyHashable
    init(_ value: some Hashable) { self.value = AnyHashable(value) }
    override var hash: Int { value.hashValue }
    override func isEqual(_ object: Any?) -> Bool { (object as? DecodedImageKey)?.value == value }
}

/// Covers whose server sent a new picture during this session. Views showing
/// one load the new picture in place, keeping the old one until it is ready.
@MainActor
final class ArtworkRevisions: ObservableObject {
    static let shared = ArtworkRevisions()
    @Published private(set) var values: [URL: Int] = [:]
    func revision(of url: URL?) -> Int { url.flatMap { values[$0] } ?? 0 }
    func changed(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        for url in urls { values[url, default: 0] += 1 }
    }
}

/// Network access and ImageIO decoding run off the main actor. All screens share
/// encoded bytes, while decoded variants are bounded by their actual bitmap cost.
/// Decoding runs in parallel, outside the actor, so a screen of covers does not
/// wait for one picture at a time.
actor ArtworkPipeline {
    static let shared: ArtworkPipeline = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-catalog-loading-preview") || LibraryCustomizationPreview.active || ProcessInfo.processInfo.arguments.contains("--ui-library-design-preview") {
            return ArtworkPipeline(data: ArtworkDataClient(transport: CatalogArtworkPreviewTransport()))
        }
        #endif
        return ArtworkPipeline()
    }()
    struct Key: Hashable, Sendable { let url: URL; let pixels: Int }
    private struct FlightKey: Hashable, Sendable { let image: Key; let refresh: Bool }
    private let data: ArtworkDataClient
    /// Decoded bitmaps, readable without waiting for the actor.
    nonisolated let memory = DecodedImageMemory<Key, CGImage>(countLimit: 300, maximumCost: 160_000_000, share: 24)
    private let requests = RequestCoalescer<FlightKey, ArtworkBitmap>()
    private var generation: UInt64 = 0
    private static let sizes = [128, 192, 256, 384, 512, 768, 1024, 1536, 2048, 2560, 3200]

    init(data: ArtworkDataClient = ArtworkDataClient()) { self.data = data }

    /// A bitmap already decoded for this address and size, without waiting.
    nonisolated func remembered(_ url: URL, pixels: Int) -> CGImage? {
        memory.value(for: Key(url: url, pixels: ArtworkDecodeSize.pixels(for: pixels)))
    }
    /// The largest copy of this picture already decoded in memory, at any size:
    /// what a full-screen viewer shows while the full-size picture loads.
    nonisolated func rememberedLargest(_ url: URL) -> CGImage? {
        for pixels in ArtworkDecodeSize.sizes.reversed() {
            if let image = memory.value(for: Key(url: url, pixels: pixels)) { return image }
        }
        return nil
    }
    func image(at url: URL, pixels: Int, refresh: Bool = false) async throws -> ArtworkBitmap {
        try Task.checkCancellation()
        let key = Key(url: url, pixels: ArtworkDecodeSize.pixels(for: pixels))
        if !refresh, let image = memory.value(for: key) { return ArtworkBitmap(image: image, expiresAt: .distantFuture) }
        return try await requests.value(for: FlightKey(image: key, refresh: refresh)) {
            try await self.decode(key, refresh: refresh)
        }
    }
    /// Keep library covers on the device, a few downloads at a time.
    func keep(_ urls: [URL]) async {
        var pending = urls[...]
        let data = self.data
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                guard let next = pending.popFirst() else { break }
                group.addTask { await data.keep(next) }
            }
            while await group.next() != nil {
                guard !Task.isCancelled, let next = pending.popFirst() else { continue }
                group.addTask { await data.keep(next) }
            }
        }
    }
    /// Ask the servers of kept covers whether they changed, four at a time.
    /// Unchanged covers cost a short reply. Returns the addresses whose picture
    /// changed; their decoded bitmaps are dropped so the new picture shows.
    func revalidate(_ urls: [URL], olderThan age: TimeInterval) async -> [URL] {
        var pending = urls[...], changed: [URL] = []
        let data = self.data
        await withTaskGroup(of: (URL, CoverCheck).self) { group in
            for _ in 0..<4 {
                guard let next = pending.popFirst() else { break }
                group.addTask { (next, await data.revalidate(next, olderThan: age, accept: { ArtworkPipeline.opens($0) })) }
            }
            while let (url, result) = await group.next() {
                if result == .updated { changed.append(url) }
                guard !Task.isCancelled, let next = pending.popFirst() else { continue }
                group.addTask { (next, await data.revalidate(next, olderThan: age, accept: { ArtworkPipeline.opens($0) })) }
            }
        }
        if !changed.isEmpty { generation &+= 1; for url in changed { forget(url) } }
        return changed
    }
    private func forget(_ url: URL) {
        for pixels in Self.sizes { memory.remove(Key(url: url, pixels: pixels)) }
    }
    private func decode(_ key: Key, refresh: Bool) async throws -> ArtworkBitmap {
        if !refresh, let image = memory.value(for: key) { return ArtworkBitmap(image: image, expiresAt: .distantFuture) }
        if refresh { generation &+= 1; forget(key.url) }
        let started = generation
        let bytes = try await data.image(at: key.url, refresh: refresh)
        try Task.checkCancellation()
        let image: CGImage
        do { image = try await Self.decoded(bytes.data, pixels: key.pixels) }
        catch { await data.discard(key.url); throw error }
        if generation == started { memory.insert(image, for: key, cost: image.bytesPerRow * image.height) }
        return ArtworkBitmap(image: image, expiresAt: bytes.expiresAt)
    }
    func cachedImage(at url: URL, pixels: Int) async -> ArtworkBitmap? {
        let key = Key(url: url, pixels: ArtworkDecodeSize.pixels(for: pixels))
        if let image = memory.value(for: key) { return ArtworkBitmap(image: image, expiresAt: .distantFuture) }
        let started = generation
        guard let bytes = await data.cachedImage(at: url), !Task.isCancelled else { return nil }
        do {
            let image = try await Self.decoded(bytes.data, pixels: key.pixels)
            if started == generation { memory.insert(image, for: key, cost: image.bytesPerRow * image.height) }
            return ArtworkBitmap(image: image, expiresAt: bytes.expiresAt)
        } catch { await data.discard(url); return nil }
    }
    /// Runs on the shared thread pool, not on this actor.
    private static func decoded(_ bytes: Data, pixels: Int) async throws -> CGImage {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnailOptions: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels]
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else { throw ArtworkError.invalidData }
        return image
    }
    /// True when the bytes open as a picture, so a refresh never replaces a kept cover with an error page.
    static func opens(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return false }
        return CGImageSourceGetCount(source) > 0 && CGImageSourceGetStatus(source) == .statusComplete
    }
    func keepCover(_ url: URL) async { await data.keep(url) }
    func clearMemory() async {
        generation &+= 1; memory.removeAll()
        await data.clearMemory()
    }
    func accent(at url: URL) async -> PosterAccent {
        do {
            let bitmap = try await image(at: url, pixels: 128)
            try Task.checkCancellation()
            return PosterColor.sample(bitmap.image) ?? .fallback
        } catch { return .fallback }
    }
}

@MainActor
struct ArtworkPhaseView<Content: View>: View {
    @Environment(\.displayScale) private var displayScale
    let url: URL?
    var pointSize: CGFloat = 320
    var animatesCachedImages = false
    var retryToken = 0
    var pipeline = ArtworkPipeline.shared
    @Environment(\.keepsArtwork) private var keepsArtwork
    @ObservedObject private var revisions = ArtworkRevisions.shared
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var phase = AsyncImagePhase.empty
    @State private var loaded: LoadID?
    @State private var lastRetry = 0

    private struct LoadID: Hashable { let url: URL?; let pixels: Int; let retry: Int; let revision: Int }
    private var id: LoadID {
        LoadID(url: url, pixels: ArtworkSizing.pixelLimit(points: Double(pointSize), scale: Double(displayScale)),
               retry: retryToken, revision: revisions.revision(of: url))
    }
    /// What this frame shows: the loaded picture; else one already decoded in
    /// memory, so a cell that scrolls back never flashes its placeholder; else
    /// the previous picture of the same address while another size or a new
    /// version of it loads.
    private var shown: AsyncImagePhase {
        let id = self.id
        if loaded == id { return phase }
        if let url = id.url, let image = pipeline.remembered(url, pixels: id.pixels) {
            return .success(Image(decorative: image, scale: displayScale))
        }
        if let loaded, loaded.url == id.url, loaded.retry == id.retry, phase.image != nil { return phase }
        return .empty
    }
    var body: some View {
        content(shown)
            .task(id: id) {
                let requested = id
                let refresh = lastRetry != retryToken; lastRetry = retryToken
                // Lazy containers can restart a task for a retained cell. Keep
                // its decoded bitmap instead of flashing an empty placeholder.
                if !refresh, loaded == requested, phase.image != nil { return }
                guard let url = requested.url else { loaded = requested; phase = .empty; return }
                if !refresh, let image = pipeline.remembered(url, pixels: requested.pixels) {
                    show(Image(decorative: image, scale: displayScale), for: requested, animated: false)
                    if keepsArtwork { await pipeline.keepCover(url) }
                    return
                }
                // The same address at another size, or its new version: keep the
                // current picture on screen until the replacement is ready.
                let keepsPicture = !refresh && loaded?.url == url && phase.image != nil
                if !keepsPicture { loaded = requested; phase = .empty }
                if !refresh, let bitmap = await pipeline.cachedImage(at: url, pixels: requested.pixels) {
                    guard !Task.isCancelled else { return }
                    show(Image(decorative: bitmap.image, scale: displayScale), for: requested, animated: animatesCachedImages)
                    if keepsArtwork { await pipeline.keepCover(url) }
                    return
                }
                do {
                    let bitmap = try await pipeline.image(at: url, pixels: requested.pixels, refresh: refresh)
                    guard !Task.isCancelled else { return }
                    show(Image(decorative: bitmap.image, scale: displayScale), for: requested, animated: true)
                    // Library and saved-series covers: store the bytes just shown.
                    if keepsArtwork { await pipeline.keepCover(url) }
                } catch is CancellationError {} catch {
                    guard !Task.isCancelled else { return }
                    // A picture already on screen stays; only an empty frame shows the failure.
                    loaded = requested
                    if !keepsPicture { phase = .failure(error) }
                }
            }
    }
    private func show(_ image: Image, for id: LoadID, animated: Bool) {
        var transaction = Transaction(); transaction.disablesAnimations = !animated
        withTransaction(transaction) { loaded = id; phase = .success(image) }
    }
}

@MainActor
struct ArtworkImage<Content: View, Placeholder: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let url: URL?
    var pointSize: CGFloat = 320
    var animatesCachedImages = false
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder
    var body: some View {
        ArtworkPhaseView(url: url, pointSize: pointSize, animatesCachedImages: animatesCachedImages) { phase in
            ZStack {
                placeholder().opacity(phase.image == nil ? 1 : 0)
                if let image = phase.image { content(image).transition(.opacity) }
            }.animation(.easeOut(duration: reduceMotion ? 0.12 : 0.32), value: phase.image != nil)
        }
    }
}

private struct KeepsArtworkKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Set on the library and saved-series screens: covers shown there are kept on the device.
    var keepsArtwork: Bool {
        get { self[KeepsArtworkKey.self] }
        set { self[KeepsArtworkKey.self] = newValue }
    }
}
