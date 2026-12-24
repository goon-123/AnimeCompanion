import SwiftUI
import UIKit
import WebKit
import AnimeCore

/// Runs websites' own security checks without the person having to open them.
///
/// Many checks only look at the browser and let it through after a moment.
/// The website opens in a real web view behind the app; once its check is
/// gone the session is kept, the page closes and the source is asked again.
/// Nothing here taps, solves or imitates anything: a check that wants the
/// person is left for the Verify button, as is a website that keeps asking.
@MainActor
final class MangaAutoVerifier: ObservableObject {
    static let shared = MangaAutoVerifier()
    enum Outcome { case passed, needsPerson }
    private struct Visit {
        var sources: [MangaWebsiteVisit.Source]
        var references: [MangaSourceReference]
    }
    @Published private(set) var total = 0
    @Published private(set) var done = 0
    /// Sources whose websites are open right now, in the order they started.
    @Published private(set) var checking: [String] = []
    /// How the last run ended, shown for a moment.
    @Published private(set) var summary: String?
    /// The last run left a website to the person.
    private(set) var leftSome = false
    @Published private var visits: [String: Visit] = [:]
    private var order: [String] = []
    private var tasks: [String: Task<Void, Never>] = [:]
    private var waiting: [String: [CheckedContinuation<Outcome, Never>]] = [:]
    private var attempts = MangaWebsiteAttempts()
    private var passed = 0
    private weak var extensions: MangaExtensionStore?
    /// Each page is a whole browser; two at once keep the phone responsive.
    private static let atOnce = 2

    var running: Bool { !visits.isEmpty }
    func isChecking(_ source: MangaSourceReference) -> Bool {
        visits.values.contains { $0.references.contains { $0.id == source.id } }
    }

    /// Checks the websites these sources were stopped by, one visit for each.
    /// Websites tried in the last ten minutes are left to the person.
    func start(_ sources: [MangaSourceReference], extensions: MangaExtensionStore) {
        self.extensions = extensions
        let references = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for plan in MangaWebsiteVisit.plan(sources.compactMap { target($0, extensions: extensions) }) {
            let added = plan.sources.compactMap { references[$0.id] }
            if visits[plan.host] != nil {
                for (source, reference) in zip(plan.sources, added) where !isChecking(reference) {
                    visits[plan.host]?.sources.append(source)
                    visits[plan.host]?.references.append(reference)
                }
                continue
            }
            guard attempts.mayTry(plan.host) else { continue }
            attempts.began(plan.host)
            if visits.isEmpty { total = 0; done = 0; passed = 0; summary = nil }
            visits[plan.host] = Visit(sources: plan.sources, references: added)
            order.append(plan.host)
            total += 1
        }
        next()
    }

    /// Checks one source's website and waits for how it went.
    func verify(_ source: MangaSourceReference, extensions: MangaExtensionStore) async -> Outcome {
        guard let target = target(source, extensions: extensions), let host = MangaWebsiteVisit.site(target.page) else {
            // No page to open: another screen's visit just passed, or the
            // extension draws a check of its own, which only it can show.
            let site = home(source, extensions: extensions).flatMap(MangaWebsiteVisit.site)
            return site.map { attempts.justPassed($0) } == true ? .passed : .needsPerson
        }
        start([source], extensions: extensions)
        guard visits[host] != nil else { return .needsPerson }
        return await withCheckedContinuation { waiting[host, default: []].append($0) }
    }

    /// The person took over, or doesn't want this.
    func stop(_ source: MangaSourceReference) {
        for (host, visit) in visits where visit.references.contains(where: { $0.id == source.id }) {
            tasks[host]?.cancel()
            finish(host, .needsPerson)
        }
    }
    func stopAll() {
        order = []
        for host in Array(visits.keys) {
            tasks[host]?.cancel()
            finish(host, .needsPerson)
        }
        summary = nil
    }

    // MARK: One website

    private func home(_ source: MangaSourceReference, extensions: MangaExtensionStore) -> URL? {
        guard let value = extensions.installed(source.extensionID)?.sources.first(where: { $0.id == source.sourceID })?.homeURL,
              let url = URL(string: value), MangaWebsiteBrowser.allowed(url) else { return nil }
        return url
    }
    private func target(_ source: MangaSourceReference, extensions: MangaExtensionStore) -> MangaWebsiteVisit.Source? {
        guard let digest = extensions.installed(source.extensionID)?.descriptor.sha256, let home = home(source, extensions: extensions) else { return nil }
        let key = MangaRuntime.sessionKey(apkSHA256: digest, sourceID: source.sourceID)
        guard MangaRuntime.challengedPage(source: key) != nil else { return nil }
        return .init(id: source.id, key: key, page: MangaSourceSessionView.startPage(key: key, home: home))
    }
    private func next() {
        while tasks.count < Self.atOnce, let host = order.first(where: { tasks[$0] == nil }) {
            tasks[host] = Task { await self.visit(host) }
        }
        // One name for each website, however many languages it covers.
        checking = order.filter { tasks[$0] != nil }.compactMap { visits[$0]?.references.first?.name }
    }
    private func visit(_ host: String) async {
        guard let first = visits[host]?.sources.first, let page = MangaBackgroundPage(key: first.key, url: first.page, host: host) else {
            finish(host, .needsPerson); return
        }
        defer { page.close() }
        let earlier = MangaSourceCookieJar.shared.cookies(source: first.key).filter { $0.name == MangaBackgroundPage.pass }.map(\.value)
        var watch = MangaWebsiteCheckWatch()
        var verdict = MangaWebsiteCheckWatch.Verdict.waiting
        while verdict == .waiting {
            try? await Task.sleep(for: .seconds(MangaWebsiteCheckWatch.interval))
            guard !Task.isCancelled else { return }
            // Pages stand still while the app is away, so that time doesn't count.
            guard UIApplication.shared.applicationState == .active else { continue }
            let state = await page.glance()
            let pass = await page.clearance()
            guard !Task.isCancelled else { return }
            verdict = watch.read(state, cleared: pass.map { !earlier.contains($0) } ?? false)
        }
        guard verdict == .passed, let visit = visits[host] else { finish(host, .needsPerson); return }
        let own = Set(visit.sources.map(\.key))
        await MangaWebsiteSession.keep(key: first.key, sharing: own.subtracting([first.key]).union(others(on: host, except: own)),
                                       agent: page.agent)
        guard !Task.isCancelled else { return }
        finish(host, .passed)
    }
    /// Other installed sources on the website, such as its other languages,
    /// unless they already have a session of their own that works.
    private func others(on host: String, except own: Set<String>) -> Set<String> {
        var keys = Set<String>()
        for entry in extensions?.state.installations ?? [] {
            guard let digest = entry.descriptor.sha256 else { continue }
            for source in entry.activeSources {
                guard let url = URL(string: source.homeURL), MangaWebsiteVisit.site(url) == host else { continue }
                let key = MangaRuntime.sessionKey(apkSHA256: digest, sourceID: source.id)
                if !own.contains(key), MangaRuntime.challengedPage(source: key) != nil || MangaSourceCookieJar.shared.cookies(source: key).isEmpty { keys.insert(key) }
            }
        }
        return keys
    }
    private func finish(_ host: String, _ outcome: Outcome) {
        guard let visit = visits.removeValue(forKey: host) else { return }
        tasks[host] = nil
        order.removeAll { $0 == host }
        done += 1
        if outcome == .passed {
            passed += 1
            attempts.passed(host)
            // Asks these sources again wherever they're shown.
            for reference in visit.references { extensions?.sourceSessionChanged(reference) }
        }
        for continuation in waiting.removeValue(forKey: host) ?? [] { continuation.resume(returning: outcome) }
        if visits.isEmpty { conclude() }
        next()
    }
    private func conclude() {
        let left = total - passed
        leftSome = left > 0
        let text = left == 0 ? (passed == 1 ? "Website verified" : "\(passed) websites verified")
            : (passed == 0 ? "" : "\(passed) verified · ") + (left == 1 ? "1 needs you" : "\(left) need you")
        summary = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if summary == text { summary = nil }
        }
    }
}

/// Keeps what a website handed the browser for its sources' requests.
@MainActor
enum MangaWebsiteSession {
    static func keep(key: String, sharing: Set<String> = [], agent: String?) async {
        if let agent { MangaSourceCookieJar.adoptBrowserUserAgent(agent) }
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            MangaWebsiteProfiles.store(key).httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        for key in [key] + sharing {
            MangaRuntime.clearChallengedPage(source: key)
            MangaSourceCookieJar.shared.replace(source: key, cookies: cookies)
        }
    }
}

/// A website open behind the app. It's in the window, at its full size, so it
/// runs as it would on screen, and a plain cover keeps it from showing
/// through while a sheet moves the app aside.
@MainActor
private final class MangaBackgroundPage {
    /// The cookie Cloudflare hands out when its check is done.
    static let pass = "cf_clearance"
    private final class Readings { var agent: String?; var state = MangaWebsiteCheckState.loading; var passed = false }
    private let readings: Readings
    private let web: WKWebView
    private let holder = UIView()
    private let host: String
    private let key: String
    private let coordinator: MangaWebsiteBrowser.Coordinator
    var agent: String? { readings.agent }

    init?(key: String, url: URL, host: String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return nil }
        self.host = host; self.key = key
        let readings = Readings()
        self.readings = readings
        coordinator = .init(agent: Binding(get: { readings.agent }, set: { readings.agent = $0 }),
                            state: Binding(get: { readings.state }, set: { readings.state = $0 }),
                            passed: Binding(get: { readings.passed }, set: { readings.passed = $0 }))
        web = MangaWebsiteBrowser.open(key: key, page: url, coordinator: coordinator)
        holder.frame = window.bounds
        holder.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.isUserInteractionEnabled = false
        holder.accessibilityElementsHidden = true
        let cover = UIView(frame: holder.bounds)
        cover.backgroundColor = .black
        for view in [web, cover] as [UIView] {
            view.frame = holder.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            holder.addSubview(view)
        }
        window.insertSubview(holder, at: 0)
    }
    /// What the page shows. Somewhere else, such as an ad, isn't the website.
    func glance() async -> MangaWebsiteCheckState {
        guard let site = web.url.flatMap(MangaWebsiteVisit.site), site == host || site.hasSuffix("." + host) || host.hasSuffix("." + site) else { return .loading }
        let value: String? = await withCheckedContinuation { continuation in
            web.evaluateJavaScript(MangaWebsiteBrowser.glance) { result, _ in continuation.resume(returning: result as? String) }
        }
        return value.flatMap { MangaWebsiteCheckState(rawValue: $0) } ?? .loading
    }
    func clearance() async -> String? {
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            MangaWebsiteProfiles.store(key).httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        return cookies.last { $0.name == Self.pass && ($0.domain.lowercased().hasSuffix(host)) }?.value
    }
    func close() {
        web.stopLoading(); web.navigationDelegate = nil
        holder.removeFromSuperview()
    }
}

// MARK: On screen

/// Names the sources whose websites are being verified, with a way to stop it.
struct WebsiteCheckPill: View {
    @ObservedObject private var verifier = MangaAutoVerifier.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// "Verifying Hiperdex and HotComics": the sources being checked now.
    private var name: String {
        verifier.checking.isEmpty ? "Verifying websites" : "Verifying " + verifier.checking.formatted(.list(type: .and))
    }
    var body: some View {
        ZStack {
            if verifier.running || verifier.summary != nil {
                HStack(spacing: 12) {
                    if verifier.running { ProgressView().controlSize(.small) }
                    else { Image(systemName: verifier.leftSome ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                            .foregroundStyle(verifier.leftSome ? Color.orange : Theme.accent) }
                    if verifier.running {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name).font(.subheadline.weight(.semibold)).lineLimit(2)
                                .accessibilityIdentifier("website-check-names")
                            Text("\(verifier.done) of \(verifier.total) done").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    } else {
                        Text(verifier.summary ?? "").font(.subheadline.weight(.semibold))
                    }
                    Spacer(minLength: 8)
                    if verifier.running {
                        Button { verifier.stopAll() } label: {
                            Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 32, height: 32)
                                .background(Color.primary.opacity(0.12), in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Stop verifying").accessibilityIdentifier("website-check-stop")
                    }
                }
                .padding(.leading, 18).padding(.trailing, 8)
                .frame(minHeight: 56).frame(maxWidth: 340)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                .padding(.horizontal, 24)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("website-check-pill")
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: verifier.running)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: verifier.summary)
    }
}

/// What a source shows where it needs verification: progress while its website
/// is being checked, otherwise what the caller offers.
struct WebsiteCheckStatus<Content: View>: View {
    @ObservedObject private var verifier = MangaAutoVerifier.shared
    let source: MangaSourceReference
    @ViewBuilder let content: () -> Content
    var body: some View {
        if verifier.isChecking(source) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Verifying \(source.name)…").font(.subheadline).foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine).accessibilityIdentifier("website-checking-\(source.sourceID)")
        } else { content() }
    }
}

/// Tries a page's website check by itself first, and only then asks.
private struct AutomaticWebsiteCheck: ViewModifier {
    private enum Step { case tried, asked }
    private struct Need: Equatable { let source: String; let needed: Bool }
    @EnvironmentObject private var extensions: MangaExtensionStore
    let source: MangaSourceReference
    let needed: Bool
    /// Nothing else is on top of the page.
    let allowed: () -> Bool
    let ask: () -> Void
    let retry: () async -> Void
    @State private var steps: [String: Step] = [:]
    func body(content: Content) -> some View {
        content.task(id: Need(source: source.id, needed: needed)) {
            guard needed, steps[source.id] != .asked, allowed() else { return }
            if steps[source.id] == nil {
                let outcome = await MangaAutoVerifier.shared.verify(source, extensions: extensions)
                guard !Task.isCancelled else { return }
                steps[source.id] = .tried
                // Asking again changes what's needed, which ends this task.
                if outcome == .passed { Task { await retry() }; return }
            }
            guard allowed() else { return }
            steps[source.id] = .asked
            ask()
        }
    }
}

extension View {
    /// When a source needs its website verified: lets the check run by itself
    /// and retries, or calls `ask` once if the person is needed.
    func verifiesWebsite(_ source: MangaSourceReference, needed: Bool, allowed: @escaping () -> Bool = { true },
                         ask: @escaping () -> Void, retry: @escaping () async -> Void) -> some View {
        modifier(AutomaticWebsiteCheck(source: source, needed: needed, allowed: allowed, ask: ask, retry: retry))
    }
}
