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
    struct Variant: Hashable, Sendable {
        let key: MangaImageKey
        let width: Int
    }
    private static let widths = [256, 512, 800, 1200, 1600]
    /// Covers only: decoded covers a view reads on its first frame, so a saved
    /// series that scrolls back shows its cover at once. Reader pages are large
    /// and stay in the bounded cache below.
    nonisolated let memory: DecodedImageMemory<Variant, MangaBitmap>?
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
        memory = coverArtwork ? DecodedImageMemory(countLimit: 400, maximumCost: 96_000_000, share: 40) : nil
    }

    private nonisolated func variant(for key: MangaImageKey, width: Int) -> Variant {
        Variant(key: key, width: Self.widths.first { $0 >= width } ?? 1600)
    }
    /// A cover already decoded at this width, without waiting.
    nonisolated func remembered(_ key: MangaImageKey, width: Int) -> MangaBitmap? {
        memory?.value(for: variant(for: key, width: width))
    }
    /// The cover at this width, or else at the nearest width already decoded,
    /// to show while the right size loads.
    nonisolated func rememberedAnySize(_ key: MangaImageKey, width: Int) -> MangaBitmap? {
        guard let memory else { return nil }
        let wanted = variant(for: key, width: width)
        if let exact = memory.value(for: wanted) { return exact }
        let others = Self.widths.filter { $0 != wanted.width }
            .sorted { abs($0 - wanted.width) == abs($1 - wanted.width) ? $0 > $1 : abs($0 - wanted.width) < abs($1 - wanted.width) }
        for other in others { if let value = memory.value(for: Variant(key: key, width: other)) { return value } }
        return nil
    }

    func image(key: MangaImageKey, width: Int, refresh: Bool = false, prefetch: Bool = false,
               loader: @escaping @Sendable () async throws -> Data) async throws -> MangaBitmap {
        let variant = variant(for: key, width: width)
        if refresh {
            generation &+= 1; bytes.remove(key); images.remove { $0.key == key }
            for width in Self.widths { memory?.remove(Variant(key: key, width: width)) }
        } else if let value = memory?.value(for: variant) ?? images.value(for: variant) { return value }
        let started = generation
        let data = try await sourceBytes(for: key, prefetch: prefetch, loader: loader)
        let bitmap = try await decodes.value(for: variant) { try await self.decode(data, variant: variant) }
        try Task.checkCancellation()
        if generation == started {
            if let cached = memory?.value(for: variant) ?? images.value(for: variant) { return cached }
            if let memory { memory.insert(bitmap, for: variant, cost: bitmap.cost) }
            else {
                images.insert(bitmap, for: variant, cost: bitmap.cost, expiresAt: Date().addingTimeInterval(lifetime),
                              retaining: prefetch ? Set(recentlyDisplayed) : [])
            }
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
    /// Covers decode in parallel on the shared thread pool. Reader pages decode
    /// one at a time on this actor, which bounds the memory a long strip needs.
    private func decode(_ data: Data, variant: Variant) async throws -> MangaBitmap {
        if memory != nil { return try await Self.decodedCover(data, width: variant.width) }
        return try Self.decoded(data, width: variant.width)
    }
    private static func decodedCover(_ data: Data, width: Int) async throws -> MangaBitmap {
        try decoded(data, width: width)
    }
    private static func decoded(_ data: Data, width variantWidth: Int) throws -> MangaBitmap {
        try Task.checkCancellation()
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0, width * height <= 100_000_000 else { throw ArtworkError.invalidData }
        // A tall strip must retain its aspect ratio. Bound bitmap area, rather
        // than shrinking its longest edge to a cover-sized thumbnail.
        let scale = min(1, Double(variantWidth) / width, sqrt(8_000_000 / (width * height)))
        let maxPixelSize = max(1, Int(ceil(max(width, height) * scale)))
        let thumbnail: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail as CFDictionary) else { throw ArtworkError.invalidData }
        try Task.checkCancellation()
        // Prepare long-strip slices while decoding. Scrolling should only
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
        generation &+= 1; bytes.removeAll(); images.removeAll(); recentlyDisplayed.removeAll(); memory?.removeAll()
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
    /// A screen outside a window (a touch-and-hold preview) can report no scale.
    private var pixelScale: CGFloat { scale.isFinite && scale > 0 ? scale : 2 }
    private var pixelWidth: Int {
        let pixels = width * pixelScale
        return pixels.isFinite && pixels > 0 ? Int(min(pixels, 4000)) : 0
    }
    /// The loaded cover, or one already decoded in memory, so a cover that
    /// scrolls back into view, or shows at another size, appears on its first frame.
    private var bitmap: MangaBitmap? {
        if let loaded, loaded.key == key { return loaded.bitmap }
        return MangaImagePipeline.covers.rememberedAnySize(key, width: pixelWidth)
    }
    @AppStorage(MangaAnimation.enabledKey) private var animatedImages = true
    private var image: SourceMangaImage { SourceMangaImage(index: 0, imageURL: title.coverAddress) }
    private var key: MangaImageKey { MangaImageKey(source: title.source.id, version: extensions.searchRevision(title.source), page: image) }
    var body: some View {
        GeometryReader { geometry in
            Group {
                if let bitmap, let animation = bitmap.animation, animatedImages {
                    MangaAnimatedImage(still: bitmap.image, animation: animation)
                } else if let bitmap { Image(decorative: bitmap.image, scale: pixelScale).resizable().scaledToFill() }
                else {
                    LinearGradient(colors: [Color(red: 0.19, green: 0.23, blue: 0.37), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay { Image(systemName: "book.closed").font(.system(size: max(18, geometry.size.width * 0.18))).foregroundStyle(.white.opacity(0.35)) }
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.accessibilityHidden(true)
            .task(id: key) {
                guard loaded?.key != key else { return }
                let request = image, source = title.source, requested = key, store = extensions, keep = keepsArtwork
                let cover = SourceCoverStore(source: source.id, title: title.manga.url, address: request.imageURL)
                if let remembered = MangaImagePipeline.covers.remembered(requested, width: pixelWidth) {
                    loaded = (requested, remembered)
                    if keep { await cover.keep(MangaImagePipeline.covers.cachedBytes(for: requested)) }
                    return
                }
                loaded = nil
                guard !request.imageURL.isEmpty else { return }
                do {
                    let value = try await MangaImagePipeline.covers.image(key: requested, width: pixelWidth) {
                        try await cover.load(keep: keep) {
                            try await MangaRuntime.$quietSourceLoad.withValue(true) { try await store.imageData(source, image: request) }
                        }
                    }
                    guard !Task.isCancelled, requested == key else { return }; loaded = (requested, value)
                    if keep { await cover.keep(MangaImagePipeline.covers.cachedBytes(for: requested)) }
                } catch {}
            }
            // Lazy grids keep their cells; let an off-screen cover's bitmap go.
            // The decoded memory above brings it back on the next frame.
            .onDisappear { loaded = nil }
    }
}

extension MangaCover {
    /// A title's cover at a small size, from memory, the device or its source,
    /// joining a download the page already started.
    @MainActor static func bitmap(for title: MangaTitleReference, extensions: MangaExtensionStore, width: Int = 256) async -> MangaBitmap? {
        let image = SourceMangaImage(index: 0, imageURL: title.coverAddress), source = title.source
        guard !image.imageURL.isEmpty else { return nil }
        let key = MangaImageKey(source: source.id, version: extensions.searchRevision(source), page: image)
        if let known = MangaImagePipeline.covers.rememberedAnySize(key, width: width) { return known }
        let cover = SourceCoverStore(source: source.id, title: title.manga.url, address: image.imageURL)
        return try? await MangaImagePipeline.covers.image(key: key, width: width) {
            try await cover.load(keep: false) {
                try await MangaRuntime.$quietSourceLoad.withValue(true) { try await extensions.imageData(source, image: image) }
            }
        }
    }
}

extension MangaTitleReference {
    /// The cover's full address, resolved against the source's site. Empty when there is none.
    var coverAddress: String {
        let raw = manga.thumbnailURL
        guard !raw.isEmpty else { return "" }
        return URL(string: raw, relativeTo: URL(string: source.homeURL))?.absoluteURL.absoluteString ?? ""
    }
}

/// A saved source title's cover on the device, kept under the title so it
/// survives a change of address. The record names the address the kept bytes
/// came from: a new address loads the new cover, and the kept one still shows
/// while the source cannot be reached.
struct SourceCoverStore: Sendable {
    let source: String
    let title: String
    let address: String
    private var titleKey: String { CoverArchive.key(source: source, title: title) }
    /// Covers kept before titles had their own key.
    private var addressKey: String { CoverArchive.key(source: source, imageURL: address) }

    func load(keep: Bool, archive: CoverArchive = .shared, download: @Sendable () async throws -> Data) async throws -> Data {
        if await archive.record(for: titleKey)?.origin == address, let saved = await archive.data(for: titleKey) { return saved }
        if let saved = await archive.data(for: addressKey) {
            if keep {
                await archive.store(saved, for: titleKey, record: CoverRecord(origin: address))
                await archive.remove(addressKey)
            }
            return saved
        }
        do {
            let data = try await download()
            if keep { await archive.store(data, for: titleKey, record: CoverRecord(origin: address, checkedAt: Date())) }
            return data
        } catch {
            // Offline, or the source cannot be reached: the cover kept for this title still shows.
            if !(error is CancellationError), let saved = await archive.data(for: titleKey) { return saved }
            throw error
        }
    }
    /// Keep bytes just shown, unless this address is already kept.
    func keep(_ data: Data?, archive: CoverArchive = .shared) async {
        guard let data, await archive.record(for: titleKey)?.origin != address else { return }
        // The kept cover shown in place of an unreachable new address is not that address's cover.
        if await archive.data(for: titleKey) == data { return }
        await archive.store(data, for: titleKey, record: CoverRecord(origin: address, checkedAt: Date()))
    }
    /// True when the current address is kept on the device.
    func isKept(archive: CoverArchive = .shared) async -> Bool {
        await archive.record(for: titleKey)?.origin == address
    }
    /// Where the cover kept for this title came from, or nil when none is kept.
    /// Changes when a new cover replaces it, without reading the picture.
    func keptOrigin(archive: CoverArchive = .shared) async -> String? {
        if let record = await archive.record(for: titleKey) { return record.origin ?? "kept" }
        return await archive.contains(addressKey) ? "address|" + address : nil
    }
    /// The cover kept for this title, from the device only.
    func keptData(archive: CoverArchive = .shared) async -> Data? {
        if let data = await archive.data(for: titleKey) { return data }
        return await archive.data(for: addressKey)
    }
}
