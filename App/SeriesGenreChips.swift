import SwiftUI

/// Genres wrapped to at most two rows. The rest wait behind “+N more”, so a
/// long list never runs off the screen or pushes the page down.
struct SeriesGenreChips: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let names: [String]
    var rows = 2
    @State private var width: CGFloat = 0
    @State private var expanded = false
    private static let spacing: CGFloat = 6, padding: CGFloat = 9

    var body: some View {
        let shown = expanded ? names.count : fitting
        MangaBakaFlowLayout(spacing: Self.spacing) {
            ForEach(names.prefix(shown), id: \.self) { name in
                Text(name).font(.caption.weight(.medium)).lineLimit(1)
                    .padding(.horizontal, Self.padding).padding(.vertical, 5)
                    .background(.primary.opacity(0.11), in: Capsule())
            }
            if shown < names.count || expanded && fitting < names.count {
                Button { withAnimation(AppMotion.content(reduceMotion)) { expanded.toggle() } } label: {
                    Text(expanded ? "Less" : "+\(names.count - shown) more").font(.caption.weight(.semibold)).foregroundStyle(MangaStyle.accent)
                        .padding(.horizontal, Self.padding).padding(.vertical, 5)
                        .background(MangaStyle.accent.opacity(0.14), in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Show fewer genres" : "Show \(names.count - shown) more genres")
                    .accessibilityIdentifier("manga-genres-more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain).accessibilityIdentifier("manga-genres")
    }

    /// How many genres fit in the rows, leaving room for the button when some don't.
    private var fitting: Int {
        guard width > 0 else { return min(names.count, 4) }
        let widths = names.map { min(width, chipWidth($0)) }
        if fits(widths) { return names.count }
        for count in stride(from: names.count - 1, to: 0, by: -1)
        where fits(Array(widths.prefix(count)) + [chipWidth("+\(names.count - count) more")]) { return count }
        return 1
    }
    private func fits(_ widths: [CGFloat]) -> Bool {
        var row = 1, x: CGFloat = 0
        for item in widths {
            if x > 0, x + item > width { row += 1; x = 0 }
            if row > rows { return false }
            x += item + Self.spacing
        }
        return true
    }
    private func chipWidth(_ text: String) -> CGFloat {
        // Read here so a new text size measures again.
        _ = typeSize
        let size = UIFont.preferredFont(forTextStyle: .caption1).pointSize
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width) + Self.padding * 2 + 1
    }
}
