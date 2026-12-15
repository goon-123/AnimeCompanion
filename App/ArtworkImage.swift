import SwiftUI
import ImageIO
import AnimeCore

// CGImage is immutable after creation. This wrapper is the only unchecked bridge
// between the decoding actor and SwiftUI; mutable UIKit image objects are not shared.
struct ArtworkBitmap: @unchecked Sendable {
    let image: CGImage
    let expiresAt: Date
}

/// Network access and ImageIO decoding run off the main actor. All screens share
/// encoded bytes, while decoded variants are bounded by their actual bitmap cost.
actor ArtworkPipeline {
    static let shared: ArtworkPipeline = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-catalog-loading-preview") || LibraryCustomizationPreview.active || ProcessInfo.processInfo.arguments.contains("--ui-library-design-preview") {
            return ArtworkPipeline(data: ArtworkDataClient(transport: CatalogArtworkPreviewTransport()))
        }
        #endif
        return ArtworkPipeline()
    }()
    private struct Key: Hashable, Sendable { let url: URL; let pixels: Int }
    private struct FlightKey: Hashable, Sendable { let image: Key; let refresh: Bool }
    private let data: ArtworkDataClient
    private var cache = BoundedCache<Key, ArtworkBitmap>(maximumCount: 64, maximumCost: 64_000_000)
    private let requests = RequestCoalescer<FlightKey, ArtworkBitmap>()
    private var generation: UInt64 = 0

    init(data: ArtworkDataClient = ArtworkDataClient()) { self.data = data }
    func image(at url: URL, pixels: Int, refresh: Bool = false) async throws -> ArtworkBitmap {
        try Task.checkCancellation()
        let key = Key(url: url, pixels: ArtworkDecodeSize.pixels(for: pixels))
        if !refresh, let image = cache.value(for: key) { return image }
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
    private func decode(_ key: Key, refresh: Bool) async throws -> ArtworkBitmap {
        if !refresh, let image = cache.value(for: key) { return image }
        if refresh { generation &+= 1; cache.remove { $0.url == key.url } }
        let started = generation
        let bytes = try await data.image(at: key.url, refresh: refresh)
        try Task.checkCancellation()
        let result: ArtworkBitmap
        do { result = try bitmap(bytes, pixels: key.pixels) }
        catch { await data.discard(key.url); throw error }
        if generation == started {
            cache.insert(result, for: key, cost: result.image.bytesPerRow * result.image.height, expiresAt: bytes.expiresAt)
        }
        return result
    }
    func cachedImage(at url: URL, pixels: Int) async -> ArtworkBitmap? {
        let key = Key(url: url, pixels: ArtworkDecodeSize.pixels(for: pixels))
        if let saved = cache.value(for: key) { return saved }
        let started = generation
        guard let bytes = await data.cachedImage(at: url), !Task.isCancelled else { return nil }
        do {
            let value = try bitmap(bytes, pixels: key.pixels)
            if started == generation { cache.insert(value, for: key, cost: value.image.bytesPerRow * value.image.height, expiresAt: value.expiresAt) }
            return value
        } catch { await data.discard(url); return nil }
    }
    private func bitmap(_ bytes: ArtworkData, pixels: Int) throws -> ArtworkBitmap {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnailOptions: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels]
        guard let source = CGImageSourceCreateWithData(bytes.data as CFData, options),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else { throw ArtworkError.invalidData }
        return ArtworkBitmap(image: image, expiresAt: bytes.expiresAt)
    }
    func keepCover(_ url: URL) async { await data.keep(url) }
    func clearMemory() async {
        generation &+= 1; cache.removeAll()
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
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var phase = AsyncImagePhase.empty
    @State private var loaded: LoadID?
    @State private var lastRetry = 0

    private struct LoadID: Hashable { let url: URL?; let pixels: Int; let retry: Int }
    private var id: LoadID {
        LoadID(url: url, pixels: ArtworkSizing.pixelLimit(points: Double(pointSize), scale: Double(displayScale)), retry: retryToken)
    }
    var body: some View {
        content(loaded == id ? phase : .empty)
            .task(id: id) {
                let requested = id
                let refresh = lastRetry != retryToken; lastRetry = retryToken
                // Lazy containers can restart a task for a retained cell. Keep
                // its decoded bitmap instead of flashing an empty placeholder.
                if !refresh, loaded == requested, phase.image != nil { return }
                loaded = requested; phase = .empty
                guard let url = requested.url else { return }
                if !refresh, let bitmap = await pipeline.cachedImage(at: url, pixels: requested.pixels) {
                    guard !Task.isCancelled, loaded == requested else { return }
                    var instant = Transaction(); instant.disablesAnimations = !animatesCachedImages
                    withTransaction(instant) { phase = .success(Image(decorative: bitmap.image, scale: displayScale)) }
                    if keepsArtwork { await pipeline.keepCover(url) }
                    return
                }
                do {
                    let bitmap = try await pipeline.image(at: url, pixels: requested.pixels, refresh: refresh)
                    guard !Task.isCancelled, loaded == requested else { return }
                    phase = .success(Image(decorative: bitmap.image, scale: displayScale))
                    // Library and saved-series covers: store the bytes just shown.
                    if keepsArtwork { await pipeline.keepCover(url) }
                } catch is CancellationError {} catch {
                    guard !Task.isCancelled, loaded == requested else { return }
                    phase = .failure(error)
                }
            }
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
