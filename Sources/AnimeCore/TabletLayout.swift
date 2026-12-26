import Foundation

/// Which device's pages the app shows. Each device starts with its own and can
/// use the other one's. Never synced: an iPhone and an iPad would undo each other.
public enum DeviceView: String, CaseIterable, Sendable {
    case phone, tablet
    public static let storageKey = "display.view.v1"
    public init(saved: String?, isTablet: Bool) { self = saved.flatMap(Self.init(rawValue:)) ?? (isTablet ? .tablet : .phone) }
}

/// How My Library is laid out, whichever view the rest of the app uses.
public enum LibraryLook: String, CaseIterable, Sendable {
    /// The one that belongs to the view.
    case matching
    /// A shelf for each list, as on iPhone.
    case shelves
    /// Covers from edge to edge, as on iPad.
    case wall
    public static let storageKey = "library.look.v1"
    public init(saved: String?) { self = saved.flatMap(Self.init(rawValue:)) ?? .matching }
    public func usesShelves(in view: DeviceView) -> Bool { self == .shelves || (self == .matching && view == .phone) }
}

/// Which device's Manga & Novels page Explore shows, whichever view the rest of the app uses.
public enum ReadingPageLook: String, CaseIterable, Sendable {
    /// The one that belongs to the view.
    case matching
    /// Formats on top, then stacks, sources, picks and MangaBaka's lists.
    case phone
    /// One large picture on top.
    case tablet
    public static let storageKey = "explore.reading.look.v1"
    public init(saved: String?) { self = saved.flatMap(Self.init(rawValue:)) ?? .matching }
    public func shown(in view: DeviceView) -> DeviceView {
        switch self { case .matching: return view; case .phone: return .phone; case .tablet: return .tablet }
    }
}

/// Where an iPad's navigation stands, and whether pages stand side by side.
public enum TabletLayout: String, CaseIterable, Sendable {
    /// Tabs at the top.
    case fullWidth
    /// Tabs at the top, with a list beside what was opened from it.
    case sideBySide
    /// Navigation on the left side.
    case sidebar
    public static let preferenceKey = "display.ipad.layout.v2"
    /// Up to build 247, when the left side was what everyone started with.
    static let earlierKey = "display.ipad.layout"

    public init(preference: String?) { self = preference.flatMap(Self.init(rawValue:)) ?? .fullWidth }

    /// The saved layout. Side-by-side pages carry over from earlier builds; the
    /// left side has to be chosen, because the app used to choose it itself.
    public static func current(_ defaults: UserDefaults) -> TabletLayout {
        if defaults.string(forKey: preferenceKey) == nil, defaults.string(forKey: earlierKey) == Self.sideBySide.rawValue {
            defaults.set(Self.sideBySide.rawValue, forKey: preferenceKey)
        }
        return TabletLayout(preference: defaults.string(forKey: preferenceKey))
    }

    /// Favor the catalog over an oversized detail pane. The native split view
    /// still adapts/collapses for compact windows without changing this choice.
    public static func browseWidth(windowWidth: Double) -> Double {
        guard windowWidth.isFinite, windowWidth > 0 else { return 560 }
        return min(820, max(480, windowWidth * 0.60))
    }
}
