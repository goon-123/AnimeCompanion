import SwiftUI
import UIKit
import AnimeCore

/// The one place list-status colours and icons are defined. Watching and
/// reading are yellow, completed green and dropped red, in Explore, search,
/// My Library and series details alike. Light-mode shades are darkened so
/// small text stays readable on white; dark mode uses the system colours.
extension TrackingStatusTone {
    var color: Color {
        switch self {
        case .active, .repeating: return StatusPalette.yellow
        case .planned: return StatusPalette.blue
        case .paused: return StatusPalette.orange
        case .completed: return StatusPalette.green
        case .dropped: return StatusPalette.red
        case .untracked: return .secondary
        }
    }

    /// `reading` swaps the play symbol for a book for manga and novels.
    func symbol(reading: Bool = false) -> String {
        switch self {
        case .active: return reading ? "book.circle.fill" : "play.circle.fill"
        case .repeating: return "arrow.counterclockwise.circle.fill"
        case .planned: return "bookmark.fill"
        case .paused: return "pause.circle.fill"
        case .completed: return "checkmark.circle.fill"
        case .dropped: return "xmark.circle.fill"
        case .untracked: return "books.vertical"
        }
    }
}

enum StatusPalette {
    static let yellow = Theme.adaptive(light: UIColor(red: 0.52, green: 0.40, blue: 0.0, alpha: 1), dark: .systemYellow)
    static let green = Theme.adaptive(light: UIColor(red: 0.09, green: 0.47, blue: 0.20, alpha: 1), dark: .systemGreen)
    static let red = Theme.adaptive(light: UIColor(red: 0.78, green: 0.13, blue: 0.13, alpha: 1), dark: .systemRed)
    static let orange = Theme.adaptive(light: UIColor(red: 0.72, green: 0.33, blue: 0.0, alpha: 1), dark: .systemOrange)
    static let blue = Theme.adaptive(light: UIColor(red: 0.12, green: 0.37, blue: 0.75, alpha: 1), dark: .systemBlue)
}

/// A list status as a small tinted pill: the same look on every card.
struct TrackingStatusBadge: View {
    let tone: TrackingStatusTone
    let label: String
    var reading = false
    var identifier: String? = nil

    var body: some View {
        // The label keeps its own identifier: UI tests read it as static text.
        HStack(spacing: 4) {
            Image(systemName: tone.symbol(reading: reading)).accessibilityHidden(true)
            Text(label).lineLimit(1).accessibilityIdentifier(identifier ?? "tracking-status-badge")
        }.font(.caption2.weight(.medium)).foregroundStyle(tone.color)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(tone.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
    }
}

/// The status of an AniList entry, for library cards and series details.
struct AnimeListStatusBadge: View {
    let entry: LibraryEntry
    var identifier: String? = nil
    var body: some View {
        TrackingStatusBadge(tone: TrackingStatusTone(entry.status), label: entry.status?.label ?? "In library", identifier: identifier)
    }
}

/// A coloured dot before a status filter's name, so the palette reads the same in filters.
struct TrackingStatusDot: View {
    let tone: TrackingStatusTone
    var body: some View {
        Circle().fill(tone.color).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

/// Library cards show their list status when the visible list spans several
/// statuses (the All filter). A list filtered to one status leaves it out.
private struct ShowsListStatusKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var showsListStatus: Bool {
        get { self[ShowsListStatusKey.self] }
        set { self[ShowsListStatusKey.self] = newValue }
    }
}
