import SwiftUI
import ImageIO
import AnimeCore

struct MangaBitmap: @unchecked Sendable {
    let image: CGImage
    let tiles: [CGImage]
    /// Set for GIF, animated WebP, APNG and HEIC sequences; `image` is frame 0.
    var animation: MangaAnimation? = nil
    var ratio: Double { Double(image.height) / Double(image.width) }
    var cost: Int { image.bytesPerRow * image.height + (animation?.memoryCost ?? 0) }
}

struct MangaImageKey: Hashable, Sendable {
    let source: String
    let version: String
    let page: SourceMangaImage
}

/// Reader images never enter the anime artwork/account caches. Decode work is
/// off-main, with separate bounded byte/bitmap caches and cancellation coalescing.
actor MangaImagePipeline {
    static let shared = MangaImagePipeline()
    static let covers = MangaImagePipeline(coverArtwork: true)
    private let lifetime: TimeInterval
    private struct Variant: Hashable, Sendable {
        let key: MangaImageKey
        let width: Int
    }
    private var bytes: BoundedCache<MangaImageKey, Data>
    private var images: BoundedCache<Variant, MangaBitmap>
    private let downloads = RequestCoalescer<MangaImageKey, Data>()
    private let decodes = RequestCoalescer<Variant, MangaBitmap>()
    private var generation: UInt64 = 0
    private var recentlyDisplayed: [Variant] = []
    init(coverArtwork: Bool = false) {
        lifetime = coverArtwork ? 1800 : 300
        bytes = .init(maximumCount: coverArtwork ? 256 : 64, maximumCost: coverArtwork ? 24_000_000 : 32_000_000)
        images = .init(maximumCount: coverArtwork ? 160 : 32, maximumCost: coverArtwork ? 32_000_000 : 64_000_000)
    }

    private func variant(for key: MangaImageKey, width: Int) -> Variant {
        Variant(key: key, width: [256, 512, 800, 1200, 1600].first { $0 >= width } ?? 1600)
    }

    func image(key: MangaImageKey, width: Int, refresh: Bool = false, prefetch: Bool = false,
               loader: @escaping @Sendable () async throws -> Data) async throws -> MangaBitmap {
        let variant = variant(for: key, width: width)
        if refresh {
            generation &+= 1; bytes.remove(key); images.remove { $0.key == key }
        } else if let value = images.value(for: variant) { return value }
        let started = generation
        let data = try await sourceBytes(for: key, prefetch: prefetch, loader: loader)
        let bitmap = try await decodes.value(for: variant) { try await self.decode(data, variant: variant) }
        try Task.checkCancellation()
        if generation == started {
            if let cached = images.value(for: variant) { return cached }
            images.insert(bitmap, for: variant, cost: bitmap.cost, expiresAt: Date().addingTimeInterval(lifetime),
                          retaining: prefetch ? Set(recentlyDisplayed) : [])
        }
        return bitmap
    }

    /// Keep nearby pages decoded and more distant pages ready in the download
    /// cache. Both use the same download as a foreground reader request.
    func prefetchBytes(for key: MangaImageKey, loader: @escaping @Sendable () async throws -> Data) async throws {
        _ = try await sourceBytes(for: key, prefetch: true, loader: loader)
    }

    func didDisplay(_ key: MangaImageKey, width: Int) {
        let variant = variant(for: key, width: width)
        recentlyDisplayed.removeAll { $0.key == key }
        recentlyDisplayed.insert(variant, at: 0)
        if recentlyDisplayed.count > 3 { recentlyDisplayed.removeLast() }
        _ = images.value(for: variant)
        _ = bytes.value(for: key)
    }

    private func sourceBytes(for key: MangaImageKey, prefetch: Bool, loader: @escaping @Sendable () async throws -> Data) async throws -> Data {
        if let cached = bytes.value(for: key) { return cached }
        let started = generation
        let data = try await downloads.value(for: key, operation: loader)
        try Task.checkCancellation()
        guard !data.isEmpty, data.count <= 16_000_000 else { throw ArtworkError.tooLarge }
        if generation == started {
            if let cached = bytes.value(for: key) { return cached }
            bytes.insert(data, for: key, cost: data.count, expiresAt: Date().addingTimeInterval(lifetime),
                         retaining: prefetch ? Set(recentlyDisplayed.map(\.key)) : [])
        }
        return data
    }
    private func decode(_ data: Data, variant: Variant) throws -> MangaBitmap {
        try Task.checkCancellation()
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0, width * height <= 100_000_000 else { throw ArtworkError.invalidData }
        // A tall strip must retain its aspect ratio. Bound bitmap area, rather
        // than shrinking its longest edge to a cover-sized thumbnail.
        let scale = min(1, Double(variant.width) / width, sqrt(8_000_000 / (width * height)))
        let maxPixelSize = max(1, Int(ceil(max(width, height) * scale)))
        let thumbnail: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail as CFDictionary) else { throw ArtworkError.invalidData }
        try Task.checkCancellation()
        // Prepare long-strip slices on this actor too. Scrolling should only
        // attach the already decoded tiles that are near the viewport.
        var tiles: [CGImage] = []
        for y in stride(from: 0, to: image.height, by: 2048) {
            try Task.checkCancellation()
            let height = min(2048, image.height - y)
            guard let tile = image.cropping(to: CGRect(x: 0, y: CGFloat(y), width: CGFloat(image.width), height: CGFloat(height))) else {
                throw ArtworkError.invalidData
            }
            tiles.append(tile)
        }
        // Later frames decode on demand at the same size as frame 0.
        let animation = MangaAnimation(source: source, maxPixelSize: maxPixelSize, first: image)
        return MangaBitmap(image: image, tiles: tiles, animation: animation)
    }
    /// Downloaded bytes still in memory, so a cover just shown can be kept on the device.
    func cachedBytes(for key: MangaImageKey) -> Data? { bytes.value(for: key) }
    func clearMemory() {
        generation &+= 1; bytes.removeAll(); images.removeAll(); recentlyDisplayed.removeAll()
    }
}

@MainActor
struct MangaCover: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    let title: MangaTitleReference
    var width: CGFloat = 180
    @Environment(\.displayScale) private var scale
    @Environment(\.keepsArtwork) private var keepsArtwork
    @State private var loaded: (key: MangaImageKey, bitmap: MangaBitmap)?
    private var bitmap: MangaBitmap? { loaded?.key == key ? loaded?.bitmap : nil }
    @AppStorage(MangaAnimation.enabledKey) private var animatedImages = true
    private var image: SourceMangaImage {
        let raw = title.manga.thumbnailURL
        let url = URL(string: raw, relativeTo: URL(string: title.source.homeURL))?.absoluteURL.absoluteString ?? ""
        return SourceMangaImage(index: 0, imageURL: raw.isEmpty ? "" : url)
    }
    private var key: MangaImageKey { MangaImageKey(source: title.source.id, version: extensions.searchRevision(title.source), page: image) }
    var body: some View {
        GeometryReader { geometry in
            Group {
                if let bitmap, let animation = bitmap.animation, animatedImages {
                    MangaAnimatedImage(still: bitmap.image, animation: animation)
                } else if let bitmap { Image(decorative: bitmap.image, scale: scale).resizable().scaledToFill() }
                else {
                    LinearGradient(colors: [Color(red: 0.19, green: 0.23, blue: 0.37), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay { Image(systemName: "book.closed").font(.system(size: max(18, geometry.size.width * 0.18))).foregroundStyle(.white.opacity(0.35)) }
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.accessibilityHidden(true)
            .task(id: key) {
                guard loaded?.key != key else { return }
                loaded = nil
                guard !image.imageURL.isEmpty else { return }
                let request = image, source = title.source, requested = key, store = extensions, keep = keepsArtwork
                // Saved-series covers are kept on the device under the source and
                // address, so they show offline and without asking the extension again.
                let archiveKey = CoverArchive.key(source: source.id, imageURL: request.imageURL)
                do {
                    let value = try await MangaImagePipeline.covers.image(key: requested, width: Int(width * scale)) {
                        if let saved = await CoverArchive.shared.data(for: archiveKey) { return saved }
                        let data = try await MangaRuntime.$quietSourceLoad.withValue(true) {
                            try await store.imageData(source, image: request)
                        }
                        if keep { await CoverArchive.shared.store(data, for: archiveKey) }
                        return data
                    }
                    guard !Task.isCancelled, requested == key else { return }; loaded = (requested, value)
                    if keep {
                        let kept = await CoverArchive.shared.contains(archiveKey)
                        if !kept, let data = await MangaImagePipeline.covers.cachedBytes(for: requested) {
                            await CoverArchive.shared.store(data, for: archiveKey)
                        }
                    }
                } catch {}
            }
            .onDisappear { loaded = nil }
    }
}
