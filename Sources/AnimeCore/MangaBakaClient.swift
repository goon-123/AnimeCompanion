import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private final class MBNoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
private struct MBEnvelope<Value: Decodable>: Decodable { let data: Value }
private struct MBRecommendationRecord: Decodable {
    let series: MangaBakaSeries?
    init(from decoder: Decoder) throws { series = try? MangaBakaSeries(from: decoder) }
}
struct MBRecommendationResponse: Decodable {
    let items: [MangaBakaSeries]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: MBKey.self)
        // This beta endpoint uses `results`; `data` is a supported alternative,
        // not a reason to discard a populated results array.
        let records = try c.decodeIfPresent([MBRecommendationRecord].self, forKey: .results)
            ?? c.decode([MBRecommendationRecord].self, forKey: .data)
        items = records.compactMap(\.series)
        guard records.isEmpty || !items.isEmpty else { throw MangaBakaError.invalidResponse }
    }
}
private struct MBToken: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Double?
}
/// One saved public response (internal for tests).
struct MBCachedPayload: Codable {
    let url: URL
    let date: Date
    let data: Data
}

public actor MangaBakaClient {
    private let persistence = AppDataSession()
    private let transport: any HTTPTransport
    private let spacing: Double
    private let cacheFile: URL?
    private var cache: [URL: MBCachedPayload] = [:]
    /// The saved catalog is read on first use, on the client's own executor,
    /// not by whoever creates the client (the app does that on the main thread at launch).
    private var diskLoaded = false
    private var persistTask: Task<Void, Never>?
    private var pending: [URL: Task<Data, Error>] = [:]
    private var nextRequest = Date.distantPast
    private var nextSearch = Date.distantPast
    private var blockedUntil = Date.distantPast
    public static func publicSession() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCredentialStorage = nil; c.urlCache = nil
        return URLSession(configuration: c, delegate: MBNoRedirects(), delegateQueue: nil)
    }
    public init(transport: (any HTTPTransport)? = nil, directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("MangaBaka", isDirectory: true), minimumRequestInterval: Double = 0.35) {
        self.transport = transport ?? URLSessionTransport(session: Self.publicSession())
        spacing = max(0, minimumRequestInterval); cacheFile = directory?.appendingPathComponent("catalog.json")
    }
    private func loadDiskCacheIfNeeded() {
        guard !diskLoaded else { return }
        diskLoaded = true
        if let file = cacheFile, let bytes = try? Data(contentsOf: file), bytes.count <= 9_000_000,
           let records = try? JSONDecoder().decode([MBCachedPayload].self, from: bytes) {
            for record in records.prefix(60) where record.url.host == "api.mangabaka.org" && !record.url.path.contains("/my/") && Date().timeIntervalSince(record.date) < 86400 {
                // Anything fetched this session is newer than the saved copy.
                if cache[record.url] == nil { cache[record.url] = record }
            }
        }
    }
    public static func browseURL(_ query: MangaBakaQuery, page: Int, limit: Int, includeAdult: Bool, now: Date = Date()) -> URL {
        browseURL(query, page: page, limit: limit, contentFilter: .legacy(includeAdult: includeAdult), now: now)
    }
    public static func browseURL(_ query: MangaBakaQuery, page: Int, limit: Int, contentFilter: MangaBakaContentFilter, now: Date = Date()) -> URL {
        let searching = !query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // /v1/genres and /v1/tags supply the legacy facet vocabulary. The v2
        // search schema rejects `genre`; use its supported v1 search contract
        // for taxonomy filters while retaining v2 for the other catalog rails.
        let taxonomyFilters = !query.genres.isEmpty || !query.tags.isEmpty || !query.excludedTags.isEmpty
            || (query.publisher != nil && query.publisher?.id == nil)
        var path = taxonomyFilters ? "/v1/series/search" : "/v2/series/search"
        if let discoveryPath = query.discoveryPath { path = discoveryPath }
        var c = URLComponents(string: "https://api.mangabaka.org" + path)!
        // Discovery endpoints return one selection of at most 20 titles, not
        // the 100-item pages accepted by catalog search.
        let maximumLimit = query.discoveryPath == nil ? 100 : 20
        var items = [URLQueryItem(name: "limit", value: String(min(maximumLimit, max(1, limit))))]
        if query.discoveryPath != nil && query.shelf == .rising { items.append(.init(name: "window_days", value: "7")) }
        let ratings = query.allowedRatings(contentFilter: contentFilter).map(\.rawValue)
        if path.hasSuffix("/hidden-gems") {
            for rating in MangaBakaContentRating.allCases where !ratings.contains(rating.rawValue) {
                items.append(.init(name: "not_content_rating", value: rating.rawValue))
            }
        } else {
            for rating in ratings { items.append(.init(name: "content_rating", value: rating)) }
        }
        if path.hasSuffix("/search") {
            items.append(.init(name: "page", value: String(min(10000, max(1, page)))))
            if !searching { items.append(.init(name: "sort_by", value: query.shelf.sort)) }
            if searching { items.append(.init(name: "q", value: String(query.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))) }
            if let format = query.format { items.append(.init(name: "type", value: format.rawValue)) }
            if let status = query.status { items.append(.init(name: "status", value: status)) }
            for genre in query.genres { items.append(.init(name: "genre", value: genre.value)) }
            for tag in query.tags { if let id = tag.id { items.append(.init(name: "tag", value: String(id))) } }
            for tag in query.excludedTags { if let id = tag.id { items.append(.init(name: "tag_not", value: String(id))) } }
            if let publisher = query.publisher {
                if let id = publisher.id { items.append(.init(name: "publisher_id", value: String(id))) }
                else { items.append(.init(name: "publisher", value: publisher.name)) }
            }
            if query.shelf == .topRated { items.append(.init(name: "rating_lower", value: "1")) }
            if query.shelf == .newReleases {
                let f = ISO8601DateFormatter(); f.formatOptions = [.withFullDate]
                items.append(.init(name: "published_start_date_lower", value: f.string(from: now.addingTimeInterval(-365 * 86400))))
            }
        }
        c.queryItems = items
        return c.url!
    }
    public func browse(_ query: MangaBakaQuery, page: Int = 1, limit: Int = 24, includeAdult: Bool, refresh: Bool = false) async throws -> MangaBakaPage<MangaBakaSeries> {
        try await browse(query, page: page, limit: limit, contentFilter: .legacy(includeAdult: includeAdult), refresh: refresh)
    }
    public func browse(_ query: MangaBakaQuery, page: Int = 1, limit: Int = 24, contentFilter: MangaBakaContentFilter, refresh: Bool = false) async throws -> MangaBakaPage<MangaBakaSeries> {
        guard query.shelf != .recommended else { throw MangaBakaError.message("Connect MangaBaka to load personal recommendations.") }
        if let publisher = query.publisher, publisher.id == nil, publisher.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw MangaBakaError.message("This publisher is missing its identity.")
        }
        guard !query.allowedRatings(contentFilter: contentFilter).isEmpty else { throw MangaBakaError.message("Enable a matching MangaBaka content rating in Browsing & content.") }
        let discovery = query.discoveryPath != nil
        if discovery && page > 1 { return .init(selection: []) }
        let url = Self.browseURL(query, page: page, limit: limit, contentFilter: contentFilter)
        var responseURL = url
        let data: Data
        do { data = try await publicData(url, refresh: refresh) }
        catch MangaBakaError.http(404) where discovery {
            // Retry the same selection's documented full response contract.
            // Keep the exact limit and rating filters; never substitute a
            // popular/search rail or silently open a different category.
            var alternate = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            alternate.queryItems = (alternate.queryItems ?? []) + [.init(name: "schema", value: "full")]
            responseURL = alternate.url!
            do { data = try await publicData(responseURL, refresh: refresh) }
            catch MangaBakaError.http(404) {
                throw MangaBakaError.message("MangaBaka’s \(query.shelf.label) selection is temporarily unavailable. Pull to refresh to try again.")
            }
        }
        do {
            let result = try decode(MangaBakaPage<MangaBakaSeries>.self, data)
            if responseURL != url {
                // A validated recovery should not repeat the failed request on
                // every visit. Reuse the normal bounded public-cache lifetime.
                cache[url] = MBCachedPayload(url: url, date: Date(), data: data); trimCache()
            }
            guard discovery else { return result }
            var seen = Set<Int>()
            return .init(selection: result.items.filter { query.includes($0, contentFilter: contentFilter) && seen.insert($0.id).inserted })
        } catch { cache[url] = nil; cache[responseURL] = nil; trimCache(); throw error }
    }
    /// The saved copy of a catalog page, without a request: what a page shows
    /// on its first frame while `browse` checks for something newer.
    public func cachedBrowse(_ query: MangaBakaQuery, page: Int = 1, limit: Int = 24, contentFilter: MangaBakaContentFilter) -> MangaBakaPage<MangaBakaSeries>? {
        guard query.shelf != .recommended, !query.allowedRatings(contentFilter: contentFilter).isEmpty else { return nil }
        let discovery = query.discoveryPath != nil
        if discovery && page > 1 { return nil }
        guard let data = cachedPublicData(Self.browseURL(query, page: page, limit: limit, contentFilter: contentFilter)),
              let result = try? decode(MangaBakaPage<MangaBakaSeries>.self, data) else { return nil }
        guard discovery else { return result }
        var seen = Set<Int>()
        return .init(selection: result.items.filter { query.includes($0, contentFilter: contentFilter) && seen.insert($0.id).inserted })
    }
    /// A saved feed's first page, with MangaBaka's response so the feed can keep
    /// its own longer-lived copy. The response is nil if it was not kept.
    public func feedPage(_ query: MangaBakaQuery, limit: Int, contentFilter: MangaBakaContentFilter, refresh: Bool = false) async throws -> (items: [MangaBakaSeries], data: Data?) {
        let page = try await browse(query, page: 1, limit: limit, contentFilter: contentFilter, refresh: refresh)
        return (page.items, cache[Self.browseURL(query, page: 1, limit: limit, contentFilter: contentFilter)]?.data)
    }
    public func genres(refresh: Bool = false) async throws -> [MangaBakaGenre] {
        let bytes = try await publicData(api("/v1/genres"), refresh: refresh)
        return try decode(MBEnvelope<[MangaBakaGenre]>.self, bytes).data.filter { !$0.value.isEmpty }
    }
    public func tags(refresh: Bool = false) async throws -> [MangaBakaTag] {
        let bytes = try await publicData(api("/v1/tags"), refresh: refresh)
        return try decode(MBEnvelope<[MangaBakaTag]>.self, bytes).data.filter { $0.id != nil && !$0.name.isEmpty }
    }
    public func covers(id: Int, page: Int = 1, refresh: Bool = false) async throws -> MangaBakaPage<MangaBakaCoverImage> {
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        var c = URLComponents(url: api("/v1/series/\(id)/images"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "page", value: String(max(1, page))), .init(name: "limit", value: "40")]
        let bytes = try await publicData(c.url!, refresh: refresh)
        let result = try decode(MangaBakaPage<MangaBakaCoverImage>.self, bytes)
        guard result.items.allSatisfy({ $0.seriesID == nil || $0.seriesID == id }) else { throw MangaBakaError.invalidResponse }
        return result
    }
    public func related(id: Int, kind: MangaBakaRelatedKind, includeAdult: Bool, refresh: Bool = false) async throws -> [MangaBakaRelatedSeries] {
        try await related(id: id, kind: kind, contentFilter: .legacy(includeAdult: includeAdult), refresh: refresh)
    }
    public func related(id: Int, kind: MangaBakaRelatedKind, contentFilter: MangaBakaContentFilter, refresh: Bool = false) async throws -> [MangaBakaRelatedSeries] {
        guard !contentFilter.ratings.isEmpty else { return [] }
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        let version = kind == .relationships ? "v1" : "v2"
        var c = URLComponents(url: api("/\(version)/series/\(id)/\(kind.rawValue)"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "limit", value: "24")]
        for rating in MangaBakaQuery().allowedRatings(contentFilter: contentFilter) {
            c.queryItems?.append(.init(name: "content_rating", value: rating.rawValue))
        }
        let bytes = try await publicData(c.url!, refresh: refresh)
        let list = try decode(MBEnvelope<[MangaBakaRelatedSeries]>.self, bytes).data
        var seen = Set<Int>()
        return list.filter { $0.id != id && $0.series.isVisible(contentFilter: contentFilter) && seen.insert($0.id).inserted }
    }
    /// Resolve the written work's AniList ID, which is distinct from both the
    /// parent anime ID and MangaBaka's series ID. Titles are never guessed.
    public func series(anilistID: Int, refresh: Bool = false) async throws -> [MangaBakaSeries] {
        guard anilistID > 0 else { throw MangaBakaError.invalidResponse }
        let url = api("/v1/source/anilist/\(anilistID)")
        let data: Data
        do { data = try await publicData(url, refresh: refresh) }
        catch MangaBakaError.http(404) { return [] }
        do {
            let lookup = try decode(MBEnvelope<MBAniListSourceLookup>.self, data).data
            let records = lookup.series.filter { $0.state == nil || $0.state == "active" }.map(\.record)
            guard records.allSatisfy({ $0.anilistID == anilistID }) else { throw MangaBakaError.invalidResponse }
            var seen = Set<Int>()
            return records.filter { seen.insert($0.id).inserted }
        } catch { cache[url] = nil; trimCache(); throw error }
    }
    public func details(id: Int, refresh: Bool = false) async throws -> MangaBakaSeries {
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        // v1 still supplies the richer genres, publisher links and full detail metadata.
        let url = URL(string: "https://api.mangabaka.org/v1/series/\(id)")!
        let data = try await publicData(url, refresh: refresh)
        do {
            let record = try decode(MBEnvelope<MangaBakaSeries>.self, data).data
            guard record.id == id else { throw MangaBakaError.invalidResponse }
            return record
        } catch { cache[url] = nil; trimCache(); throw error }
    }
    public func profile(_ credential: MangaBakaCredential) async throws -> MangaBakaProfile {
        try decode(MBEnvelope<MangaBakaProfile>.self, await request(api("/v1/my/profile"), credential: credential)).data
    }
    public func library(_ credential: MangaBakaCredential, page: Int, state: String?) async throws -> MangaBakaPage<MangaBakaLibraryEntry> {
        var c = URLComponents(url: api("/v1/my/library"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "page", value: String(max(1, page))), .init(name: "limit", value: "40")]
        if let state { c.queryItems?.append(.init(name: "state", value: state)) }
        let result = try decode(MangaBakaPage<MangaBakaLibraryEntry>.self, await request(c.url!, credential: credential))
        guard result.items.allSatisfy({ $0.id > 0 && $0.series != nil }) else { throw MangaBakaError.invalidResponse }
        return result.withLibraryPaging(requestedPage: max(1, page), limit: 40)
    }
    public func entry(id: Int, credential: MangaBakaCredential) async throws -> MangaBakaLibraryEntry? {
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        do {
            let record = try decode(MBEnvelope<MangaBakaLibraryEntry>.self, await request(api("/v1/my/library/\(id)"), credential: credential)).data
            guard record.seriesID == nil || record.seriesID == id else { throw MangaBakaError.invalidResponse }
            return record
        } catch MangaBakaError.http(404) { return nil }
    }
    public func recommendations(_ credential: MangaBakaCredential, includeAdult: Bool) async throws -> [MangaBakaSeries] {
        try await recommendationPayload(credential, includeAdult: includeAdult).records()
    }
    public func recommendationPayload(_ credential: MangaBakaCredential, includeAdult: Bool) async throws -> MangaBakaRecommendationPayload {
        try await recommendationPayload(credential, contentFilter: .legacy(includeAdult: includeAdult))
    }
    public func recommendationPayload(_ credential: MangaBakaCredential, contentFilter: MangaBakaContentFilter) async throws -> MangaBakaRecommendationPayload {
        guard !contentFilter.ratings.isEmpty else { throw MangaBakaError.message("Enable a MangaBaka content rating before refreshing recommendations.") }
        var c = URLComponents(url: api("/v1/my/series/recommendations"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "limit", value: "24")]
        for rating in MangaBakaContentRating.allCases where contentFilter.ratings.contains(rating) { c.queryItems?.append(.init(name: "content_rating", value: rating.rawValue)) }
        let response = try await request(c.url!, credential: credential)
        let payload = MangaBakaRecommendationPayload(response: response)
        let unique = try payload.records()
        // Lean recommendation records may omit the catalog content rating,
        // status and score. The content rating must be resolved before the
        // allow-list is applied, rather than silently dropping every otherwise
        // valid recommendation. Status and score are looked up when possible.
        let lean = unique.filter(\.isLean)
        guard !lean.isEmpty else { return payload }
        let required = !contentFilter.includeUnrated && lean.contains { MangaBakaContentRating(rawValue: $0.contentRating ?? "") == nil }
        guard required else {
            guard let details = try? await recommendationDetails(ids: lean.map(\.id)) else { return payload }
            let hydrated = MangaBakaRecommendationPayload(response: response, details: details)
            return (try? hydrated.records()) == nil ? payload : hydrated
        }
        let details = try await recommendationDetails(ids: lean.map(\.id))
        let hydrated = MangaBakaRecommendationPayload(response: response, details: details)
        _ = try hydrated.records()
        return hydrated
    }
    public func recommendationStatus(_ credential: MangaBakaCredential) async throws -> MangaBakaRecommendationStatus {
        try decode(MangaBakaRecommendationStatus.self, await request(api("/v1/my/series/recommendations/status"), credential: credential))
    }
    public func details(ids: [Int]) async throws -> [MangaBakaSeries] {
        let bytes = try await recommendationDetails(ids: ids)
        return try decode(MBEnvelope<[MangaBakaSeries]>.self, bytes).data
    }
    /// The same records as MangaBaka sent them, for a copy kept on the device.
    public func detailRecords(ids: [Int]) async throws -> [Int: Data] {
        Self.splitRecords(try await recommendationDetails(ids: ids))
    }
    static func splitRecords(_ bytes: Data) -> [Int: Data] {
        let values = (try? JSONSerialization.jsonObject(with: bytes) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return values.reduce(into: [:]) { result, value in
            guard let data = try? JSONSerialization.data(withJSONObject: value), let series = series(from: data) else { return }
            result[series.id] = data
        }
    }
    public static func series(from record: Data) -> MangaBakaSeries? { try? JSONDecoder().decode(MangaBakaSeries.self, from: record) }
    private func recommendationDetails(ids: [Int]) async throws -> Data {
        let wanted = Set(ids.filter { $0 > 0 }.prefix(24))
        guard !wanted.isEmpty else { return Data(#"{"data":[]}"#.utf8) }
        var c = URLComponents(url: api("/v1/series/batch"), resolvingAgainstBaseURL: false)!
        c.queryItems = wanted.sorted().map { URLQueryItem(name: "id", value: String($0)) }
        // IDs may come from a private recommendation feed. Send no credentials
        // to this public endpoint or the public catalog cache.
        let bytes = try await request(c.url!)
        let records = try decode(MBEnvelope<[MangaBakaSeries]>.self, bytes).data
        guard records.allSatisfy({ wanted.contains($0.id) }) else { throw MangaBakaError.invalidResponse }
        return bytes
    }
    public func save(id: Int, update: MangaBakaLibraryUpdate, existing: Bool, credential: MangaBakaCredential) async throws {
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        let bytes = try await request(api("/v1/my/library/\(id)"), method: existing ? "PUT" : "POST", body: JSONEncoder().encode(update), credential: credential)
        guard bytes.isEmpty || (try? decode(MBEnvelope<Bool>.self, bytes).data) == true else { throw MangaBakaError.invalidResponse }
    }
    public func updateChapterProgress(id: Int, chapter: Double, credential: MangaBakaCredential, isAllowed: (@Sendable () async -> Bool)? = nil) async throws {
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        let update = try MangaBakaProgressUpdate(chapter: chapter)
        let bytes = try await request(api("/v1/my/library/\(id)"), method: "PATCH", body: JSONEncoder().encode(update), credential: credential, isAllowed: isAllowed)
        guard bytes.isEmpty || (try? decode(MBEnvelope<Bool>.self, bytes).data) == true else { throw MangaBakaError.invalidResponse }
    }
    public func remove(id: Int, credential: MangaBakaCredential) async throws {
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        let bytes = try await request(api("/v1/my/library/\(id)"), method: "DELETE", credential: credential)
        guard bytes.isEmpty || (try? decode(MBEnvelope<Bool>.self, bytes).data) == true else { throw MangaBakaError.invalidResponse }
    }
    public func exchange(code: String, verifier: String, clientID: String) async throws -> MangaBakaCredential {
        try await token(["grant_type": "authorization_code", "code": code, "code_verifier": verifier,
            "code_challenge_method": "S256", "client_id": clientID, "redirect_uri": MangaBakaOAuth.callback.absoluteString, "scope": MangaBakaOAuth.scope], clientID: clientID, fallbackRefresh: nil)
    }
    public func refresh(_ credential: MangaBakaCredential) async throws -> MangaBakaCredential {
        guard let refresh = credential.refreshToken, let client = credential.clientID else { throw MangaBakaError.unauthorized }
        return try await token(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": client, "redirect_uri": MangaBakaOAuth.callback.absoluteString], clientID: client, fallbackRefresh: refresh)
    }
    // MARK: Stacks (public routes; no account needed)

    /// A stack list: Featured, a searched order, or the stacks that hold one series.
    /// Nil for Saved, which lives on the device.
    public static func stacksURL(_ shelf: MangaBakaStackShelf, page: Int, limit: Int, contentFilter: MangaBakaContentFilter,
                                 containing seriesID: Int? = nil) -> URL? {
        var items: [URLQueryItem] = []
        let path: String
        if let seriesID {
            guard seriesID > 0 else { return nil }
            path = "/v2/series/\(seriesID)/stacks"
            items.append(.init(name: "sort_by", value: MangaBakaStackSort.votes.rawValue))
            items.append(.init(name: "spoilers", value: "include"))
        } else if shelf == .featured {
            path = "/v2/stacks"
            items.append(.init(name: "featured", value: "true"))
        } else if let sort = shelf.sort {
            path = "/v2/stacks/search"
            items.append(.init(name: "sort_by", value: sort.rawValue))
            items.append(.init(name: "spoilers", value: "include"))
        } else { return nil }
        items.append(.init(name: "page", value: String(min(500, max(1, page)))))
        items.append(.init(name: "limit", value: String(min(50, max(1, limit)))))
        // Preview covers follow the person's content settings.
        for rating in MangaBakaQuery().allowedRatings(contentFilter: contentFilter) {
            items.append(.init(name: "content_rating", value: rating.rawValue))
        }
        var c = URLComponents(string: "https://api.mangabaka.org" + path)!
        c.queryItems = items
        return c.url
    }
    public func stacks(_ shelf: MangaBakaStackShelf, page: Int = 1, limit: Int = 24, contentFilter: MangaBakaContentFilter,
                       containing seriesID: Int? = nil, refresh: Bool = false) async throws -> MangaBakaPage<MangaBakaStack> {
        guard !contentFilter.ratings.isEmpty else { return .init(selection: []) }
        guard let url = Self.stacksURL(shelf, page: page, limit: limit, contentFilter: contentFilter, containing: seriesID) else {
            return .init(selection: [])
        }
        let data = try await publicData(url, refresh: refresh)
        do {
            var seen = Set<Int>()
            return try decode(MangaBakaPage<MangaBakaStack>.self, data)
                .keeping { $0.isVisible(contentFilter: contentFilter) && seen.insert($0.id).inserted }
        } catch { cache[url] = nil; trimCache(); throw error }
    }
    /// The saved copy of a stack list page, without a request.
    public func cachedStacks(_ shelf: MangaBakaStackShelf, page: Int = 1, limit: Int = 24, contentFilter: MangaBakaContentFilter) -> MangaBakaPage<MangaBakaStack>? {
        guard !contentFilter.ratings.isEmpty, let url = Self.stacksURL(shelf, page: page, limit: limit, contentFilter: contentFilter),
              let data = cachedPublicData(url), let result = try? decode(MangaBakaPage<MangaBakaStack>.self, data) else { return nil }
        var seen = Set<Int>()
        return result.keeping { $0.isVisible(contentFilter: contentFilter) && seen.insert($0.id).inserted }
    }
    /// A public or unlisted stack with its series in order.
    public func stack(id: Int, refresh: Bool = false) async throws -> MangaBakaStackDetail {
        guard id > 0 else { throw MangaBakaError.invalidResponse }
        let url = api("/v2/stacks/\(id)")
        let data: Data
        do { data = try await publicData(url, refresh: refresh) }
        catch MangaBakaError.http(404) { throw MangaBakaError.message("This stack is private, a draft or no longer on MangaBaka.") }
        do {
            let detail = try decode(MBStackDetailResponse.self, data).detail
            guard detail.stack.id == id else { throw MangaBakaError.invalidResponse }
            return detail
        } catch { cache[url] = nil; trimCache(); throw error }
    }

    private func token(_ fields: [String: String], clientID: String, fallbackRefresh: String?) async throws -> MangaBakaCredential {
        let bytes = try await request(MangaBakaOAuth.tokenURL, method: "POST", body: MangaBakaOAuth.form(fields), form: true)
        let value = try decode(MBToken.self, bytes)
        return try MangaBakaCredential(kind: .oauth, secret: value.access_token, refreshToken: value.refresh_token ?? fallbackRefresh,
            expiresAt: Date().addingTimeInterval(min(31_536_000, max(0, value.expires_in ?? 3600))), clientID: clientID)
    }
    private func api(_ path: String) -> URL { URL(string: "https://api.mangabaka.org" + path)! }
    private func decode<T: Decodable>(_ type: T.Type, _ bytes: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: bytes) } catch { throw MangaBakaError.invalidResponse }
    }
    private func publicData(_ url: URL, refresh: Bool) async throws -> Data {
        try Task.checkCancellation()
        loadDiskCacheIfNeeded()
        if !refresh, let record = cache[url], Date().timeIntervalSince(record.date) < 900 { return record.data }
        if let task = pending[url] { return try await task.value }
        let task = Task { try await self.request(url) }; pending[url] = task
        defer { pending[url] = nil }
        do {
            let data = try await task.value
            // Keep only successful, bounded catalog JSON. Account data never uses this path.
            guard (try? JSONSerialization.jsonObject(with: data)) != nil else { throw MangaBakaError.invalidResponse }
            cache[url] = MBCachedPayload(url: url, date: Date(), data: data)
            trimCache(); return data
        } catch {
            // An ordinary visit keeps working on the saved copy (up to a day
            // old) when the network fails. Pull to refresh still reports the
            // failure; callers keep what they show.
            if !refresh, !(error is CancellationError), let record = cache[url] { return record.data }
            throw error
        }
    }
    /// The saved copy of a public response, of any age the cache keeps, without a request.
    private func cachedPublicData(_ url: URL) -> Data? {
        loadDiskCacheIfNeeded()
        return cache[url]?.data
    }
    private func trimCache() {
        var kept: [URL: MBCachedPayload] = [:], size = 0
        for record in cache.values.sorted(by: { $0.date > $1.date }) where Date().timeIntervalSince(record.date) < 86400 {
            if kept.count < 60 && size + record.data.count <= 6_000_000 { kept[record.url] = record; size += record.data.count }
        }
        cache = kept
        schedulePersist()
    }
    /// One write for a burst of responses (Explore asks for seven shelves at
    /// once), not a rewrite of the whole file for each.
    private func schedulePersist() {
        guard cacheFile != nil, persistTask == nil else { return }
        persistTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            await self?.persistCache()
        }
    }
    /// Writes the public catalog cache now. The app also calls this when it goes to the background.
    public func persistCache() {
        persistTask?.cancel(); persistTask = nil
        guard let file = cacheFile, diskLoaded, let data = try? JSONEncoder().encode(Array(cache.values)) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? persistence.write(data, to: file, options: .atomic)
    }
    private func request(_ url: URL, method: String = "GET", body: Data? = nil, form: Bool = false, credential: MangaBakaCredential? = nil, isAllowed: (@Sendable () async -> Bool)? = nil) async throws -> Data {
        let now = Date()
        if blockedUntil > now { throw MangaBakaError.rateLimited(max(1, Int(ceil(blockedUntil.timeIntervalSince(now))))) }
        let searching = url.path.hasSuffix("/series/search")
        let start = max(now, nextRequest, searching ? nextSearch : .distantPast)
        let wait = start.timeIntervalSince(now)
        guard wait <= 30 else { throw MangaBakaError.rateLimited(Int(ceil(wait))) }
        nextRequest = start.addingTimeInterval(spacing)
        if searching { nextSearch = start.addingTimeInterval(spacing == 0 ? 0 : 2.1) }
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        try Task.checkCancellation()
        if blockedUntil > Date() { throw MangaBakaError.rateLimited(max(1, Int(ceil(blockedUntil.timeIntervalSinceNow)))) }
        if let isAllowed { guard await isAllowed() else { throw CancellationError() }; try Task.checkCancellation() }
        var r = URLRequest(url: url); r.httpMethod = method; r.httpBody = body; r.timeoutInterval = 20
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("AnimeCompanion/0.25 (https://github.com/goon-123/AnimeCompanion)", forHTTPHeaderField: "User-Agent")
        if body != nil { r.setValue(form ? "application/x-www-form-urlencoded" : "application/json", forHTTPHeaderField: "Content-Type") }
        if let credential {
            guard url.host == "api.mangabaka.org", url.path.contains("/my/") else { throw MangaBakaError.invalidResponse }
            r.setValue(credential.kind == .oauth ? "Bearer " + credential.secret : credential.secret,
                       forHTTPHeaderField: credential.kind == .oauth ? "Authorization" : "X-API-Key")
        }
        let (data, response) = try await transport.data(for: r)
        let byteLimit = url.path == "/v1/tags" ? 16_000_000 : 4_000_000
        guard response.url == url, data.count <= byteLimit else { throw MangaBakaError.invalidResponse }
        switch response.statusCode {
        case 200..<300: return data
        case 401: throw MangaBakaError.unauthorized
        case 429:
            let seconds = min(86400, max(1, Int(response.value(forHTTPHeaderField: "Retry-After") ?? "60") ?? 60))
            blockedUntil = Date().addingTimeInterval(Double(seconds)); throw MangaBakaError.rateLimited(seconds)
        default: throw MangaBakaError.http(response.statusCode)
        }
    }
}

private extension MangaBakaQuery {
    var discoveryPath: String? {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              format == nil, status == nil, !hasFacets else { return nil }
        switch shelf {
        case .rising: return "/v2/series/discover/rising"
        case .hiddenGems: return "/v2/series/discover/hidden-gems"
        default: return nil
        }
    }
}

