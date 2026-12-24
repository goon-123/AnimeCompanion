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
    /// Other sources on the same website: they get the same session.
    var sharing: [String] = []
}

struct MangaSourceSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var extensions: MangaExtensionStore
    let source: MangaSourceReference
    /// Opened because the source hit a captcha or bot check.
    var verifying = false
    /// Used in place of the installed package's key and front page.
    var site: MangaWebsiteSite? = nil
    /// Goes on and closes by itself once the check is gone (it never
    /// answers one).
    var continuesWhenPassed = true
    /// Where this website is in a run through several, such as "2 of 7".
    var progress: String? = nil
    /// Moves on to the next website without a session.
    var onSkip: (() -> Void)? = nil
    var onContinue: () -> Void
    @State private var saving = false
    @State private var pageState: MangaWebsiteCheckState = .loading
    @State private var passed = false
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
                if let progress {
                    Text(progress).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal).padding(.top, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("manga-source-verification-progress")
                }
                if verifying && pageState == .blocked {
                    Label {
                        Text("This website blocked the connection itself; there is no check to complete here. Try again later or on another network\(onSkip == nil ? "." : ", or skip it.")")
                    } icon: { Image(systemName: "hand.raised").foregroundStyle(.orange) }
                        .font(.footnote).padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12))
                        .accessibilityIdentifier("manga-source-blocked-notice")
                } else if verifying && passed && continuesWhenPassed {
                    Label("Check complete. Saving the session…", systemImage: "checkmark.shield.fill")
                        .font(.footnote).padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.green.opacity(0.12))
                        .accessibilityIdentifier("manga-source-passed-notice")
                } else if verifying {
                    Label {
                        Text(continuesWhenPassed
                             ? "\(source.name) wants a quick security check. Complete it below; AniNext notices when it's done and closes this by itself. If no check appears, open any title on the site, then tap Use session."
                             : "\(source.name) wants a quick security check. Complete it below. If no check appears, open any title on the site. Then tap Use session and AniNext will try again.")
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
                    MangaWebsiteBrowser(key: key, home: Self.startPage(key: key, home: home), agent: $agent,
                                        state: $pageState, passed: $passed).id(browserID)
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
                    if let onSkip {
                        ToolbarItem(placement: .bottomBar) {
                            Button("Skip") { onSkip() }.disabled(saving)
                                .accessibilityIdentifier("manga-skip-source-session")
                        }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("Clear website session", role: .destructive) {
                            guard let key else { return }
                            MangaSourceCookieJar.shared.clear(source: key)
                            MangaWebsiteProfiles.stores[key] = nil
                            extensions.sourceSessionChanged(source)
                            passed = false
                            browserID = UUID()
                        }.disabled(saving)
                    }
                }
        }.interactiveDismissDisabled(saving)
            // The person has it open; it needn't run behind the app as well.
            .onAppear { MangaAutoVerifier.shared.stop(source) }
            .onChange(of: passed) { _, done in
                if done && verifying && continuesWhenPassed && !saving { save() }
            }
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
        Task {
            await MangaWebsiteSession.keep(key: key, sharing: Set(site?.sharing ?? []), agent: agent)
            extensions.sourceSessionChanged(source)
            saving = false
            // In a run through several websites, the run shows the next one.
            if onSkip == nil { dismiss() }
            onContinue()
        }
    }
}

/// The website view for source sessions. Its address rules and user agent are
/// shared with the series browser (`SeriesWebBrowser`).
struct MangaWebsiteBrowser: UIViewRepresentable {
    let key: String
    let home: URL
    @Binding var agent: String?
    @Binding var state: MangaWebsiteCheckState
    /// Set once a check seen on this page is gone again.
    @Binding var passed: Bool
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
    /// Reads what the page shows: a security check (Cloudflare, DDoS-Guard,
    /// a captcha), a block page, or the website. It only reads the page.
    static let glance = """
    (function(){
      var t = (document.title || '').toLowerCase();
      var has = function(s){ try { return !!document.querySelector(s); } catch (e) { return false; } };
      var widget = typeof window._cf_chl_opt !== 'undefined'
          || has('#challenge-form, #challenge-stage, #challenge-running, #cf-challenge-running, .cf-turnstile, iframe[src*="challenges.cloudflare.com"], .g-recaptcha, .h-captcha, iframe[src*="hcaptcha.com"], iframe[src*="/recaptcha/"], #ddg-captcha');
      var cloudflare = t.indexOf('attention required') >= 0 || t.indexOf('access denied') >= 0 || t.indexOf('cloudflare') >= 0;
      var text = cloudflare && document.body ? (document.body.textContent || '').slice(0, 4000).toLowerCase() : '';
      if (!widget && (has('#cf-error-details, .cf-error-details') || t.indexOf('you have been blocked') >= 0
          || text.indexOf('you have been blocked') >= 0 || t.indexOf('access denied') >= 0)) return 'blocked';
      if (widget || t.indexOf('just a moment') >= 0 || t.indexOf('attention required') >= 0 || t.indexOf('checking your browser') >= 0
          || t.indexOf('ddos-guard') >= 0 || t.indexOf('un instant') >= 0
          || /^\\/challenge\\/?$/.test(location.pathname)) return 'challenge';
      return document.readyState === 'complete' ? 'clear' : 'loading';
    })()
    """
    func makeCoordinator() -> Coordinator { Coordinator(agent: $agent, state: $state, passed: $passed) }
    func makeUIView(context: Context) -> WKWebView {
        let web = Self.open(key: key, page: home, coordinator: context.coordinator)
        context.coordinator.watch(web)
        return web
    }
    /// The source's own private browser, opened on a page with the cookies
    /// its requests have.
    static func open(key: String, page: URL, coordinator: Coordinator) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = MangaWebsiteProfiles.store(key)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.applicationNameForUserAgent = applicationName
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = coordinator
        let agent = coordinator.agent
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
            #if DEBUG
            if await MangaReaderPreview.showsCheck(in: web, page: page) { return }
            #endif
            web.load(URLRequest(url: page))
        }
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.watching?.cancel()
        view.stopLoading(); view.navigationDelegate = nil
    }
    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let agent: Binding<String?>
        let state: Binding<MangaWebsiteCheckState>
        let passed: Binding<Bool>
        var watching: Task<Void, Never>?
        private var sawCheck = false
        private var clearInARow = 0
        init(agent: Binding<String?>, state: Binding<MangaWebsiteCheckState>, passed: Binding<Bool>) {
            self.agent = agent; self.state = state; self.passed = passed
        }
        /// Glances at the page a few times a second. A check counts as done
        /// when one was seen and the website then shows twice in a row.
        func watch(_ web: WKWebView) {
            watching = Task { @MainActor [weak self, weak web] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(700))
                    guard let web, !Task.isCancelled else { return }
                    let value: String? = await withCheckedContinuation { continuation in
                        web.evaluateJavaScript(MangaWebsiteBrowser.glance) { result, _ in
                            continuation.resume(returning: result as? String)
                        }
                    }
                    guard let self else { return }
                    self.read(value)
                }
            }
        }
        private func read(_ value: String?) {
            let now: MangaWebsiteCheckState = switch value ?? "" {
            case "challenge": .challenge
            case "blocked": .blocked
            case "clear": .clear
            default: .loading
            }
            if state.wrappedValue != now { state.wrappedValue = now }
            switch now {
            case .challenge, .blocked: sawCheck = now == .challenge || sawCheck; clearInARow = 0
            case .clear:
                guard sawCheck else { return }
                clearInARow += 1
                if clearInARow >= 2 && !passed.wrappedValue { passed.wrappedValue = true }
            case .loading: break
            }
        }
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
