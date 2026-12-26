import SwiftUI
import UIKit
import AnimeCore

/// Shared, semantic colors keep browsing, reading and provider screens coherent.
enum Theme {
    static var accent: Color { ThemeSelection.shared.colors.accent }
    static var background: Color { ThemeSelection.shared.colors.background }
    static var surface: Color { ThemeSelection.shared.colors.surface }
    static var onAccent: Color { ThemeSelection.shared.colors.onAccent }
    static func uiColor(_ rgb: ThemeRGB) -> UIColor { UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1) }
    static let secondarySurface = Color(uiColor: .tertiarySystemFill)
    static let border = Color.primary.opacity(0.08)
    static let highlight = adaptive(light: UIColor(red: 0.55, green: 0.32, blue: 0.01, alpha: 1), dark: .systemYellow)
    static let radius: CGFloat = 18
    static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static func scheme(_ preference: String) -> ColorScheme? {
        switch AppAppearance(rawValue: preference) ?? .system { case .system: return nil; case .light: return .light; case .dark: return .dark }
    }
}

struct CompanionPanel: ViewModifier {
    @Environment(\.panelFill) private var fill
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(padding).background(fill ?? Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay { RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.border, lineWidth: 1).allowsHitTesting(false) }
    }
}
extension View { func companionPanel(padding: CGFloat = 16) -> some View { modifier(CompanionPanel(padding: padding)) } }

struct CompanionSectionHeading: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One filter chip for the whole app: Library status tabs, the All tab,
/// Saved series and Explore's See all filters share this look.
struct CompanionFilterChip: View {
    let title: String
    let selected: Bool
    /// A list-status filter shows its status colour as a dot before the name.
    var tone: TrackingStatusTone? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            CompanionFilterChipLabel(title: title, selected: selected, tone: tone)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The chip's look on its own, for chips that open a menu of choices.
struct CompanionFilterChipLabel: View {
    let title: String
    let selected: Bool
    var tone: TrackingStatusTone? = nil
    /// Menus add a small chevron so the chip reads as a list of choices.
    var opensMenu = false
    var body: some View {
        HStack(spacing: 7) {
            if let tone { TrackingStatusDot(tone: tone) }
            Text(title).lineLimit(1)
            if opensMenu { Image(systemName: "chevron.down").font(.caption2.weight(.bold)).accessibilityHidden(true) }
        }.font(.subheadline.weight(selected ? .semibold : .medium))
            .padding(.horizontal, 15).frame(minHeight: 44)
            .foregroundStyle(selected ? Theme.accent : Color.secondary)
            .background(selected ? Theme.accent.opacity(0.12) : Theme.surface, in: Capsule())
            .overlay { Capsule().stroke(selected ? Theme.accent.opacity(0.25) : Theme.border) }
            .contentShape(Capsule())
    }
}

struct CompanionSearchLink: View {
    @Environment(\.homeVisuals) private var visuals
    var body: some View {
        NavigationLink(value: ExploreSearchRoute(scope: .catalogs)) {
            HStack(spacing: 11) {
                Image(systemName: "magnifyingglass").font(visuals.enlarged ? .title2 : .subheadline).foregroundStyle(Theme.accent)
                Text("Search anime, manga & novels").foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }.font(.subheadline).padding(.horizontal, 15).frame(minHeight: 44)
                .background(Theme.surface, in: Capsule())
                .overlay { Capsule().stroke(Theme.border) }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// The reader canvas owns its chosen background; its controls stay legible in
/// light or dark app appearance without adding blur work to scrolling.
extension View {
    func readerControlSurface<S: Shape>(in shape: S) -> some View {
        background(Color(white: 0.10).opacity(0.97), in: shape)
            .overlay { shape.stroke(Color.white.opacity(0.12), lineWidth: 1).allowsHitTesting(false) }
    }
}
