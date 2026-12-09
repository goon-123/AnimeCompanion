import SwiftUI
import WebKit
import AnimeCore

/// Each installed APK/source gets its own private WebKit profile. The reader
/// never observes Safari, OAuth, anime-provider or other source credentials.
@MainActor
enum MangaWebsiteProfiles {
    static var stores: [String: WKWebsiteDataStore] = [:]
    static func store(_ key: String) -> WKWebsiteDataStore {
        if let value = stores[key] { return value }
        let value = WKWebsiteDataStore.nonPersistent()
        stores[key] = value
        return value
    }
}

/// A website session for a source that is not installed, such as one in a
/// catalog check: the key its requests use for cookies, and its front page.
struct MangaWebsiteSite: Equatable, Sendable {
    let key: String
    let home: URL
}

struct MangaSourceSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var extensions: MangaExtensionStore
    let source: MangaSourceReference
    /// Opened because the source hit a captcha or bot check.
    var verifying = false
    /// Used in place of the installed package's key and front page.
    var site: MangaWebsiteSite? = nil
    var onContinue: () -> Void
    @State private var saving = false
    @State private var browserID = UUID()
    /// What this web view sent as its user agent; source requests reuse it.
    @State private var agent: String?
    private var key: String? {
        if let site { return site.key }
        guard let digest = extensions.installed(source.extensionID)?.descriptor.sha256 else { return nil }
        return MangaRuntime.sessionKey(apkSHA256: digest, sourceID: source.sourceID)
    }
    private var home: URL? {
        if let site { return MangaWebsiteBrowser.allowed(site.home) ? site.home : nil }
        guard let value = extensions.installed(source.extensionID)?.sources.first(where: { $0.id == source.sourceID })?.homeURL,
              let url = URL(string: value), MangaWebsiteBrowser.allowed(url) else { return nil }
        return url
    }
    var body: some View {
        AppNavigationStack {
            VStack(spacing: 0) {
                if verifying {
                    Label {
                        Text("\(source.name) wants a quick security check. Complete it below. If no check appears, open any title on the site. Then tap Use session and AniNext will try again.")
                    } icon: { Image(systemName: "checkmark.shield").foregroundStyle(Theme.accent) }
                        .font(.footnote).padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accent.opacity(0.12))
                        .accessibilityIdentifier("manga-source-verification-notice")
                } else {
                    Text("If this website asks you to sign in or verify, complete it here. Then tap Use session to retry the source. This private session stays on your iPhone until the app closes.")
                        .font(.footnote).foregroundStyle(.secondary).padding()
                }
                if let key, let home {
                    MangaWebsiteBrowser(key: key, home: Self.startPage(key: key, home: home), agent: $agent).id(browserID)
                } else {
                    ContentUnavailableView("Website unavailable", systemImage: "globe", description: Text("Reinstall this source or check its address in Source settings."))
                }
            }.navigationTitle(source.name).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(saving ? "Saving…" : "Use session") { save() }.disabled(saving || key == nil || home == nil)
                            .accessibilityIdentifier("manga-use-source-session")
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("Clear website session", role: .destructive) {
                            guard let key else { return }
                            MangaSourceCookieJar.shared.clear(source: key)
                            MangaWebsiteProfiles.stores[key] = nil
                            extensions.sourceSessionChanged(source)
                            browserID = UUID()
                        }.disabled(saving)
                    }
                }
        }.interactiveDismissDisabled(saving)
    }
    /// Some sites guard only search or chapter pages; open the page that was
    /// actually challenged when it belongs to this source's website.
    static func startPage(key: String, home: URL) -> URL {
        guard let page = MangaRuntime.challengedPage(source: key), let host = page.host?.lowercased(),
              let homeHost = home.host?.lowercased(), MangaWebsiteBrowser.allowed(page) else { return home }
        let site = homeHost.hasPrefix("www.") ? String(homeHost.dropFirst(4)) : homeHost
        return host == site || host.hasSuffix("." + site) ? page : home
    }
    private func save() {
        guard let key else { return }
        saving = true
        if let agent { MangaSourceCookieJar.adoptBrowserUserAgent(agent) }
        MangaRuntime.clearChallengedPage(source: key)
        MangaWebsiteProfiles.store(key).httpCookieStore.getAllCookies { cookies in
            MangaSourceCookieJar.shared.replace(source: key, cookies: cookies)
            extensions.sourceSessionChanged(source)
            saving = false
            dismiss()
            onContinue()
        }
    }
}

private struct MangaWebsiteBrowser: UIViewRepresentable {
    let key: String
    let home: URL
    @Binding var agent: String?
    /// Safari's product tokens on WebKit's own user agent, so the string
    /// matches the engine that answers the website's check.
    static var applicationName: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "Version/\(version.majorVersion).\(version.minorVersion) Mobile/15E148 Safari/604.1"
    }
    static func allowed(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443, let host = parts.host else { return false }
        return SeanimeNetworkPolicy.publicHost(host) != nil
    }
    func makeCoordinator() -> Coordinator { Coordinator(agent: $agent) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = MangaWebsiteProfiles.store(key)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.applicationNameForUserAgent = Self.applicationName
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        let agent = $agent
        web.evaluateJavaScript("navigator.userAgent") { value, _ in
            if let value = value as? String { agent.wrappedValue = value }
        }
        web.allowsBackForwardNavigationGestures = true
        Task { @MainActor in
            for cookie in MangaSourceCookieJar.shared.cookies(source: key) {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { continuation.resume() }
                }
            }
            web.load(URLRequest(url: home))
        }
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) { view.stopLoading(); view.navigationDelegate = nil }
    final class Coordinator: NSObject, WKNavigationDelegate {
        let agent: Binding<String?>
        init(agent: Binding<String?>) { self.agent = agent }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let agent = agent
            webView.evaluateJavaScript("navigator.userAgent") { value, _ in
                if let value = value as? String { agent.wrappedValue = value }
            }
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            // Frames inside a page (Cloudflare's check widget among them) build
            // about:blank, about:srcdoc, data: and blob: documents; cancelling
            // them leaves the check spinning. Top-level pages stay HTTPS-only.
            if let frame = action.targetFrame, !frame.isMainFrame {
                let scheme = url.scheme?.lowercased() ?? ""
                decisionHandler(["about", "data", "blob"].contains(scheme) || MangaWebsiteBrowser.allowed(url) ? .allow : .cancel)
                return
            }
            guard MangaWebsiteBrowser.allowed(url) else { decisionHandler(.cancel); return }
            if action.targetFrame == nil { webView.load(action.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
        }
    }
}
