import SwiftUI
import AnimeCore

/// The one place publication status colours and icons are defined. They differ
/// from `TrackingStatusTone`, which colours the person's own reading status.
extension PublicationStatus {
    var color: Color {
        switch self {
        case .ongoing: return .mint
        case .completed, .publishingFinished: return StatusPalette.blue
        case .hiatus: return StatusPalette.orange
        case .cancelled: return StatusPalette.red
        case .upcoming: return .purple
        case .licensed, .unknown: return .secondary
        }
    }
    var symbol: String {
        switch self {
        case .ongoing: return "dot.radiowaves.left.and.right"
        case .completed, .publishingFinished: return "checkmark.circle"
        case .hiatus: return "pause.circle"
        case .cancelled: return "xmark.circle"
        case .upcoming: return "calendar.badge.clock"
        case .licensed: return "checkmark.seal"
        case .unknown: return "questionmark.circle"
        }
    }
}

/// A series' publication status in words, in its colour.
struct PublicationStatusLabel: View {
    let status: PublicationStatus
    var body: some View {
        Text(status.label).lineLimit(1).foregroundStyle(status.color)
            .accessibilityLabel("Publication status: " + status.label)
    }
}

/// "Comix · Completed": a series' source and its publication status.
struct SourceStatusLine: View {
    let source: String
    let status: PublicationStatus
    var body: some View {
        (Text(source).foregroundStyle(.secondary) + Text(" · ").foregroundStyle(.tertiary) + Text(status.label).foregroundStyle(status.color))
            .font(.caption).lineLimit(1)
            .accessibilityLabel("\(source), publication status: \(status.label)")
            .accessibilityIdentifier("source-publication-status")
    }
}
