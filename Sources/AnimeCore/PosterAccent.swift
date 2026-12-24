import Foundation

/// Poster-derived RGB, independent of UIKit so color parsing and contrast stay testable.
public struct PosterAccent: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public static let fallback = Self(red: 0.12, green: 0.17, blue: 0.23)
    public init(red: Double, green: Double, blue: Double) {
        self.red = red.isFinite ? min(1, max(0, red)) : 0.12
        self.green = green.isFinite ? min(1, max(0, green)) : 0.17
        self.blue = blue.isFinite ? min(1, max(0, blue)) : 0.23
    }
    public init?(hex: String?) {
        guard var text = hex?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy({ $0.isHexDigit }), let number = UInt32(text, radix: 16) else { return nil }
        self.init(red: Double((number >> 16) & 255) / 255, green: Double((number >> 8) & 255) / 255, blue: Double(number & 255) / 255)
    }
    public var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return linear(red) * 0.2126 + linear(green) * 0.7152 + linear(blue) * 0.0722
    }
    /// Preserve the actual hue while keeping white foreground text above 4.5:1 contrast.
    public var backdrop: Self {
        var result = Self(red: red * 0.70 + 0.025, green: green * 0.70 + 0.025, blue: blue * 0.70 + 0.025)
        while result.luminance > 0.16 {
            result = Self(red: result.red * 0.94, green: result.green * 0.94, blue: result.blue * 0.94)
        }
        return result
    }
}

extension PosterAccent {
    /// The colour a cover is remembered by: the strongest hue among its vivid
    /// pixels, rather than the average of all of them, which turns to grey-brown.
    /// `rgba` is four bytes per pixel. Nil when nothing in it is opaque.
    public static func dominant(rgba: [UInt8]) -> PosterAccent? {
        struct Bucket { var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0 }
        let count = 12
        var hues = [Bucket](repeating: Bucket(), count: count), all = Bucket()
        for index in stride(from: 0, to: rgba.count - 3, by: 4) where rgba[index + 3] > 200 {
            let r = Double(rgba[index]) / 255, g = Double(rgba[index + 1]) / 255, b = Double(rgba[index + 2]) / 255
            let top = max(r, g, b), spread = top - min(r, g, b)
            all.red += r; all.green += g; all.blue += b; all.weight += 1
            guard top > 0.15, spread / top > 0.25 else { continue }
            var hue: Double
            if top == r { hue = (g - b) / spread } else if top == g { hue = (b - r) / spread + 2 } else { hue = (r - g) / spread + 4 }
            if hue < 0 { hue += 6 }
            let slot = Int((hue / 6 * Double(count)).rounded()) % count, weight = spread
            hues[slot].red += r * weight; hues[slot].green += g * weight; hues[slot].blue += b * weight; hues[slot].weight += weight
        }
        guard all.weight > 0 else { return nil }
        // A few coloured specks on a black-and-white cover don't name it.
        let strongest = hues.max { $0.weight < $1.weight }!
        let chosen = strongest.weight / all.weight > 0.02 ? strongest : all
        return PosterAccent(red: chosen.red / chosen.weight, green: chosen.green / chosen.weight, blue: chosen.blue / chosen.weight)
    }

    /// The colour behind a series header. Dark enough for white text in the dark
    /// appearance, and pale enough for black text in the light one, with room
    /// for softer secondary text in both.
    public func headerTint(dark: Bool) -> PosterAccent {
        var result = self
        for _ in 0..<80 {
            let light = result.luminance
            if dark ? light <= 0.085 : light >= 0.60 { break }
            result = dark
                ? PosterAccent(red: result.red * 0.94, green: result.green * 0.94, blue: result.blue * 0.94)
                : PosterAccent(red: result.red + (1 - result.red) * 0.08, green: result.green + (1 - result.green) * 0.08,
                               blue: result.blue + (1 - result.blue) * 0.08)
        }
        return result
    }

    /// The colour a whole page takes from the picture on top of it: the picture's
    /// hue, close to black in the dark appearance and close to white in the light
    /// one, so every text colour keeps its contrast.
    public func pageTint(dark: Bool) -> PosterAccent {
        var result = self
        for _ in 0..<120 {
            let light = result.luminance
            if dark ? light <= 0.011 : light >= 0.80 { break }
            result = dark
                ? PosterAccent(red: result.red * 0.95, green: result.green * 0.95, blue: result.blue * 0.95)
                : PosterAccent(red: result.red + (1 - result.red) * 0.06, green: result.green + (1 - result.green) * 0.06,
                               blue: result.blue + (1 - result.blue) * 0.06)
        }
        return result
    }

    public var hex: String {
        String(format: "%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }
}
