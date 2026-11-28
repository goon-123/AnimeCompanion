import SwiftUI
import AnimeCore

/// Display branding is separate from persistence, bundle IDs and URL schemes so
/// this release updates existing installations without losing their saved data.
enum AniNextBrand {
    static let background = Color(uiColor: Theme.uiColor(ThemeRGB(hex: AniNextPalette.plum)!))
}
