import SwiftUI
import AnimeCore

/// Colours taken from covers, for series headers. Each cover is read once: the
/// result is kept in memory and in the caches folder, so a page opens in its colour.
@MainActor
final class CoverPalette {
    static let shared = CoverPalette()
    private static let limit = 600
    private var saved: [String: String] = [:]
    private var order: [String] = []
    private var writing: Task<Void, Never>?
    private let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("cover-colors-v1.json")

    private init() {
        guard let file, let data = try? Data(contentsOf: file), data.count < 500_000,
              let values = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        saved = values; order = Array(values.keys)
    }
    private func key(_ title: MangaTitleReference) -> String { title.source.id + "\u{1f}" + title.coverAddress }

    func remembered(_ title: MangaTitleReference) -> PosterAccent? { PosterAccent(hex: saved[key(title)]) }

    /// The cover's colour. Uses the cover the page is already loading.
    func color(for title: MangaTitleReference, extensions: MangaExtensionStore) async -> PosterAccent? {
        if let known = remembered(title) { return known }
        guard !title.coverAddress.isEmpty, let bitmap = await MangaCover.bitmap(for: title, extensions: extensions),
              let accent = PosterColor.dominant(bitmap.image) else { return nil }
        let id = key(title)
        if saved[id] == nil { order.append(id) }
        saved[id] = accent.hex
        while order.count > Self.limit { saved[order.removeFirst()] = nil }
        write()
        return accent
    }
    private func write() {
        guard let file else { return }
        writing?.cancel()
        let values = saved
        writing = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(values) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }
}

/// The colour behind a series header, fading into the page. Runs up under the
/// navigation bar, and follows the light or dark appearance.
struct SeriesHeaderBackdrop: View {
    let accent: PosterAccent?
    var height: CGFloat = 400
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let tint = accent.map { $0.headerTint(dark: scheme == .dark).color }
        VStack(spacing: 0) {
            // Above the content: under the bar, and what a pull-down reveals.
            (tint ?? .clear).frame(height: 600)
            LinearGradient(stops: [.init(color: tint ?? .clear, location: 0), .init(color: (tint ?? .clear).opacity(0.72), location: 0.45),
                                   .init(color: (tint ?? .clear).opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: height)
        }
        .padding(.top, -600)
        .animation(.easeOut(duration: 0.3), value: accent)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
