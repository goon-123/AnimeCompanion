import SwiftUI
import AnimeCore

/// Repository artwork uses the public image cache, never a source/account session.
struct MangaExtensionIcon: View {
    let entry: MangaExtensionDescriptor
    var size: CGFloat = 44
    var cornerRadius: CGFloat = 10
    private var pipeline: ArtworkPipeline { Self.pipeline(for: entry) }
    static func pipeline(for entry: MangaExtensionDescriptor) -> ArtworkPipeline {
        #if DEBUG
        if MangaReaderPreview.owns(entry.id) { return MangaReaderPreview.iconPipeline }
        #endif
        return .shared
    }
    var body: some View {
        ArtworkPhaseView(url: entry.iconURL, pointSize: size, pipeline: pipeline) { phase in
            Group {
                if let image = phase.image {
                    image.resizable().scaledToFit().padding(min(4, size * 0.09))
                        .accessibilityHidden(false)
                        .accessibilityLabel("\(entry.name) source icon")
                        .accessibilityIdentifier("manga-icon-loaded-\(entry.id)")
                } else {
                    Image(systemName: "book.closed.fill").font(.system(size: size * 0.45)).foregroundStyle(MangaStyle.accent)
                        .accessibilityLabel("\(entry.name) source")
                }
            }.frame(width: size, height: size).background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}
