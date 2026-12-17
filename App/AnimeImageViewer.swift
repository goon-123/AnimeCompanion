import SwiftUI
import AnimeCore

/// One picture for the full-screen viewer: a web image (AniList, MangaBaka,
/// artwork feeds) or a cover served by an installed source.
struct AnimeImagePreview: Identifiable {
    /// The largest version of the picture. Nil for a source cover.
    var url: URL?
    let title: String
    var credit: String? = nil
    var source: String? = nil
    /// A smaller copy already shown on the page, drawn at once while `url` loads
    /// and kept when the full-size picture can't be loaded.
    var thumbnail: URL? = nil
    /// A cover loaded through its source's extension, from the same cache as
    /// the series cards and the saved copy kept for offline reading.
    var sourceCover: MangaTitleReference? = nil
    var id: String {
        if let sourceCover { return "source|\(sourceCover.id)|\(sourceCover.manga.thumbnailURL)" }
        return url?.absoluteString ?? thumbnail?.absoluteString ?? title
    }
    /// What Share offers: the picture's own address, when it has one.
    var shareURL: URL? { url ?? sourceCover.flatMap { URL(string: $0.coverAddress) } }
}

extension AnimeImagePreview {
    /// A source title's cover, for the viewer.
    static func cover(of title: MangaTitleReference, source name: String? = nil) -> AnimeImagePreview {
        AnimeImagePreview(url: nil, title: title.manga.title, source: name ?? title.source.name, sourceCover: title)
    }
}

/// The full-screen picture viewer: pinch, double-tap and drag to zoom and pan,
/// swipe sideways between pictures, swipe down or Close to leave. A tap hides
/// the controls.
struct AnimeImageViewer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let preview: AnimeImagePreview
    let gallery: [AnimeImagePreview]
    @State private var selection: String
    @State private var pull: CGFloat = 0
    /// How far the pages follow a sideways drag, before it settles on one.
    @State private var paging: CGFloat = 0
    /// What a drag is doing, decided by its first movement.
    @State private var dragAxis: ViewerDrag?
    /// The picture on screen is zoomed in, so drags pan it instead.
    @State private var zoomed = false
    @State private var chromeHidden = false
    @State private var closing = false
    init(preview: AnimeImagePreview, gallery: [AnimeImagePreview] = []) {
        self.preview = preview
        var seen = Set<String>()
        let pictures = gallery.contains(where: { $0.id == preview.id }) ? gallery : (gallery.isEmpty ? [preview] : [preview] + gallery)
        self.gallery = pictures.filter { seen.insert($0.id).inserted }
        _selection = State(initialValue: preview.id)
    }
    private var index: Int { gallery.firstIndex(where: { $0.id == selection }) ?? 0 }
    private var current: AnimeImagePreview { gallery.indices.contains(index) ? gallery[index] : preview }
    /// 0 at rest, 1 once a swipe down has gone far enough to close.
    private var pullProgress: CGFloat { min(1, max(0, pull) / ImageViewerMetrics.dismissDistance) }
    /// The backdrop fades as the picture is pulled down.
    private var backdropOpacity: Double { 1 - Double(pullProgress) * 0.75 }
    private var showsChrome: Bool { voiceOver || (!chromeHidden && pull == 0) }

    var body: some View {
        ZStack {
            Color.black.opacity(backdropOpacity).ignoresSafeArea()
            pages
            chrome.opacity(showsChrome ? 1 : 0).allowsHitTesting(showsChrome)
                .animation(AppMotion.content(reduceMotion), value: showsChrome)
        }.foregroundStyle(.white).accessibilityElement(children: .contain).accessibilityIdentifier("expanded-anime-image")
            .statusBarHidden(chromeHidden)
            .presentationBackground(.clear)
            .backSwipe { close() }
            .onChange(of: selection) { _, _ in pull = 0; zoomed = false }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: closing) { _, now in now }
    }
    /// The pictures side by side. One drag gesture moves between them or, pulled
    /// down, closes the viewer; a zoomed-in picture keeps drags for panning.
    /// (A page-style TabView can't share sideways drags with a pull to close.)
    private var pages: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            HStack(spacing: 0) {
                ForEach(Array(gallery.enumerated()), id: \.element.id) { offset, item in
                    Group {
                        if abs(offset - index) <= 1 {
                            ZoomableAnimeArtwork(preview: item, active: offset == index,
                                                 pull: offset == index ? $pull : .constant(0),
                                                 zoomed: offset == index ? $zoomed : .constant(false), onTap: toggleChrome)
                        } else { Color.clear }
                    }.frame(width: width, height: geometry.size.height)
                }
            }
            .offset(x: -CGFloat(index) * width + paging)
            .frame(width: width, height: geometry.size.height, alignment: .leading)
            .clipped().contentShape(Rectangle())
            .gesture(pageGesture(width: width))
            .onChange(of: geometry.size) { _, _ in paging = 0 }
        }
        .accessibilityScrollAction { edge in
            if edge == .trailing { move(by: 1) } else if edge == .leading { move(by: -1) }
        }
    }
    private func pageGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14).onChanged { value in
            guard !zoomed else { return }
            let moved = value.translation
            if dragAxis == nil {
                dragAxis = abs(moved.width) > abs(moved.height) ? .sideways : (moved.height > 0 ? .pullDown : .other)
            }
            switch dragAxis {
            case .sideways?:
                // Past the first or last picture the pages resist.
                let atEdge = (moved.width > 0 && index == 0) || (moved.width < 0 && index >= gallery.count - 1)
                paging = atEdge ? moved.width * 0.3 : moved.width
            case .pullDown?: pull = moved.height
            default: break
            }
        }.onEnded { value in
            defer { dragAxis = nil }
            switch dragAxis {
            case .sideways?:
                let moved = value.translation.width, predicted = value.predictedEndTranslation.width
                var target = index
                if (moved < -width * 0.22 || predicted < -width * 0.45), index < gallery.count - 1 { target += 1 }
                else if (moved > width * 0.22 || predicted > width * 0.45), index > 0 { target -= 1 }
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.88)) {
                    selection = gallery[target].id; paging = 0
                }
            case .pullDown?:
                if value.translation.height > ImageViewerMetrics.dismissDistance
                    || value.predictedEndTranslation.height > ImageViewerMetrics.dismissDistance * 2.2 {
                    close()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { pull = 0 }
                }
            default: break
            }
        }
    }
    private var chrome: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).background(.black.opacity(0.65), in: Circle()) }
                    .accessibilityLabel("Close enlarged image")
                Spacer()
                Text("\(index + 1) of \(gallery.count)").font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("expanded-image-position")
                Spacer()
                if let share = current.shareURL {
                    ShareLink(item: share) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44).background(.black.opacity(0.65), in: Circle()) }
                        .accessibilityLabel("Share image")
                } else { Color.clear.frame(width: 44, height: 44) }
            }.padding().background(LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .top, endPoint: .bottom))
            Spacer()
            VStack(spacing: 6) {
                Text(current.title).font(.headline).multilineTextAlignment(.center).accessibilityIdentifier("expanded-image-caption")
                if let source = current.source { Text(source).font(.caption).foregroundStyle(.secondary) }
                if let credit = current.credit { Text(credit).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                if gallery.count > 1 {
                    HStack(spacing: 48) {
                        Button { move(by: -1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                            .disabled(index == 0).accessibilityLabel("Previous image").accessibilityIdentifier("expanded-image-previous")
                        Button { move(by: 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                            .disabled(index >= gallery.count - 1).accessibilityLabel("Next image").accessibilityIdentifier("expanded-image-next")
                    }.buttonStyle(.bordered)
                }
            }.padding().frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: .top, endPoint: .bottom))
        }
    }
    private func move(by step: Int) {
        let next = index + step
        guard gallery.indices.contains(next) else { return }
        withAnimation(AppMotion.content(reduceMotion)) { selection = gallery[next].id }
    }
    private func toggleChrome() {
        guard !voiceOver else { return }
        chromeHidden.toggle()
    }
    private func close() {
        closing = true
        dismiss()
    }
}

private enum ViewerDrag { case sideways, pullDown, other }

enum ImageViewerMetrics {
    /// How far a swipe down travels before letting go closes the viewer.
    static let dismissDistance: CGFloat = 140
    static let maximumZoom: CGFloat = 6
    static let doubleTapZoom: CGFloat = 2.5
    /// The size a picture is decoded at once it fills the screen.
    static let fullPointSize: CGFloat = 3200
    static let neighbourPointSize: CGFloat = 900
}

private struct ZoomableAnimeArtwork: View {
    let preview: AnimeImagePreview
    let active: Bool
    @Binding var pull: CGFloat
    /// Tells the viewer when this picture is zoomed in, so drags pan it.
    @Binding var zoomed: Bool
    let onTap: () -> Void
    @State private var scale: CGFloat = 1
    @State private var startScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var startOffset: CGSize = .zero
    @State private var retryToken = 0

    var body: some View {
        GeometryReader { geometry in
            ViewerPicture(preview: preview, pointSize: active ? ImageViewerMetrics.fullPointSize : ImageViewerMetrics.neighbourPointSize,
                          width: geometry.size.width, retryToken: retryToken) { state in
                switch state {
                case .picture(let image, let loadingFullSize):
                    picture(image, in: geometry.size)
                        .overlay(alignment: .bottomTrailing) {
                            if loadingFullSize && active {
                                ProgressView().tint(.white).padding(10).background(.black.opacity(0.45), in: Circle()).padding(18)
                                    .accessibilityLabel("Loading full-size image")
                            }
                        }
                case .placeholderOnly(let image):
                    // The full-size picture failed; keep the smaller copy on screen.
                    picture(image, in: geometry.size)
                        .overlay(alignment: .bottom) {
                            Button { retryToken += 1 } label: {
                                Label("Full size unavailable · Retry", systemImage: "arrow.clockwise").font(.caption.weight(.semibold))
                                    .padding(.horizontal, 14).padding(.vertical, 9).background(.black.opacity(0.6), in: Capsule())
                            }.buttonStyle(.plain).padding(.bottom, 120)
                                .accessibilityIdentifier("artwork-retry")
                        }
                case .failed:
                    VStack(spacing: 16) {
                        ContentUnavailableView("Image unavailable", systemImage: "photo", description: Text("Please try loading this image again."))
                        Button("Retry") { retryToken += 1 }.buttonStyle(.bordered)
                            .accessibilityIdentifier("artwork-retry")
                    }.frame(width: geometry.size.width, height: geometry.size.height)
                        .contentShape(Rectangle()).onTapGesture(perform: onTap)
                case .loading:
                    ProgressView("Loading image…").frame(width: geometry.size.width, height: geometry.size.height)
                        .contentShape(Rectangle()).onTapGesture(perform: onTap)
                }
            }
            .offset(y: active ? max(0, pull) : 0)
            .scaleEffect(active ? 1 - min(0.25, max(0, pull) / 1400) : 1)
            .onChange(of: geometry.size) { _, _ in reset() }
        }.clipped().onChange(of: active) { _, _ in reset() }
            .onChange(of: scale > 1) { _, isZoomed in if active { zoomed = isZoomed } }
    }
    private func picture(_ image: Image, in size: CGSize) -> some View {
        image.resizable().scaledToFit().frame(width: size.width, height: size.height)
            .scaleEffect(scale).offset(offset)
            .gesture(MagnificationGesture().onChanged { value in scale = min(ImageViewerMetrics.maximumZoom, max(1, startScale * value)) }
                .onEnded { _ in startScale = scale; if scale == 1 { offset = .zero; startOffset = .zero } })
            .highPriorityGesture(DragGesture().onChanged { value in
                if scale > 1 { offset = CGSize(width: startOffset.width + value.translation.width, height: startOffset.height + value.translation.height) }
            }.onEnded { _ in startOffset = offset }, including: scale > 1 ? .all : .subviews)
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    scale = scale > 1 ? 1 : ImageViewerMetrics.doubleTapZoom; startScale = scale; offset = .zero; startOffset = .zero
                }
            }
            .onTapGesture(perform: onTap)
            .accessibilityLabel(preview.title)
            .accessibilityValue(scale > 1 ? "Zoomed in" : "Fit to screen")
            .accessibilityAddTraits(.isImage)
    }
    private func reset() {
        // Refit after rotation, resizing or a page change instead of keeping an offscreen pan.
        scale = 1; startScale = 1; offset = .zero; startOffset = .zero
    }
}

/// What the viewer draws for one picture.
private enum ViewerPictureState {
    /// A picture on screen; `loadingFullSize` while a smaller copy stands in.
    case picture(Image, loadingFullSize: Bool)
    /// Only the smaller copy could be shown.
    case placeholderOnly(Image)
    case failed
    case loading
}

/// Loads a picture for the viewer at full size, showing a copy already decoded
/// for the page (or the smaller thumbnail) until it arrives.
private struct ViewerPicture<Content: View>: View {
    let preview: AnimeImagePreview
    let pointSize: CGFloat
    let width: CGFloat
    var retryToken = 0
    @ViewBuilder let content: (ViewerPictureState) -> Content
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let title = preview.sourceCover {
            SourceCoverPicture(title: title, width: width, retryToken: retryToken, content: content)
        } else {
            ArtworkPhaseView(url: preview.url ?? preview.thumbnail, pointSize: pointSize, retryToken: retryToken) { phase in
                switch phase {
                case .success(let image): content(.picture(image, loadingFullSize: false))
                case .failure:
                    if let stand = standIn { content(.placeholderOnly(stand)) } else { content(.failed) }
                default:
                    if let stand = standIn { content(.picture(stand, loadingFullSize: true)) }
                    else if let thumbnail = preview.thumbnail, thumbnail != preview.url {
                        // A thumbnail not yet in memory: its cached bytes are quick to read.
                        ArtworkPhaseView(url: thumbnail, pointSize: 384) { small in
                            if let image = small.image { content(.picture(image, loadingFullSize: true)) } else { content(.loading) }
                        }
                    } else { content(.loading) }
                }
            }
        }
    }
    /// A copy of this picture, or its thumbnail, already decoded for the page.
    private var standIn: Image? {
        let pipeline = ArtworkPipeline.shared
        let image = preview.url.flatMap { pipeline.rememberedLargest($0) } ?? preview.thumbnail.flatMap { pipeline.rememberedLargest($0) }
        return image.map { Image(decorative: $0, scale: displayScale) }
    }
}

/// A source's cover at full size through the cover cache, the copy kept for
/// offline reading, then the source itself.
private struct SourceCoverPicture<Content: View>: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.displayScale) private var displayScale
    let title: MangaTitleReference
    let width: CGFloat
    var retryToken = 0
    @ViewBuilder let content: (ViewerPictureState) -> Content
    @State private var loaded: (id: LoadID, bitmap: MangaBitmap)?
    @State private var failed: LoadID?

    private struct LoadID: Hashable { let key: MangaImageKey; let width: Int; let retry: Int }
    private var scale: CGFloat { displayScale.isFinite && displayScale > 0 ? displayScale : 2 }
    private var pixelWidth: Int { Int(min(1600, max(256, (width.isFinite ? width : 400) * scale))) }
    private var image: SourceMangaImage { SourceMangaImage(index: 0, imageURL: title.coverAddress) }
    private var key: MangaImageKey { MangaImageKey(source: title.source.id, version: extensions.searchRevision(title.source), page: image) }
    private var id: LoadID { LoadID(key: key, width: pixelWidth, retry: retryToken) }

    var body: some View {
        Group {
            if let loaded, loaded.id == id { content(.picture(picture(loaded.bitmap), loadingFullSize: false)) }
            else if let exact = MangaImagePipeline.covers.remembered(key, width: pixelWidth) { content(.picture(picture(exact), loadingFullSize: false)) }
            else if let smaller = MangaImagePipeline.covers.rememberedAnySize(key, width: pixelWidth) {
                content(failed == id ? .placeholderOnly(picture(smaller)) : .picture(picture(smaller), loadingFullSize: true))
            } else if failed == id || title.coverAddress.isEmpty { content(.failed) }
            else { content(.loading) }
        }
        .task(id: id) {
            let requested = id
            guard loaded?.id != requested else { return }
            if MangaImagePipeline.covers.remembered(requested.key, width: requested.width) != nil { return }
            let request = image, source = title.source, store = extensions
            guard !request.imageURL.isEmpty else { failed = requested; return }
            let cover = SourceCoverStore(source: source.id, title: title.manga.url, address: request.imageURL)
            do {
                let bitmap = try await MangaImagePipeline.covers.image(key: requested.key, width: requested.width) {
                    try await cover.load(keep: false) {
                        try await MangaRuntime.$quietSourceLoad.withValue(true) { try await store.imageData(source, image: request) }
                    }
                }
                guard !Task.isCancelled else { return }
                loaded = (requested, bitmap); failed = nil
            } catch {
                guard !Task.isCancelled else { return }
                failed = requested
            }
        }
    }
    private func picture(_ bitmap: MangaBitmap) -> Image { Image(decorative: bitmap.image, scale: scale) }
}

extension AnimeImagePreview {
    /// A MangaBaka series' largest cover, with the smaller one the page shows as its stand-in.
    static func mangaBakaCover(_ series: MangaBakaSeries) -> AnimeImagePreview? {
        guard let url = series.fullCoverURL ?? series.coverURL else { return nil }
        return AnimeImagePreview(url: url, title: series.displayTitle, source: "MangaBaka", thumbnail: series.coverURL)
    }
    /// Every cover of a series: its MangaBaka cover, then each linked source's,
    /// in the order the page lists them. Sources without a cover are left out.
    static func seriesCovers(mangaBaka: MangaBakaSeries?, sources: [MangaTitleReference], mangaBakaFirst: Bool = true) -> [AnimeImagePreview] {
        let baka = mangaBaka.flatMap { Self.mangaBakaCover($0) }.map { [$0] } ?? []
        var seen = Set<String>()
        let linked = sources.filter { !$0.coverAddress.isEmpty && seen.insert($0.id).inserted }.map { Self.cover(of: $0) }
        return mangaBakaFirst ? baka + linked : linked + baka
    }
}
