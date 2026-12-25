import SwiftUI
import AnimeCore

enum HomeArtworkSize: String, CaseIterable, Identifiable {
    case standard, large, extraLarge
    static let storageKey = "home.ipadArtworkSize.v1"
    var id: String { rawValue }
    var title: String {
        switch self { case .standard: return "Standard"; case .large: return "Large"; case .extraLarge: return "Extra large" }
    }
    var factor: CGFloat {
        switch self { case .standard: return 0; case .large: return 1; case .extraLarge: return 1.3 }
    }
}

/// The Home column supplies its actual width, including Split View and Stage Manager.
/// Narrow panes retain compact cards; tablet artwork grows without scaling the whole UI.
struct HomeVisualMetrics {
    private let strength: CGFloat
    /// The space this widget has, or zero before it is known.
    let width: CGFloat
    /// Another widget stands beside it on the same line.
    let shared: Bool
    private let isPad: Bool
    private let artworkSize: HomeArtworkSize
    init(isPad: Bool = false, availableWidth: CGFloat = 0, artworkSize: HomeArtworkSize = .large, shared: Bool = false) {
        width = availableWidth; self.isPad = isPad; self.artworkSize = artworkSize; self.shared = shared
        strength = isPad ? min(1, max(0, (availableWidth - 380) / 300)) * artworkSize.factor : 0
    }
    /// The same choices for a widget sharing its line.
    func fitting(_ width: CGFloat) -> HomeVisualMetrics { HomeVisualMetrics(isPad: isPad, availableWidth: width, artworkSize: artworkSize, shared: true) }
    func value(_ compact: CGFloat, _ enlarged: CGFloat) -> CGFloat { compact + (enlarged - compact) * strength }
    var enlarged: Bool { strength >= 0.5 }
    var actionTextFont: Font { enlarged ? .subheadline.weight(.semibold) : .caption.weight(.semibold) }
    var communityCover: CGFloat { value(56, 84) }
    var newsBannerHeight: CGFloat { value(226, 290) }
}

private struct HomeVisualMetricsKey: EnvironmentKey {
    static let defaultValue = HomeVisualMetrics()
}

extension EnvironmentValues {
    var homeVisuals: HomeVisualMetrics {
        get { self[HomeVisualMetricsKey.self] }
        set { self[HomeVisualMetricsKey.self] = newValue }
    }
}

private struct HomeWidgetLayoutKey: EnvironmentKey { static let defaultValue = HomeWidgetLayout.banner }
extension EnvironmentValues {
    var homeWidgetLayout: HomeWidgetLayout {
        get { self[HomeWidgetLayoutKey.self] }
        set { self[HomeWidgetLayoutKey.self] = newValue }
    }
}
