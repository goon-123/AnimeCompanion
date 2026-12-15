import SwiftUI
import AnimeCore

// MARK: Linked indicator

/// One look for "this series is linked to MangaBaka", used on covers, in
/// library rows and on series pages. Mint matches the app's other link cues.
enum LinkStyle {
    static let tint = Color.mint
}

/// A small round mark for the corner of a cover.
struct LinkedMark: View {
    var diameter: CGFloat = 24
    var body: some View {
        Image(systemName: "link")
            .font(.system(size: diameter * 0.44, weight: .bold))
            .foregroundStyle(LinkStyle.tint)
            .frame(width: diameter, height: diameter)
            .background(.ultraThinMaterial, in: Circle())
            .background(Color.black.opacity(0.35), in: Circle())
            .overlay(Circle().strokeBorder(LinkStyle.tint.opacity(0.55), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .accessibilityLabel("Linked to MangaBaka")
    }
}

/// A capsule with the link glyph and a short label, for text rows and headers.
struct LinkedPill: View {
    let text: String
    var compact = false
    var showsChevron = false
    var body: some View {
        HStack(spacing: compact ? 4 : 6) {
            Image(systemName: "link").font(.system(size: compact ? 9 : 11, weight: .bold))
            Text(text).lineLimit(1)
            if showsChevron { Image(systemName: "chevron.right").font(.system(size: compact ? 8 : 10, weight: .bold)).opacity(0.7) }
        }
        .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
        .foregroundStyle(LinkStyle.tint)
        .padding(.horizontal, compact ? 7 : 10).padding(.vertical, compact ? 3 : 6)
        .background(LinkStyle.tint.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(LinkStyle.tint.opacity(0.30), lineWidth: 1))
    }
}

// MARK: Grid size

/// Column counts for Saved series. Zero means automatic, which fits covers of
/// about 150 points (170 on iPad). People pick a count per size class, so an
/// iPad and a phone in the same account each keep a comfortable grid.
enum SavedGridSize {
    static let compactRange = 2...5
    static let regularRange = 3...10
    static let spacing: CGFloat = 14

    static func range(regular: Bool) -> ClosedRange<Int> { regular ? regularRange : compactRange }

    static func automatic(width: CGFloat, regular: Bool) -> Int {
        let target: CGFloat = regular ? 170 : 150
        let fitted = Int(((width + spacing) / (target + spacing)).rounded(.down))
        let range = range(regular: regular)
        return min(max(fitted, range.lowerBound), range.upperBound)
    }

    static func columns(width: CGFloat, preferred: Int, regular: Bool) -> Int {
        let range = range(regular: regular)
        guard preferred > 0 else { return automatic(width: width, regular: regular) }
        return min(max(preferred, range.lowerBound), range.upperBound)
    }

    static func cardWidth(width: CGFloat, columns: Int) -> CGFloat {
        max(1, (width - spacing * CGFloat(columns - 1)) / CGFloat(max(columns, 1)))
    }
}

// MARK: Card

/// A saved series in the grid. Narrow columns keep the cover and title only.
struct SavedSeriesCard: View {
    let record: MangaReadingRecord
    let linked: Bool
    let width: CGFloat
    var showsDetails = true
    var selecting = false
    var selected = false
    private var compact: Bool { width < 110 }
    private var progress: Double? {
        guard let url = record.lastChapterURL, let point = record.position(for: url) else { return nil }
        return point.completed ? 1 : Double(point.pageIndex + 1) / Double(max(point.pageCount, 1))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            cover
            if showsDetails && !compact {
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title.source.name).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    if let unread = record.unreadCount, unread > 0 {
                        Text("\(unread) unread").font(.caption2.weight(.semibold)).foregroundStyle(Theme.accent).monospacedDigit()
                    }
                }.padding(.horizontal, 2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(selecting && selected ? .isSelected : [])
    }

    private var cover: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                MangaCover(title: record.title, width: geometry.size.width)
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                Text(record.title.manga.title)
                    .font(compact ? .caption2.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(2).foregroundStyle(.white)
                    .padding(compact ? 7 : 11)
                if let progress, progress < 1 {
                    GeometryReader { bar in
                        Capsule().fill(Theme.accent).frame(width: bar.size.width * progress, height: 3)
                    }.frame(height: 3).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .overlay(alignment: .topTrailing) {
                if linked && !selecting { LinkedMark(diameter: compact ? 18 : 24).padding(compact ? 5 : 8) }
            }
            .overlay(alignment: .topLeading) {
                if selecting {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: compact ? 18 : 24, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(selected ? Color.black : Color.white, selected ? Theme.accent : Color.black.opacity(0.35))
                        .shadow(color: .black.opacity(0.3), radius: 3)
                        .padding(compact ? 5 : 8)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: compact ? 10 : 14)
                    .strokeBorder(selected && selecting ? Theme.accent : .clear, lineWidth: 3)
            }
        }
        .aspectRatio(2.0 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 14))
        .scaleEffect(selecting && selected ? 0.95 : 1)
        .animation(.snappy(duration: 0.22), value: selected)
        .animation(.snappy(duration: 0.22), value: selecting)
    }

    private var accessibilityText: String {
        var parts = [record.title.manga.title, record.title.source.name]
        if linked { parts.append("Linked to MangaBaka") }
        if let unread = record.unreadCount, unread > 0 { parts.append("\(unread) unread") }
        return parts.joined(separator: ", ")
    }
}
