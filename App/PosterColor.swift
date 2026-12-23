import SwiftUI
import CoreGraphics
import AnimeCore

extension PosterAccent {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

enum PosterColor {
    static func accent(for anime: Anime) async -> PosterAccent {
        if let accent = PosterAccent(hex: anime.coverImage?.color) { return accent }
        guard let url = anime.coverURL else { return .fallback }
        return await ArtworkPipeline.shared.accent(at: url)
    }
    static func sample(_ image: CGImage) -> PosterAccent? {
        guard let bytes = pixels(image, size: 24) else { return nil }
        return average(bytes)
    }
    /// The colour a cover is remembered by, for series headers.
    static func dominant(_ image: CGImage) -> PosterAccent? { pixels(image, size: 32).flatMap(PosterAccent.dominant(rgba:)) }
    private static func pixels(_ image: CGImage, size: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return drawn ? bytes : nil
    }
    private static func average(_ bytes: [UInt8]) -> PosterAccent? {
        var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0
        for index in stride(from: 0, to: bytes.count, by: 4) where bytes[index + 3] > 200 {
            let r = Double(bytes[index]) / 255, g = Double(bytes[index + 1]) / 255, b = Double(bytes[index + 2]) / 255
            let amount = 0.3 + (max(r, g, b) - min(r, g, b)) * 2
            red += r * amount; green += g * amount; blue += b * amount; weight += amount
        }
        guard weight > 0 else { return nil }
        return PosterAccent(red: red / weight, green: green / weight, blue: blue / weight)
    }
}
