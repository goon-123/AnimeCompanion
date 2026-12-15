import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ArtworkError: LocalizedError, Equatable {
    case invalidURL, invalidData, tooLarge
    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "This image address is unavailable."
        case .invalidData: return "This image could not be opened."
        case .tooLarge: return "This image is too large to open."
        }
    }
}

public struct ArtworkData: Sendable {
    public let data: Data
    public let expiresAt: Date
    /// The server's validators, kept with an archived cover so a refresh can ask whether it changed.
    var etag: String? = nil
    var lastModified: String? = nil
}

/// The result of asking whether a kept cover changed.
public enum CoverCheck: Sendable, Equatable {
    /// The cover is not kept on the device, so there is nothing to check.
    case notKept
    /// It was checked recently enough.
    case recent
    /// The server confirmed the kept picture.
    case unchanged
    /// The server sent a new picture, which replaced the kept one.
    case updated
    /// The server could not be reached or refused. The kept picture stays.
    case unavailable
}

/// Public artwork only. Account and playback sessions never use this session or cache.
public actor ArtworkDataClient {
    private struct Key: Hashable, Sendable { let url: URL; let refresh: Bool }
    private let transport: any HTTPTransport
    /// Library and saved-series covers kept on the device. Nil for injected transports.
    private let archive: CoverArchive?
    private let httpCache: URLCache?
    private var cache = BoundedCache<URL, ArtworkData>(maximumCount: 64, maximumCost: 24_000_000)
    private let requests = RequestCoalescer<Key, ArtworkData>()
    private var generation: UInt64 = 0
    private var refreshing: [URL: UUID] = [:]
    private var latestWrites: [URL: UUID] = [:]

    public init(transport: (any HTTPTransport)? = nil, archive: CoverArchive? = nil) {
        if let transport { self.transport = transport; httpCache = nil; self.archive = archive }
        else {
            self.archive = archive ?? .shared
            let configuration = URLSessionConfiguration.default
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.urlCredentialStorage = nil
            configuration.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 128_000_000,
                                              diskPath: "AnimeCompanion-public-artwork")
            httpCache = configuration.urlCache
            configuration.requestCachePolicy = .useProtocolCachePolicy
            self.transport = URLSessionTransport(session: URLSession(configuration: configuration))
        }
    }
    /// Read public cached bytes without starting a network request.
    public func cachedImage(at url: URL) async -> ArtworkData? {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        if let value = cache.value(for: url) { return value }
        if let value = await archived(url) { return value }
        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let saved = httpCache?.cachedResponse(for: request),
              let response = saved.response as? HTTPURLResponse, response.statusCode == 200,
              !saved.data.isEmpty, saved.data.count <= 12_000_000,
              response.mimeType.map({ $0.lowercased().hasPrefix("image/") || $0 == "application/octet-stream" }) ?? true,
              Self.lifetime(response, now: Date()) > 0 else { return nil }
        let value = ArtworkData(data: saved.data, expiresAt: Date().addingTimeInterval(60))
        cache.insert(value, for: url, cost: saved.data.count, expiresAt: value.expiresAt)
        return value
    }
    /// `keep` stores the downloaded cover on the device (library and saved series).
    public func image(at url: URL, refresh: Bool = false, keep: Bool = false) async throws -> ArtworkData {
        try Task.checkCancellation()
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil else { throw ArtworkError.invalidURL }
        let refresh = refresh || refreshing[url] != nil
        if !refresh, let value = cache.value(for: url) { return value }
        if !refresh, let value = await archived(url) { return value }
        // A retry never joins a normal request that URLCache may be satisfying from disk.
        let value: ArtworkData
        do {
            value = try await requests.value(for: Key(url: url, refresh: refresh)) {
                try await self.fetch(url, refresh: refresh)
            }
        } catch {
            // Offline or a failed retry: a kept cover is still the right picture.
            if !(error is CancellationError), let saved = await archived(url) { return saved }
            throw error
        }
        if keep, let archive { await archive.store(value.data, for: CoverArchive.key(for: url), record: Self.record(value, now: Date())) }
        return value
    }
    /// Ask the server whether a kept cover changed since it was last checked.
    ///
    /// The kept validators go with the request, so an unchanged cover costs a
    /// short reply with no image. A new picture replaces the kept one only when
    /// `accept` says it opens. Offline, a refused request or a broken reply
    /// keeps the picture already on the device.
    public func revalidate(_ url: URL, olderThan age: TimeInterval = 86_400, now: Date = Date(),
                           accept: (@Sendable (Data) -> Bool)? = nil) async -> CoverCheck {
        guard let archive, ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil else { return .notKept }
        let key = CoverArchive.key(for: url)
        guard let record = await archive.record(for: key) else { return .notKept }
        if let checked = record.checkedAt, now.timeIntervalSince(checked) < age, now >= checked { return .recent }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        if let etag = record.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let modified = record.lastModified { request.setValue(modified, forHTTPHeaderField: "If-Modified-Since") }
        let reply: (Data, HTTPURLResponse)
        do { reply = try await transport.data(for: request) } catch { return .unavailable }
        let (data, response) = reply
        var confirmed = record; confirmed.checkedAt = now
        switch response.statusCode {
        case 304:
            await archive.update(confirmed, for: key)
            return .unchanged
        case 200..<300:
            break
        case 404, 410:
            // The cover is gone from the server. Keep showing the kept one, and
            // do not ask again on every refresh.
            await archive.update(confirmed, for: key)
            return .unavailable
        default:
            return .unavailable
        }
        let mime = response.mimeType?.lowercased()
        guard !data.isEmpty, data.count <= 12_000_000,
              mime.map({ $0.hasPrefix("image/") || $0 == "application/octet-stream" }) ?? true else { return .unavailable }
        let fresh = ArtworkData(data: data, expiresAt: now.addingTimeInterval(Self.lifetime(response, now: now)),
                                etag: response.value(forHTTPHeaderField: "ETag"),
                                lastModified: response.value(forHTTPHeaderField: "Last-Modified"))
        if await archive.data(for: key) == data {
            await archive.update(Self.record(fresh, now: now), for: key)
            return .unchanged
        }
        guard accept?(data) ?? true else { return .unavailable }
        generation &+= 1
        await archive.store(data, for: key, record: Self.record(fresh, now: now))
        cache.insert(fresh, for: url, cost: data.count, expiresAt: max(fresh.expiresAt, now.addingTimeInterval(300)), now: now)
        httpCache?.removeCachedResponse(for: URLRequest(url: url))
        return .updated
    }
    private static func record(_ value: ArtworkData, now: Date) -> CoverRecord {
        CoverRecord(etag: value.etag, lastModified: value.lastModified, checkedAt: now)
    }
    /// Keep this cover on the device: from memory when it was just shown,
    /// otherwise downloaded once. Covers already kept cost no request.
    public func keep(_ url: URL) async {
        guard let archive else { return }
        let key = CoverArchive.key(for: url)
        if await archive.contains(key) { return }
        if let value = cache.value(for: url) { await archive.store(value.data, for: key, record: Self.record(value, now: Date())); return }
        _ = try? await image(at: url, keep: true)
    }
    private func archived(_ url: URL) async -> ArtworkData? {
        guard let archive, let data = await archive.data(for: CoverArchive.key(for: url)) else { return nil }
        let value = ArtworkData(data: data, expiresAt: Date().addingTimeInterval(300))
        cache.insert(value, for: url, cost: data.count, expiresAt: value.expiresAt)
        return value
    }
    private func fetch(_ url: URL, refresh: Bool) async throws -> ArtworkData {
        if !refresh, let value = cache.value(for: url) { return value }
        let started = generation
        let write = UUID(); latestWrites[url] = write
        if refresh { refreshing[url] = write; cache.remove(url) }
        defer {
            if refreshing[url] == write { refreshing.removeValue(forKey: url) }
            if latestWrites[url] == write { latestWrites.removeValue(forKey: url) }
        }
        var request = URLRequest(url: url, cachePolicy: refresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy,
                                 timeoutInterval: 25)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.data(for: request)
        try Task.checkCancellation()
        try HTTPValidation.check(response)
        guard !data.isEmpty else { throw ArtworkError.invalidData }
        // This bounds retained bytes after download; it is not a streaming download limit.
        guard data.count <= 12_000_000 else { throw ArtworkError.tooLarge }
        if let mime = response.mimeType?.lowercased(), !mime.hasPrefix("image/"), mime != "application/octet-stream" {
            throw ArtworkError.invalidData
        }
        let now = Date()
        let value = ArtworkData(data: data, expiresAt: now.addingTimeInterval(Self.lifetime(response, now: now)),
                                etag: response.value(forHTTPHeaderField: "ETag"),
                                lastModified: response.value(forHTTPHeaderField: "Last-Modified"))
        if generation == started, latestWrites[url] == write {
            cache.insert(value, for: url, cost: data.count, expiresAt: value.expiresAt, now: now)
        }
        return value
    }
    public func clearMemory() { generation &+= 1; cache.removeAll() }
    public func discard(_ url: URL) async {
        cache.remove(url)
        await archive?.remove(CoverArchive.key(for: url))
        httpCache?.removeCachedResponse(for: URLRequest(url: url))
    }

    /// Keep memory entries no longer than the server allows, with a five-minute ceiling.
    static func lifetime(_ response: HTTPURLResponse, now: Date) -> TimeInterval {
        let control = (response.value(forHTTPHeaderField: "Cache-Control") ?? "").lowercased()
        let directives = control.split(separator: ",").map { directive in
            directive.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        if directives.contains(where: { ["no-store", "no-cache"].contains($0[0]) }) { return 0 }
        if response.value(forHTTPHeaderField: "Vary")?.trimmingCharacters(in: .whitespaces) == "*" { return 0 }
        let suppliedAge = Double(response.value(forHTTPHeaderField: "Age") ?? "0") ?? 0
        guard suppliedAge.isFinite else { return 0 }
        let serverDate = response.value(forHTTPHeaderField: "Date").flatMap(httpDate)
        let age = max(0, suppliedAge, serverDate.map { now.timeIntervalSince($0) } ?? 0)
        if let maxAge = directives.first(where: { $0[0] == "max-age" }) {
            guard maxAge.count == 2 else { return 0 }
            let raw = maxAge[1].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            guard let seconds = Double(raw), seconds.isFinite, age.isFinite else { return 0 }
            return max(0, min(300, seconds - age))
        }
        if let expires = response.value(forHTTPHeaderField: "Expires") {
            guard let date = httpDate(expires) else { return 0 }
            return max(0, min(300, date.timeIntervalSince(now)))
        }
        return 300
    }
    private static func httpDate(_ value: String) -> Date? {
        let format = DateFormatter(); format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0); format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return format.date(from: value)
    }
}

public enum ArtworkSizing {
    /// Bucket pixel dimensions so minor layout changes reuse an existing decoded bitmap.
    public static func pixelLimit(points: Double, scale: Double) -> Int {
        guard points.isFinite, scale.isFinite, points > 0, scale > 0 else { return 128 }
        let pixels = min(3200, points * min(scale, 4))
        return [128, 256, 512, 768, 1024, 1600, 2400, 3200].first { Double($0) >= pixels } ?? 3200
    }
}
