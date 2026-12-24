import Foundation
import AnimeCore
import AnimeMangaRuntime
import CryptoKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A bounded interpreter per call, always off the UI thread. The C boundary
/// exchanges owned JSON; VM object pointers never escape the runtime. Screens
/// someone is using keep their source loaded between calls, as Mihon does:
/// extensions remember a passed site check or a key in memory, and a fresh
/// interpreter per screen made them redo it every time.
enum MangaRuntime {
    /// Whether someone is watching these calls. Check runs over many sources
    /// clear it, so a source's own site check never interrupts them.
    @TaskLocal static var attended = true
    @TaskLocal static var quietSourceLoad = false
    @TaskLocal static var bulkSearch = false
    /// The next chapter is part of the active reading session. Give it the
    /// next available slot ahead of distant images and unrelated source work.
    @TaskLocal static var readerContinuation = false
    /// Where a check notes each website request, for its report's debug part.
    @TaskLocal static var trail: MangaRequestTrail?
    static func sessionKey(apkSHA256: String, sourceID: String) -> String { apkSHA256 + ":" + sourceID }
    static func challengedPage(source key: String) -> URL? { MangaWebsiteCheck.challengedURL(source: key) }
    static func clearChallengedPage(source key: String) { MangaWebsiteCheck.clearChallenge(source: key) }
    /// A source's own cache folder in Library/Caches. The runtime grants file
    /// access only inside it (64 MB cap), so sources can keep tokens or keys
    /// between calls; the folder outlives extension updates, not removal.
    static func cacheDirectory(sourceID: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let name = SHA256.hash(data: Data(sourceID.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return caches.appendingPathComponent("MangaSourceCache", isDirectory: true).appendingPathComponent(name, isDirectory: true)
    }
    static func removeCache(sourceID: String) {
        guard let folder = cacheDirectory(sourceID: sourceID) else { return }
        try? FileManager.default.removeItem(at: folder)
    }
    // Only quiet source loads overlap. Other calls are barriers, preserving ordering
    // for foreground checks, cache files and changes to website sessions.
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.animecompanion.manga-runtime"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = MangaBulkSearch.maximumConcurrentSources
        return queue
    }()
    private static let submissionLock = NSLock()

    static func schedule(bulkSource: String?, priority: Operation.QueuePriority = .normal, work: @escaping @Sendable () -> Void) {
        submissionLock.lock()
        defer { submissionLock.unlock() }
        guard let bulkSource else {
            queue.addBarrierBlock(work)
            return
        }
        let operation = BlockOperation(block: work)
        operation.name = bulkSource
        operation.queuePriority = priority
        for earlier in queue.operations where earlier.name == bulkSource {
            operation.addDependency(earlier)
        }
        queue.addOperation(operation)
    }
    /// Drops every loaded source; the next call for each starts it again.
    /// Returns at once. For memory warnings and resets.
    static func releaseKeptSources() { ac_manga_release_sessions() }
    static func releaseKeptSource(_ id: String) { id.withCString { ac_manga_release_source($0) } }
    static func inspect(_ apk: Data, modern: Bool) async throws -> MangaExtensionInspection {
        try await run(apk, command: ["op": "inspect", "modern": modern], networking: false)
    }
    static func browse(_ apk: Data, source: MangaRuntimeSource, modern: Bool, mode: String, query: String, page: Int,
                       filters: [MangaSourceFilter] = [], settings: MangaSourceSettings = .init()) async throws -> SourceMangaPage {
        var command: [String: Any] = ["op": mode, "source": source.index, "modern": modern, "query": query, "page": page]
        // Only searches carry choices; none means the source's own defaults.
        if mode == "search", !filters.isEmpty {
            command["filters"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(filters))
        }
        return try await run(apk, command: command, networking: true, sourceID: source.id, settings: settings)
    }
    /// The source's own search filters. Some sources load a genre list from
    /// their website here (as they do in Mihon), so this may send a request.
    static func filters(_ apk: Data, source: MangaRuntimeSource, modern: Bool, settings: MangaSourceSettings) async throws -> [MangaSourceFilter] {
        let sheet: MangaSourceFilterSheet = try await run(apk, command: ["op": "filters", "source": source.index, "modern": modern],
            networking: true, sourceID: source.id, settings: settings)
        return sheet.filters
    }
    static func details(_ apk: Data, source: MangaRuntimeSource, modern: Bool, manga: SourceManga, settings: MangaSourceSettings = .init()) async throws -> SourceManga {
        try await run(apk, command: ["op": "details", "source": source.index, "modern": modern, "manga": mangaInput(manga)], networking: true, sourceID: source.id, settings: settings)
    }
    static func chapters(_ apk: Data, source: MangaRuntimeSource, modern: Bool, manga: SourceManga, settings: MangaSourceSettings = .init()) async throws -> [SourceMangaChapter] {
        try await run(apk, command: ["op": "chapters", "source": source.index, "modern": modern, "manga": mangaInput(manga)], networking: true, sourceID: source.id, settings: settings)
    }
    static func pages(_ apk: Data, source: MangaRuntimeSource, modern: Bool, chapter: SourceMangaChapter, settings: MangaSourceSettings = .init()) async throws -> [SourceMangaImage] {
        try await run(apk, command: ["op": "pages", "source": source.index, "modern": modern, "chapter": chapterInput(chapter)], networking: true, sourceID: source.id, settings: settings)
    }
    static func chapterInput(_ chapter: SourceMangaChapter) -> [String: Any] {
        var input: [String: Any] = ["url": chapter.url, "name": chapter.name, "uploadedAt": chapter.uploadedAt, "scanlator": chapter.scanlator]
        if let number = chapter.chapterNumber { input["chapterNumber"] = number }
        if let memo = chapter.memo { input["memo"] = memo }
        return input
    }
    static func mangaInput(_ manga: SourceManga) -> [String: Any] {
        var input: [String: Any] = ["url": manga.url, "title": manga.title, "author": manga.author,
            "artist": manga.artist, "description": manga.description, "genre": manga.genre,
            "status": manga.status, "thumbnailURL": manga.thumbnailURL]
        if let memo = manga.memo { input["memo"] = memo }
        return input
    }
    static func book(_ apk: Data, source: MangaRuntimeSource, modern: Bool, manga: SourceManga, settings: MangaSourceSettings = .init()) async throws -> MangaBook {
        try await run(apk, command: ["op": "book", "source": source.index, "modern": modern,
                                    "manga": mangaInput(manga)], networking: true, sourceID: source.id, settings: settings)
    }
    static func image(_ apk: Data, source: MangaRuntimeSource, modern: Bool, image: SourceMangaImage, settings: MangaSourceSettings = .init()) async throws -> Data {
        let response: MangaImageEnvelope = try await run(apk, command: ["op": "image", "source": source.index, "modern": modern,
            "image": ["index": image.index, "url": image.url, "imageURL": image.imageURL]], networking: true, sourceID: source.id, settings: settings)
        guard let data = Data(base64Encoded: response.bodyBase64), !data.isEmpty, data.count <= 16_000_000 else { throw ArtworkError.invalidData }
        return data
    }
    static func sourceSettings(_ apk: Data, source: MangaRuntimeSource, modern: Bool, settings: MangaSourceSettings) async throws -> MangaSourceSettingsSchema {
        try await run(apk, command: ["op": "settings", "source": source.index, "modern": modern], networking: false, sourceID: source.id, settings: settings)
    }
    private static func run<T: Decodable>(_ apk: Data, command inputCommand: [String: Any], networking: Bool,
                                         sourceID: String? = nil, settings: MangaSourceSettings = .init()) async throws -> T {
        var command = inputCommand
        command["timeZoneID"] = TimeZone.current.identifier
        // Locale.getDefault() in extensions: the device's language and region.
        command["localeID"] = Locale.current.identifier
        command["httpUserAgent"] = MangaSourceCookieJar.browserUserAgent
        if let sourceID {
            let encoded = try settings.encoded()
            guard let object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] else { throw MangaExtensionError.invalidSourceSettings }
            command["settingsSourceID"] = sourceID
            command["settings"] = object["values"]
            if let folder = cacheDirectory(sourceID: sourceID) { command["cacheDirectory"] = folder.path }
            // Check runs over many sources start each one fresh and keep none.
            if quietSourceLoad { command["bulkSearch"] = true }
            else if networking && attended { command["keepSession"] = true }
        }
        let input = try JSONSerialization.data(withJSONObject: command)
        guard let json = String(data: input, encoding: .utf8) else { throw MangaExtensionError.runtimeFailure }
        let digest = SHA256.hash(data: apk).map { String(format: "%02x", $0) }.joined()
        let defersChecks = quietSourceLoad
        let searchingSources = bulkSearch
        let priority: Operation.QueuePriority = readerContinuation ? .veryHigh : searchingSources ? .high : .normal
        let host = MangaRuntimeHTTP(networking: networking, sourceKey: sessionKey(apkSHA256: digest, sourceID: sourceID ?? "inspection"),
                                    showsChecks: attended && !defersChecks, bulkSearch: searchingSources, trail: trail)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                schedule(bulkSource: defersChecks ? sourceID : nil, priority: priority) {
                    host.begin()
                    defer { host.finish() }
                    do {
                        try host.checkCancellation()
                        let response: Data = try apk.withUnsafeBytes { bytes in
                            try json.withCString { command in
                                let pointer = ac_manga_execute(bytes.bindMemory(to: UInt8.self).baseAddress, apk.count, command,
                                    mangaHTTPCallback, mangaHTTPRelease, Unmanaged.passUnretained(host).toOpaque())
                                guard let pointer else { throw MangaExtensionError.runtimeFailure }
                                defer { ac_manga_free_string(pointer) }
                                return Data(bytes: pointer, count: strlen(pointer))
                            }
                        }
                        try host.checkCancellation()
                        if defersChecks && host.deferredSiteCheck { throw MangaExtensionError.websiteVerification }
                        let envelope = try JSONDecoder().decode(MangaRuntimeEnvelope<T>.self, from: response)
                        guard envelope.ok, let value = envelope.data else {
                            // Raw VM errors can contain credentials. The diagnostic
                            // contains only a bounded host API identifier and kind.
                            // A recorded bot-check answer explains any later parse failure.
                            if let failure = host.failure, MangaExtensionError.needsWebsiteVerification(failure) { throw failure }
                            // A runtime gap is AniNext's whatever the website said; otherwise
                            // an HTTP error or network failure the host saw explains why the
                            // extension then could not read the response.
                            if let diagnostic = envelope.diagnostic, MangaFailureOrigin.of(diagnostic) == .aniNext { throw diagnostic }
                            if let failure = host.failure { throw failure }
                            if let diagnostic = envelope.diagnostic { throw diagnostic }
                            throw MangaExtensionError.runtimeFailure
                        }
                        continuation.resume(returning: value)
                    } catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: { host.cancel() }
    }
}

private struct MangaImageEnvelope: Decodable { let bodyBase64: String }
/// The part of a browser command a request trail names.
private struct MangaTrailBrowserStep: Decodable { let op: String; let url: String? }
private struct MangaRuntimeEnvelope<T: Decodable>: Decodable { let ok: Bool; let data: T?; let diagnostic: MangaRuntimeIssue? }
private let mangaHTTPCallback: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>? = { context, input in
    guard let context, let input else { return nil }
    return Unmanaged<MangaRuntimeHTTP>.fromOpaque(context).takeUnretainedValue().request(input)
}
private let mangaHTTPRelease: @convention(c) (UnsafeMutablePointer<CChar>?) -> Void = { free($0) }

/// Passes site-check visibility to the call it belongs to, which is made
/// after the browser that reports it.
private final class MangaCheckTimer: @unchecked Sendable {
    weak var owner: MangaRuntimeHTTP?
    func changed(_ visible: Bool) { owner?.checkVisible(visible) }
}

private final class MangaRuntimeHTTP: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lifetime = AppDataSession()
    private struct Request: Decodable { let url: String; let method: String; let headers: [[String]]; let body: String?; let bodyBase64: String?
        /// Answer with the website's redirect instead of following it.
        let stay: Bool?
    }
    private let networking: Bool
    private let sourceKey: String
    private let browser: MangaRuntimeBrowser
    private let trail: MangaRequestTrail?
    private var started = Date()
    /// Raised once a search opens the website itself: it draws the page.
    private var stepSeconds: TimeInterval
    private static let bulkPageSeconds: TimeInterval = 40
    private let bulkSearch: Bool
    private let lock = NSLock()
    /// Time the person has spent on a site check, which the limit leaves
    /// out (up to three minutes), and when the open one appeared.
    private var checkTime: TimeInterval = 0
    private var checkSince: Date?
    private var deadline: Date {
        lock.lock(); defer { lock.unlock() }
        let open = checkSince.map { Date().timeIntervalSince($0) } ?? 0
        return started.addingTimeInterval(stepSeconds + min(180, checkTime + open))
    }
    private var stopped = false
    private var storedFailure: Error?
    private var siteCheckRequested = false
    var deferredSiteCheck: Bool { lock.lock(); defer { lock.unlock() }; return siteCheckRequested }
    private var requestCount = 0
    private var transferred = 0
    /// One response's size. Kemono-style sources (Coomer, Pawchive) load a
    /// site's whole creator list in one response; 16 MB stopped them, and
    /// the runtime now decodes and sorts a 31 MB list in about 1 GB.
    static let responseLimit = 32_000_000
    private var ownedSession: URLSession?
    private var requests: [Int: MangaNetworkRequest] = [:]
    init(networking: Bool, sourceKey: String, showsChecks: Bool = false, bulkSearch: Bool = false, trail: MangaRequestTrail? = nil) {
        self.bulkSearch = bulkSearch
        stepSeconds = bulkSearch ? 12 : MangaExtensionError.stepSeconds
        self.networking = networking; self.sourceKey = sourceKey; self.trail = trail
        let timer = MangaCheckTimer()
        self.browser = MangaRuntimeBrowser(sourceKey: sourceKey, showsChecks: showsChecks, onCheck: { timer.changed($0) })
        super.init()
        timer.owner = self
    }
    func begin() {
        guard bulkSearch else { return }
        lock.lock()
        started = Date()
        lock.unlock()
    }
    fileprivate func checkVisible(_ visible: Bool) {
        lock.lock(); defer { lock.unlock() }
        if visible {
            if checkSince == nil { checkSince = Date() }
        } else if let since = checkSince {
            checkTime += Date().timeIntervalSince(since); checkSince = nil
        }
    }
    var failure: Error? { lock.lock(); defer { lock.unlock() }; return storedFailure }
    private var session: URLSession {
        lock.lock(); defer { lock.unlock() }
        if let ownedSession { return ownedSession }
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil; config.urlCache = nil
        config.httpShouldSetCookies = false; config.httpCookieStorage = nil
        // As Mihon's client: 30 s without data, two minutes for one request
        // (a 32 MB creator list needs more than 25 s on a slow connection).
        config.timeoutIntervalForRequest = 30; config.timeoutIntervalForResource = 120
        config.httpMaximumConnectionsPerHost = 2
        let value = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        AppNetworkSessions.shared.register(value)
        ownedSession = value; return value
    }
    func finish() { lock.lock(); let value = ownedSession; ownedSession = nil; lock.unlock(); value?.invalidateAndCancel(); browser.finish() }
    func cancel() { lock.lock(); stopped = true; let value = ownedSession; lock.unlock(); value?.invalidateAndCancel(); browser.finish() }
    func checkCancellation() throws {
        try lifetime.check()
        lock.lock(); let cancelled = stopped; lock.unlock()
        if cancelled { throw CancellationError() }
        if Date() >= deadline { throw deadlineError }
    }
    private var deadlineError: Error {
        if bulkSearch { return ServiceError.message("This source is taking too long. Open it to finish searching.") }
        return MangaExtensionError.timeLimit
    }
    private func record(_ error: Error) { lock.lock(); if storedFailure == nil { storedFailure = error }; lock.unlock() }
    /// Public websites only, over https. Android lets extensions use plain
    /// http links (some image hosts still do); iOS blocks cleartext loads, so
    /// those go to the same address over https instead.
    private func validURL(_ text: String) -> URL? {
        guard var parts = URLComponents(string: text) else { return nil }
        if parts.scheme?.lowercased() == "http", parts.port == nil || parts.port == 80 {
            parts.scheme = "https"; parts.port = nil
        }
        guard parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.port == nil || parts.port == 443, let host = parts.host,
              SeanimeNetworkPolicy.publicHost(host) != nil else { return nil }
        return parts.url
    }
    /// Why a request was refused: self-hosted sources (Komga, LANraragi,
    /// Stash) start out pointing at a local or private address.
    private func refusal(_ text: String) -> MangaExtensionError {
        guard let host = URLComponents(string: text)?.host, !host.isEmpty else { return .sourceUnavailable }
        return SeanimeNetworkPolicy.publicHost(host) == nil ? .privateAddress : .sourceUnavailable
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, let safe = validURL(url.absoluteString) else { completionHandler(nil); return }
        var redirected = request
        redirected.url = safe
        saveCookies(response)
        lock.lock(); let stays = requests[task.taskIdentifier]?.stays == true; lock.unlock()
        if stays { completionHandler(nil); return }
        redirected.setValue(nil, forHTTPHeaderField: "Cookie")
        if request.url?.host?.lowercased() != response.url?.host?.lowercased() {
            // Never forward extension credentials across a redirect to another host.
            redirected.allHTTPHeaderFields = redirected.allHTTPHeaderFields?.filter { key, _ in
                !["authorization", "proxy-authorization", "cookie", "x-api-key"].contains(key.lowercased())
            }
        }
        applyCookies(to: &redirected)
        completionHandler(redirected)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        lock.lock()
        let request = requests[dataTask.taskIdentifier]
        request?.response = response as? HTTPURLResponse
        let oversized = response.expectedContentLength > MangaRuntimeHTTP.responseLimit
        if oversized { request?.error = MangaExtensionError.oversized }
        lock.unlock()
        if let response = response as? HTTPURLResponse { saveCookies(response) }
        completionHandler(oversized ? .cancel : .allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let request = requests[dataTask.taskIdentifier]
        transferred += data.count
        let oversized = (request?.data.count ?? 0) + data.count > MangaRuntimeHTTP.responseLimit || transferred > 64_000_000
        if oversized { request?.error = MangaExtensionError.oversized }
        else { request?.data.append(data) }
        lock.unlock()
        if oversized { dataTask.cancel() }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock(); let request = requests.removeValue(forKey: task.taskIdentifier); lock.unlock()
        guard let request else { return }
        request.result.set(data: request.data, response: request.response, error: request.error ?? error)
        request.semaphore.signal()
    }
    func request(_ input: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? {
        // What the trail calls this request once it is known, and when it began.
        var asked: String?
        let began = Date()
        do {
            if bulkSearch && deferredSiteCheck { throw MangaExtensionError.websiteVerification }
            try checkCancellation()
            guard networking else { throw MangaExtensionError.runtimeFailure }
            let request = try JSONDecoder().decode(Request.self, from: Data(bytes: input, count: strlen(input)))
            let forBrowser = request.method == "AC_BROWSER" && request.url == "ac-manga-browser://command"
            let body = try MangaRuntimeRequestBody.decode(text: request.body, base64: request.bodyBase64,
                                                          limit: forBrowser ? MangaBrowserLimit.command : MangaRuntimeRequestBody.limit)
            if forBrowser, let body {
                if trail != nil || bulkSearch && stepSeconds < Self.bulkPageSeconds,
                   let step = try? JSONDecoder().decode(MangaTrailBrowserStep.self, from: body) {
                    asked = "Web view \(step.op)" + (step.url.map { " " + MangaRequestTrail.address($0) } ?? "")
                    if step.op == "load" {
                        trail?.add(asked ?? "")
                        if bulkSearch { lock.lock(); stepSeconds = Self.bulkPageSeconds; lock.unlock() }
                    }
                }
                let data: Data
                do { data = try browser.request(body, remaining: deadline.timeIntervalSinceNow) }
                catch MangaExtensionError.websiteVerification {
                    lock.lock(); siteCheckRequested = true; lock.unlock()
                    throw MangaExtensionError.websiteVerification
                }
                let result = try JSONSerialization.data(withJSONObject: ["code": 200, "headers": [], "bodyBase64": data.base64EncodedString()])
                return String(decoding: result, as: UTF8.self).withCString { strdup($0) }
            }
            guard ["GET", "POST", "HEAD", "PUT", "PATCH", "DELETE", "OPTIONS"].contains(request.method) else { throw MangaExtensionError.sourceUnavailable }
            guard let url = validURL(request.url) else {
                asked = "\(request.method) \(MangaRequestTrail.address(request.url))"
                throw refusal(request.url)
            }
            asked = "\(request.method) \(MangaRequestTrail.address(url.absoluteString))"
            lock.lock(); requestCount += 1; let count = requestCount; lock.unlock()
            guard count <= MangaExtensionError.maxRequestsPerStep else { throw MangaExtensionError.requestLimit }
            var outbound = URLRequest(url: url); outbound.httpMethod = request.method
            outbound.httpBody = body
            outbound.timeoutInterval = max(1, min(30, deadline.timeIntervalSinceNow))
            outbound.setValue(MangaSourceCookieJar.browserUserAgent, forHTTPHeaderField: "User-Agent")
            for pair in request.headers where pair.count == 2 {
                guard !["host", "content-length", "connection", "accept-encoding"].contains(pair[0].lowercased()) else { continue }
                outbound.setValue(pair[1], forHTTPHeaderField: pair[0])
            }
            applyCookies(to: &outbound)
            let pending = MangaNetworkRequest()
            pending.stays = request.stay == true
            let task = session.dataTask(with: outbound)
            lock.lock(); requests[task.taskIdentifier] = pending; lock.unlock()
            task.resume()
            let wait = deadline.timeIntervalSinceNow
            guard pending.semaphore.wait(timeout: .now() + max(1, min(122, wait))) == .success else {
                // Waiting stopped at the step's limit, not the website's.
                task.cancel(); throw wait <= 122 ? deadlineError : URLError(.timedOut)
            }
            try checkCancellation()
            let (data, response) = try pending.result.get()
            let headers = response.allHeaderFields.compactMap { key, value -> [String]? in
                guard let key = key as? String else { return nil }; return [key, String(describing: value)]
            }.filter { !["content-encoding", "content-length"].contains($0[0].lowercased()) }
            if response.statusCode >= 400 {
                let challenge = MangaWebsiteCheck.isChallenge(response, body: data)
                if challenge {
                    if bulkSearch {
                        lock.lock(); siteCheckRequested = true; lock.unlock()
                    }
                    MangaWebsiteCheck.noteChallenge(source: sourceKey, url: MangaWebsiteCheck.verificationPage(for: url, response: response, body: data))
                }
                record(challenge ? MangaExtensionError.websiteVerification : MangaRuntimeIssue(kind: "httpStatus", status: response.statusCode))
            }
            if let trail, let asked {
                let type = response.value(forHTTPHeaderField: "Content-Type")?.split(separator: ";").first
                    .map { $0.trimmingCharacters(in: .whitespaces) } ?? "no type"
                var line = "\(asked) → \(response.statusCode) \(type), \(MangaRequestTrail.size(data.count)), \(MangaRequestTrail.milliseconds(since: began)) ms"
                if let final = response.url?.absoluteString, final != url.absoluteString { line += ", ended at " + MangaRequestTrail.address(final) }
                if let title = MangaRequestTrail.title(data, type: type) { line += " “\(title)”" }
                trail.add(line)
            }
            var payload: [String: Any] = ["code": response.statusCode, "headers": headers, "bodyBase64": data.base64EncodedString()]
            // Where any redirects ended: extensions read response.request.url
            // (MangaKatana's single-result search lands on the series page).
            if let final = response.url?.absoluteString, final != request.url { payload["url"] = final }
            let result = try JSONSerialization.data(withJSONObject: payload)
            return String(data: result, encoding: .utf8).flatMap { strdup($0) }
        } catch {
            let failure = bulkSearch && (error as? URLError)?.code == .timedOut ? deadlineError : error
            record(failure)
            if let trail, let asked {
                trail.add("\(asked) → failed after \(MangaRequestTrail.milliseconds(since: began)) ms: \(MangaRequestTrail.reason(error))")
            }
            return strdup("{\"code\":599,\"headers\":[],\"bodyBase64\":\"\"}")
        }
    }
    private func applyCookies(to request: inout URLRequest) {
        guard let url = request.url,
              let header = MangaSourceCookieJar.shared.header(source: sourceKey, url: url) else { return }
        // Explicit source cookies retain precedence. Session cookies otherwise
        // follow the same domain/path rules on initial requests and redirects.
        request.setValue(MangaSourceCookieJar.merging(explicit: request.value(forHTTPHeaderField: "Cookie"), session: header), forHTTPHeaderField: "Cookie")
        if header.split(separator: ";").contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("cf_clearance=") }) {
            request.setValue(MangaSourceCookieJar.browserUserAgent, forHTTPHeaderField: "User-Agent")
        }
    }
    private func saveCookies(_ response: HTTPURLResponse) {
        guard let url = response.url else { return }
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, pair in
            if let key = pair.key as? String { result[key] = String(describing: pair.value) }
        }
        try? lifetime.perform { MangaSourceCookieJar.shared.receive(source: sourceKey, url: url, headers: headers) }
    }
}

/// Mutable buffers are touched only under the owning delegate's lock.
private final class MangaNetworkRequest {
    var data = Data()
    var response: HTTPURLResponse?
    var error: Error?
    /// The source wants a redirect itself, not the page it leads to.
    var stays = false
    let result = MangaHTTPResult()
    let semaphore = DispatchSemaphore(value: 0)
}

private final class MangaHTTPResult: @unchecked Sendable {
    private let lock = NSLock()
    private var value: (Data?, URLResponse?, Error?) = (nil, nil, nil)
    func set(data: Data?, response: URLResponse?, error: Error?) { lock.lock(); value = (data, response, error); lock.unlock() }
    func get() throws -> (Data, HTTPURLResponse) {
        lock.lock(); let (data, response, error) = value; lock.unlock()
        if let error { throw error }
        guard let data, let response = response as? HTTPURLResponse else { throw ServiceError.invalidResponse }
        return (data, response)
    }
}

// Shared by normal HTTPS and internal browser messages. Raw bytes take
// precedence, and invalid raw payloads must never fall back to altered text.
enum MangaRuntimeRequestBody {
    static let limit = 1_000_000

    static func decode(text: String?, base64: String?, limit: Int = limit) throws -> Data? {
        if let base64 {
            guard base64.utf8.count <= ((limit + 2) / 3) * 4,
                  let bytes = Data(base64Encoded: base64), bytes.count <= limit else {
                throw MangaExtensionError.oversized
            }
            return bytes
        }
        guard let text else { return nil }
        guard text.utf8.count <= limit else { throw MangaExtensionError.oversized }
        return Data(text.utf8)
    }
}

/// Recognises bot-check pages (Cloudflare and similar) so the reader can ask
/// for website verification instead of reporting a generic HTTP error.
enum MangaWebsiteCheck {
    private final class Pages: @unchecked Sendable {
        let lock = NSLock()
        var urls: [String: URL] = [:]
    }
    private static let pages = Pages()
    /// The page a source's request was challenged on, so verification opens
    /// there: some sites only guard search or chapter pages, not the home page.
    static func noteChallenge(source: String, url: URL) {
        pages.lock.lock(); pages.urls[source] = url; pages.lock.unlock()
    }
    static func challengedURL(source: String) -> URL? {
        pages.lock.lock(); defer { pages.lock.unlock() }
        return pages.urls[source]
    }
    static func clearChallenge(source: String) {
        pages.lock.lock(); pages.urls[source] = nil; pages.lock.unlock()
    }
    /// The page to open for verification. An API that answers with a JSON
    /// captcha error is no page a person can complete: open the check page
    /// it names (Comix: `"challenge":"/@waf/challenge"`), else the site's
    /// front page. HTML challenges open where they happened.
    static func verificationPage(for url: URL, response: HTTPURLResponse, body: Data) -> URL {
        let type = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let first = body.prefix(256).first { ![9, 10, 13, 32].contains($0) }
        guard type.contains("json") || first == UInt8(ascii: "{") || first == UInt8(ascii: "[") else { return url }
        if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            for key in ["challenge", "challenge_url", "challengeUrl", "challenge_path", "challengePath"] {
                guard let value = object[key] as? String,
                      let page = URL(string: value, relativeTo: url)?.absoluteURL,
                      ["http", "https"].contains(page.scheme?.lowercased() ?? ""),
                      page.host?.lowercased() == url.host?.lowercased() else { continue }
                return page
            }
        }
        var front = URLComponents()
        front.scheme = url.scheme; front.host = url.host; front.port = url.port; front.path = "/"
        return front.url ?? url
    }
    static func isChallenge(_ response: HTTPURLResponse, body: Data = Data()) -> Bool {
        guard [403, 429, 503].contains(response.statusCode) else { return false }
        if response.value(forHTTPHeaderField: "cf-mitigated")?.lowercased() == "challenge" { return true }
        let server = response.value(forHTTPHeaderField: "Server")?.lowercased() ?? ""
        if server.contains("cloudflare") || server.contains("ddos-guard") { return true }
        return isChallengeBody(body)
    }

    /// Only the start of the page is inspected: challenge pages and API
    /// captcha answers (MangaFire's `captcha_required`) announce themselves early.
    static func isChallengeBody(_ body: Data) -> Bool {
        let text = String(decoding: body.prefix(4_096), as: UTF8.self).lowercased()
        return ["\"captcha_required\"", "<title>just a moment", "challenge-platform", "cf-chl-", "ddos-guard"]
            .contains { text.contains($0) }
    }
}
