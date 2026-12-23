import Foundation
import ImageIO
import CoreGraphics
import AnimeCore

/// Cover fingerprints of saved series, made from covers already kept on the
/// device, so cover similarity costs no network requests. A cover that isn't
/// kept yet is fingerprinted once it is; a replaced cover is done again.
actor CoverFingerprints {
    static let shared = CoverFingerprints()

    private struct Entry: Codable {
        /// Where the kept cover came from when it was fingerprinted.
        let origin: String
        /// The hash in hexadecimal; nil for a picture too plain to compare.
        let hash: String?
    }
    private let file: URL
    private var entries: [String: Entry]?
    private var pendingSave = false

    init(file: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        .appendingPathComponent("cover-fingerprints.json")) {
        self.file = file
    }

    /// Fingerprints already made for these saved titles.
    func known(_ ids: [String]) -> [String: UInt64] {
        let entries = loaded()
        return Dictionary(ids.compactMap { id in entries[id]?.hash.flatMap { UInt64($0, radix: 16) }.map { (id, $0) } },
                          uniquingKeysWith: { first, _ in first })
    }

    /// Fingerprints kept covers that have none yet, up to `limit` of them.
    /// `examined` is how many titles from the start were looked at, so the
    /// next batch starts after them; it is zero once there are none left.
    func compute(_ titles: ArraySlice<MangaTitleReference>, limit: Int = 60) async -> (hashes: [String: UInt64], examined: Int) {
        var entries = loaded()
        var hashes: [String: UInt64] = [:]
        var processed = 0, examined = 0
        for title in titles {
            guard processed < limit, !Task.isCancelled else { break }
            examined += 1
            let store = SourceCoverStore(source: title.source.id, title: title.manga.url, address: title.coverAddress)
            guard let origin = await store.keptOrigin(), entries[title.id]?.origin != origin else { continue }
            processed += 1
            let hash = await store.keptData().flatMap(Self.hash)
            entries[title.id] = Entry(origin: origin, hash: hash.map { String($0, radix: 16) })
            if let hash { hashes[title.id] = hash }
        }
        self.entries = entries
        if processed > 0 { save() }
        return (hashes, examined)
    }

    /// The fingerprint of a cover's bytes: a small grayscale copy, hashed.
    static func hash(_ data: Data) -> UInt64? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnail: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                          kCGImageSourceCreateThumbnailWithTransform: true,
                                          kCGImageSourceThumbnailMaxPixelSize: 128]
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail as CFDictionary) else { return nil }
        return hash(image: image)
    }

    /// The fingerprint of a decoded picture.
    static func hash(image: CGImage) -> UInt64? {
        let width = 36, height = 54
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            // Transparent parts count as white, as on a page.
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        return CoverHash.make(luminance: pixels, width: width, height: height)
    }

    private func loaded() -> [String: Entry] {
        if let entries { return entries }
        let value = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        entries = value
        return value
    }

    /// Writes after a short pause, so a run of batches writes once.
    private func save() {
        guard !pendingSave else { return }
        pendingSave = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            self.write()
        }
    }

    private func write() {
        pendingSave = false
        guard let entries, let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

extension CoverFingerprints {
    /// The fingerprint of a title's cover from bytes already on the device:
    /// the cover just shown on its page, or one kept earlier. Never downloads.
    @MainActor
    static func ofShownCover(_ title: MangaTitleReference, extensions: MangaExtensionStore) async -> UInt64? {
        let address = title.coverAddress
        guard !address.isEmpty else { return nil }
        let key = MangaImageKey(source: title.source.id, version: extensions.searchRevision(title.source),
                                page: SourceMangaImage(index: 0, imageURL: address))
        var data = await MangaImagePipeline.covers.cachedBytes(for: key)
        if data == nil { data = await SourceCoverStore(source: title.source.id, title: title.manga.url, address: address).keptData() }
        guard let data else { return nil }
        return await Task.detached(priority: .userInitiated) { CoverFingerprints.hash(data) }.value
    }
}
