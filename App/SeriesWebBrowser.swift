import SwiftUI
import WebKit
import AnimeCore

/// A series' web page to open inside AniNext: a reading source's page, or the
/// MangaBaka page. Source pages use that source's private website profile and
/// saved session, so a site the person verified opens as it does for the source.
struct SeriesWebPage: Identifiable, Equatable {
    enum Kind: Equatable { case source, mangaBaka }
    let kind: Kind
    /// The source's name, or "MangaBaka".
    let name: String
    let url: URL
    /// The website profile the page opens in.
    let profileKey: String
    /// Copies the source's saved website session into the profile first.
    let seedsCookies: Bool
    var id: String { profileKey + "|" + url.absoluteString }

    var icon: String { kind == .mangaBaka ? "books.vertical" : "globe" }
    var origin: String { kind == .mangaBaka ? "MangaBaka page" : "Source website" }

    /// The series page on its source's website, when the source gives a usable address.
    @MainActor static func source(_ title: MangaTitleReference, extensions: MangaExtensionStore) -> SeriesWebPage? {
        let source = extensions.liveReference(title.source)
        guard let url = source.webURL(for: title.manga.url).flatMap(secure) else { return nil }
        let key = extensions.installed(source.extensionID)?.descriptor.sha256.map {
            MangaRuntime.sessionKey(apkSHA256: $0, sourceID: source.sourceID)
        }
        return SeriesWebPage(kind: .source, name: source.name, url: url, profileKey: key ?? "browse." + source.id, seedsCookies: key != nil)
    }

    static func mangaBaka(_ series: MangaBakaSeries) -> SeriesWebPage { mangaBaka(id: series.id) }

    /// The MangaBaka page of the series with this catalog ID.
    static func mangaBaka(id: Int) -> SeriesWebPage {
        SeriesWebPage(kind: .mangaBaka, name: "MangaBaka", url: URL(string: "https://mangabaka.org/\(id)")!,
                      profileKey: "browse.mangabaka", seedsCookies: false)
    }

    /// Plain HTTP addresses open over HTTPS; anything else that isn't a public web page doesn't open.
    static func secure(_ url: URL) -> URL? {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if parts?.scheme?.lowercased() == "http" { parts?.scheme = "https" }
        guard let value = parts?.url, MangaWebsiteBrowser.allowed(value) else { return nil }
        return value
    }
}

extension MangaExtensionStore {
    /// The installed version of a saved source, so its current address is used.
    func liveReference(_ source: MangaSourceReference) -> MangaSourceReference {
        guard let installed = installed(source.extensionID),
              let live = installed.sources.first(where: { $0.id == source.sourceID }) else { return source }
        return MangaSourceReference(installation: installed, source: live)
    }
}

/// The in-app browser: back, forward, reload, share and Open in Safari. It's
/// shown over the page that opened it, so the series' navigation stays as it was.
struct SeriesWebBrowser: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var model = SeriesWebModel()
    let page: SeriesWebPage

    var body: some View {
        AppNavigationStack {
            VStack(spacing: 0) {
                originBar
                ZStack(alignment: .top) {
                    SeriesWebView(page: page, model: model)
                    if model.loading {
                        ProgressView(value: max(0.05, model.progress)).progressViewStyle(.linear).tint(Theme.accent)
                            .transition(.opacity).accessibilityLabel("Loading page")
                    }
                }
                if let blocked = model.blocked { blockedNotice(blocked) }
            }
            .animation(.easeOut(duration: 0.2), value: model.loading)
            .navigationTitle(model.title.isEmpty ? page.name : model.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("series-web-done")
                }
                ToolbarItemGroup(placement: .bottomBar) { controls }
            }
        }
        .tint(Theme.accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("series-web-browser")
    }

    /// Says whose page this is, so a source's website and MangaBaka are never confused.
    private var originBar: some View {
        HStack(spacing: 10) {
            Image(systemName: page.icon).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(width: 26, height: 26).background(Theme.accent.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(page.kind == .mangaBaka ? "MangaBaka page" : "\(page.name) website").font(.caption.weight(.semibold))
                Text(model.url?.host() ?? page.url.host() ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Secure connection")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("series-web-origin")
    }

    @ViewBuilder private var controls: some View {
        Button { model.goBack() } label: { Image(systemName: "chevron.backward") }
            .disabled(!model.canGoBack).accessibilityLabel("Back").accessibilityIdentifier("series-web-back")
        Spacer()
        Button { model.goForward() } label: { Image(systemName: "chevron.forward") }
            .disabled(!model.canGoForward).accessibilityLabel("Forward").accessibilityIdentifier("series-web-forward")
        Spacer()
        Button { model.loading ? model.stop() : model.reload() } label: {
            Image(systemName: model.loading ? "xmark" : "arrow.clockwise")
        }.accessibilityLabel(model.loading ? "Stop loading" : "Reload").accessibilityIdentifier("series-web-reload")
        Spacer()
        ShareLink(item: model.url ?? page.url) { Image(systemName: "square.and.arrow.up") }
            .accessibilityLabel("Share page").accessibilityIdentifier("series-web-share")
        Spacer()
        Button { openURL(model.url ?? page.url) } label: { Image(systemName: "safari") }
            .accessibilityLabel("Open in Safari").accessibilityIdentifier("series-web-safari")
    }

    private func blockedNotice(_ url: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised").foregroundStyle(.orange)
            Text("That link isn't a secure public page, so it didn't open here.").font(.caption).frame(maxWidth: .infinity, alignment: .leading)
            Button("Open in Safari") { openURL(url); model.blocked = nil }.font(.caption.weight(.semibold))
            Button { model.blocked = nil } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Hide")
        }
        .padding(12).background(Color.orange.opacity(0.12))
    }
}

@MainActor
final class SeriesWebModel: ObservableObject {
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var loading = false
    @Published var progress = 0.0
    @Published var title = ""
    @Published var url: URL?
    /// The last link that was kept from opening here.
    @Published var blocked: URL?
    weak var view: WKWebView?
    private var observations: [NSKeyValueObservation] = []

    func attach(_ web: WKWebView) {
        view = web
        let update: (WKWebView) -> Void = { [weak self] web in
            Task { @MainActor in
                guard let self else { return }
                self.canGoBack = web.canGoBack
                self.canGoForward = web.canGoForward
                self.loading = web.isLoading
                self.progress = web.estimatedProgress
                self.title = web.title ?? ""
                self.url = web.url
            }
        }
        observations = [
            web.observe(\.canGoBack, options: [.new]) { web, _ in update(web) },
            web.observe(\.canGoForward, options: [.new]) { web, _ in update(web) },
            web.observe(\.isLoading, options: [.new]) { web, _ in update(web) },
            web.observe(\.estimatedProgress, options: [.new]) { web, _ in update(web) },
            web.observe(\.title, options: [.new]) { web, _ in update(web) },
            web.observe(\.url, options: [.new]) { web, _ in update(web) },
        ]
    }
    func detach() { observations = []; view = nil }
    func goBack() { view?.goBack() }
    func goForward() { view?.goForward() }
    func reload() { view?.reload() }
    func stop() { view?.stopLoading() }
}

private struct SeriesWebView: UIViewRepresentable {
    let page: SeriesWebPage
    let model: SeriesWebModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = MangaWebsiteProfiles.store(page.profileKey)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.applicationNameForUserAgent = MangaWebsiteBrowser.applicationName
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.accessibilityIdentifier = "series-web-content"
        model.attach(web)
        let page = page
        Task { @MainActor in
            if page.seedsCookies {
                for cookie in MangaSourceCookieJar.shared.cookies(source: page.profileKey) {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { continuation.resume() }
                    }
                }
            }
            web.load(URLRequest(url: page.url))
        }
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.navigationDelegate = nil
        coordinator.model.detach()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let model: SeriesWebModel
        init(model: SeriesWebModel) { self.model = model }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            // Frames inside a page build about:, data: and blob: documents.
            if let frame = action.targetFrame, !frame.isMainFrame {
                let scheme = url.scheme?.lowercased() ?? ""
                decisionHandler(["about", "data", "blob"].contains(scheme) || MangaWebsiteBrowser.allowed(url) ? .allow : .cancel)
                return
            }
            guard MangaWebsiteBrowser.allowed(url) else {
                if ["http", "https"].contains(url.scheme?.lowercased() ?? "") { model.blocked = url }
                decisionHandler(.cancel)
                return
            }
            // Links that ask for a new window open here instead.
            if action.targetFrame == nil { webView.load(action.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
        }
    }
}

extension View {
    /// The in-app browser as a sheet: large on iPhone, page sized on iPad.
    func seriesWebBrowser(_ page: Binding<SeriesWebPage?>) -> some View {
        sheet(item: page) { page in
            SeriesWebBrowser(page: page).presentationDetents([.large]).browserSizing()
        }
    }
    @ViewBuilder fileprivate func browserSizing() -> some View {
        if #available(iOS 18.0, *) { presentationSizing(.page) } else { self }
    }
}
