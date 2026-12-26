#if DEBUG
import Foundation
import AnimeCore

/// Neutral owned metadata for native layout/navigation regressions. Never reads
/// Keychain, calls account services or performs remote library mutations.
enum LibraryCustomizationPreview {
    static var active: Bool { ProcessInfo.processInfo.arguments.contains("--ui-customization-preview") }
    static var controlsActive: Bool { ProcessInfo.processInfo.arguments.contains("--ui-library-controls-preview") }
    static func series(_ id: Int) -> [String: Any] {
        if DesignTourPreview.active { return DesignTourPreview.series(id) }
        if controlsActive, (801...807).contains(id) {
            let titles = ["Alpine Letters", "Beacon Letters", "Cedar Letters", "Dawn Letters", "Evergreen Letters", "Finished Letters", "Zinnia Letters"]
            let ratings = ["safe", "suggestive", "erotica", "pornographic", "unknown", "safe", "safe"]
            // Only neutral owned text/artwork; ratings exercise metadata filters.
            return ["id": id, "title": titles[id - 801], "type": id == 802 ? "novel" : "manga", "status": "releasing",
                "content_rating": ratings[id - 801], "rating": id == 807 ? 99 : 80, "total_chapters": 100,
                "description": "An independently written letter exchange fixture.", "genres": [], "tags": [], "publishers": []]
        }
        if MangaReaderPreview.detailsActive, id == 77 {
            return ["id": id, "title": "A Map of Tomorrow", "native_title": "明日の地図", "type": "manga", "status": "releasing",
                    "authors": ["Mara Quill"], "year": 2024, "content_rating": "safe", "rating": 81, "total_chapters": 4,
                    "description": "An independently written story fixture.", "genres": [], "tags": [], "publishers": []]
        }
        return ["id": id, "title": id == 73
            ? "The Archivist Who Woke Up in Another World Finds a New Beginning With the Courageous Companions of the Glass Harbor"
            : id == 74 ? "A Lantern Across the Sea" : "Echoes of the Glass Harbor",
         "native_title": "Owned original-language title", "type": id == 74 ? "novel" : "manga",
         "status": "releasing", "content_rating": "safe", "rating": 82.5, "total_chapters": 40,
         "cover": ["x350": "https://cdn.mangabaka.dev/owned-preview/poster/\(id).png"],
         "description": "An independently written story fixture for layout tests.", "genres": [], "tags": [], "publishers": []]
    }
    /// Owned stack fixtures for the Stacks screens: lists, a stack page, a series' stacks.
    static func stacks(_ url: URL) throws -> (Data, HTTPURLResponse)? {
        let isSeriesStacks = url.path.hasPrefix("/v2/series/") && url.path.hasSuffix("/stacks")
        guard url.path.hasPrefix("/v2/stacks") || isSeriesStacks else { return nil }
        func summary(_ id: Int, _ title: String, members: [Int]) -> [String: Any] {
            ["id": id, "title": title, "kind": id == 901 ? "official" : "community", "content_rating": "safe",
             "is_featured": id != 903, "is_spoiler": id == 903,
             "owner": ["username": "owned-curator", "name": "Owned Curator"], "entry_count": members.count,
             "vote_count": 40 - id % 10, "save_count": 7, "updated_at": "2026-11-01T00:00:00Z",
             "description": id == 901 ? "Owned *fixture* stack: calm stories for a quiet evening." as Any : NSNull(),
             "covers": members.prefix(4).map { ["series_id": $0, "cover": ["x250": "https://cdn.mangabaka.dev/owned-preview/poster/\($0).png"]] }]
        }
        let all = [summary(901, "Quiet harbors", members: [73, 74, 75]), summary(902, "Lanterns and letters", members: [74, 75]),
                   summary(903, "One long voyage", members: [75])]
        let payload: [String: Any]
        if let last = Int(url.lastPathComponent), url.path.hasPrefix("/v2/stacks/") {
            guard let stack = all.first(where: { $0["id"] as? Int == last }) else {
                return (Data(#"{"status":404}"#.utf8), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            }
            var detail = stack
            let members = (stack["covers"] as? [[String: Any]] ?? []).compactMap { $0["series_id"] as? Int }
            detail["entries"] = members.enumerated().map { index, id in
                ["kind": "series", "rank": index + 1, "note": index == 0 ? "Owned note: start here." as Any : NSNull(), "series": series(id)] as [String: Any]
            } + [["kind": "deleted", "rank": members.count + 1]]
            payload = ["data": detail]
        } else {
            let failed = ProcessInfo.processInfo.arguments.contains("--ui-stacks-failure")
            if failed { return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!) }
            if PerformancePreview.pagedStacks, url.path == "/v2/stacks/search" {
                let page = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value ?? "1") ?? 1
                PerformancePreview.stackRequests.count(page)
                return (try JSONSerialization.data(withJSONObject: PerformancePreview.stackPage(page) { summary($0, $1, members: $2) }),
                        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let featured = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "featured" && $0.value == "true" } == true
            let listed = isSeriesStacks ? Array(all.prefix(2)) : featured ? all.filter { $0["is_featured"] as? Bool == true } : all
            payload = ["data": listed, "pagination": ["count": listed.count, "page": 1, "limit": 24, "next": NSNull()]]
        }
        return (try JSONSerialization.data(withJSONObject: payload), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    static func library(state: String? = nil) throws -> [MangaBakaLibraryEntry] {
        if controlsActive {
            let values: [[String: Any]] = (801...807).map { id in
                ["series_id": id, "series": series(id), "state": id == 806 ? "completed" : "reading",
                 "progress_chapter": id == 807 ? 99 : id - 800, "rating": id == 807 ? 95 : 50,
                 "updated_at": id == 807 ? "2026-10-26T12:00:00Z" : "2026-10-20T12:00:00Z"]
            }
            return try JSONDecoder().decode([MangaBakaLibraryEntry].self, from: JSONSerialization.data(withJSONObject: values))
                .filter { state == nil || $0.state == state }
        }
        return try JSONDecoder().decode([MangaBakaLibraryEntry].self, from: JSONSerialization.data(withJSONObject: listValues))
            .filter { state == nil || $0.state == state }
    }
    static var listValues: [[String: Any]] {
        DesignTourPreview.active ? DesignTourPreview.listValues : [73, 74, 75].map { id in
            ["series_id": id, "series": series(id), "state": id == 75 ? "completed" : "reading", "progress_chapter": id == 75 ? 40 : 4.5]
        }
    }
    /// Reads and adds to the preview list one entry at a time (tracking preview only).
    static func trackingEntry(_ request: URLRequest, url: URL) throws -> (Data, HTTPURLResponse)? {
        guard MangaTrackingPreview.active, url.path.hasPrefix("/v1/my/library/"), let id = Int(url.lastPathComponent) else { return nil }
        let method = request.httpMethod ?? "GET"
        var status = 200
        let payload: [String: Any]
        if method == "POST" || method == "PUT" {
            MangaTrackingPreview.added.add(id, body: request.httpBody); payload = ["data": true]
        } else if let entry = MangaTrackingPreview.added.entry(id) ?? listValues.first(where: { $0["series_id"] as? Int == id }) {
            payload = ["data": entry]
        } else { payload = ["data": NSNull()]; status = 404 }
        return (try JSONSerialization.data(withJSONObject: payload), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
struct LibraryCustomizationTransport: HTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let url = request.url, url.host == "api.mangabaka.org", let response = try LibraryCustomizationPreview.trackingEntry(request, url: url) { return response }
        guard let url = request.url, url.host == "api.mangabaka.org", request.httpMethod == nil || request.httpMethod == "GET" else { throw ServiceError.invalidResponse }
        if PerformancePreview.pagedStacks, url.path == "/v2/stacks/search" { try await Task.sleep(for: .milliseconds(600)) }
        if let stacks = try LibraryCustomizationPreview.stacks(url) { return stacks }
        if PerformancePreview.taxonomy, url.path == "/v1/genres" || url.path == "/v1/tags" {
            let values = url.path == "/v1/genres" ? PerformancePreview.genres : PerformancePreview.tags
            return (try JSONSerialization.data(withJSONObject: ["data": values]), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let payload: [String: Any]
        if MangaBakaAccountsPreview.active && url.path == "/v1/my/profile" {
            let second = request.value(forHTTPHeaderField: "X-API-Key") == "owned-preview-second-account"
            payload = ["data": ["id": second ? "owned-reader-two" : "owned-reader", "nickname": second ? "HarborReader" : "LanternReader", "rating_steps": 1]]
        } else if url.path == "/v1/my/library" {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let state = query?.first { $0.name == "state" }?.value
            let page = Int(query?.first { $0.name == "page" }?.value ?? "1") ?? 1
            if page == 1, ProcessInfo.processInfo.arguments.contains("--ui-home-library-delay") { try await Task.sleep(for: .seconds(15)) }
            let all = try LibraryCustomizationPreview.library(state: state).filter {
                !MangaBakaAccountsPreview.active || $0.id == (request.value(forHTTPHeaderField: "X-API-Key") == "owned-preview-second-account" ? 74 : 73)
            }
            let paginated = LibraryCustomizationPreview.controlsActive && all.contains { $0.id == 807 }
            let entries = paginated ? all.filter { page == 1 ? $0.id != 807 : $0.id == 807 } : all
            var data = entries.map { entry -> [String: Any] in ["series_id": entry.id, "series": LibraryCustomizationPreview.series(entry.id),
                "state": entry.state, "progress_chapter": entry.chapter ?? 0, "rating": entry.rating.map { $0 as Any } ?? NSNull(), "updated_at": entry.updatedAt.map { $0 as Any } ?? NSNull()] }
            if MangaTrackingPreview.active { data += MangaTrackingPreview.added.all.filter { state == nil || $0["state"] as? String == state } }
            if PerformancePreview.largeLibrary, page == 1 { data += PerformancePreview.libraryValues().filter { state == nil || $0["state"] as? String == state } }
            payload = ["data": data,
                "pagination": ["page": page, "count": MangaTrackingPreview.active ? data.count : all.count, "next": paginated && page == 1 ? "/owned-page-2" as Any : NSNull()]]
        } else if url.path.hasPrefix("/v1/my/library/") { payload = ["data": NSNull()] }
        else if url.path.hasSuffix("/recommendations") { payload = ["results": []] }
        else if MangaTrackingPreview.active, url.path == "/v1/series/batch" {
            let ids = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).compactMap { $0.value.flatMap { Int($0) } }
            payload = ["data": ids.map(LibraryCustomizationPreview.series)]
        }
        else if url.path.hasSuffix("/status") { payload = ["cold_start": true, "library_count": 3] }
        else if MangaReaderPreview.detailsActive, url.path.hasSuffix("/series/search") {
            // Finds the entry by its clean name only, like a real catalog.
            let text = (url.query(percentEncoded: false) ?? "").replacingOccurrences(of: "+", with: " ").lowercased()
            let found = text.contains("map of tomorrow") && !text.contains("raw") ? [75, 77] : text.contains("glass harbor") ? [73, 75] : []
            payload = ["data": found.map(LibraryCustomizationPreview.series)]
        }
        else if let id = Int(url.lastPathComponent), [73, 74, 75].contains(id) || (MangaTrackingPreview.active && id == MangaTrackingPreview.notInList) || (MangaReaderPreview.detailsActive && id == 77) {
            payload = ["data": LibraryCustomizationPreview.series(id)]
        }
        else { payload = ["data": []] }
        return (try JSONSerialization.data(withJSONObject: payload), HTTPURLResponse(url: url, statusCode: url.path.hasPrefix("/v1/my/library/") ? 404 : 200, httpVersion: nil, headerFields: nil)!)
    }
}
#endif
