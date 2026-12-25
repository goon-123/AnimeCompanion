import SwiftUI
import AnimeCore

/// A reading status in its colour, with its symbol.
struct ReadingStatusLabel: View {
    let state: String
    var body: some View {
        let tone = TrackingStatusTone(reading: state)
        HStack(spacing: 3) {
            Image(systemName: tone.symbol(reading: true)).accessibilityHidden(true)
            Text(MangaBakaReadingStatus(rawValue: state)?.label ?? state.capitalized)
        }.font(.caption).foregroundStyle(tone.color)
    }
}

struct LibraryFormatBadge: View {
    let title: String
    var body: some View {
        Text(title.uppercased()).font(.caption2.bold()).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 5).background(.black.opacity(0.78), in: Capsule())
    }
}
