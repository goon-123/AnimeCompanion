#if DEBUG
import UIKit
import AnimeCore

/// `--ui-tour-preview`: every page filled with made-up titles and drawn covers
/// that differ from each other, so a design can be judged from a test's
/// pictures. Never reaches a service, and is not part of Release.
enum DesignTourPreview {
    static var active: Bool { ProcessInfo.processInfo.arguments.contains("--ui-tour-preview") }

    private static let names = ["Lantern Harbor", "Paper Moon Courier", "Iron Tide", "The Last Stationmaster", "Kitsune Rental Office",
        "Low Orbit Café", "Blue Hour Detectives", "Thousand Step Shrine", "Witch of the Salt Flats", "Marrow & Moss", "Sunday Boxer",
        "Echo of the Deep", "Clockwork Rain", "The Cat Who Sells Umbrellas", "Starfall Relay", "Dragon on the Night Shift",
        "Garden of Static", "Ashen Crown", "Glass Violin", "The Duke's Second Garden", "Summer at the Observatory", "Gate Runner Zero",
        "A Recipe for Thunder", "Northbound Ghosts", "The Quiet Swordsman Opens a Bakery in the Capital", "Copper Wolves", "Tidepool Academy",
        "Hollow Bell", "Seventeen Winters", "The Mapmaker's Apprentice"]
    static func name(_ id: Int) -> String {
        let index = id % names.count, round = id / names.count
        return round > 0 && id < 9000 && round % 3 == 2 ? names[index] + " Season 2" : names[index]
    }
    private static let genres = [["Action", "Fantasy"], ["Drama", "Mystery"], ["Comedy", "Slice of Life"], ["Romance", "Drama"],
                                 ["Sci-Fi", "Adventure"], ["Horror", "Supernatural"], ["Sports", "Comedy"]]
    private static let synopsis = "When the last ferry leaves, the lights along the quay come on by themselves, and somebody has to find out who is still waiting for them."

    // MARK: Anime

    /// What the made-up account is watching, planning and has finished: anime, episodes watched, status.
    static let watching: [(id: Int, watched: Int, status: String)] = [
        (201, 11, "CURRENT"), (202, 4, "CURRENT"), (203, 7, "CURRENT"), (204, 2, "CURRENT"), (205, 17, "CURRENT"), (206, 5, "CURRENT"),
        (207, 9, "CURRENT"), (208, 0, "PLANNING"), (209, 0, "PLANNING"), (210, 0, "PLANNING"), (211, 12, "COMPLETED"), (212, 24, "COMPLETED"),
        (213, 13, "COMPLETED"), (214, 6, "PAUSED"), (215, 3, "DROPPED"), (2, 3, "CURRENT"), (5, 0, "PLANNING")]
    private static func airs(_ id: Int) -> Bool { (201...206).contains(id) || (13...28).contains(id) || (1...6).contains(id) }
    /// Each airing title has its own weekday and hour; the next one is always ahead.
    private static func nextAiring(_ id: Int) -> Date {
        let calendar = Calendar.current, now = Date()
        let hour = [21, 18, 23, 9, 16, 20][id % 6], day = calendar.date(byAdding: .day, value: id % 7, to: now) ?? now
        let date = calendar.date(bySettingHour: hour, minute: 30, second: 0, of: day) ?? now
        return date > now ? date : calendar.date(byAdding: .day, value: 7, to: date) ?? date
    }
    private static func nextEpisode(_ id: Int) -> Int { (watching.first { $0.id == id }?.watched ?? id % 9) + (id % 3 == 0 ? 3 : 1) }
    static func anime(_ id: Int) -> [String: Any] {
        let upcoming = (29...44).contains(id) || id == 210
        var value: [String: Any] = ["id": id, "idMal": id, "title": ["english": name(id)], "status": upcoming ? "NOT_YET_RELEASED" : airs(id) ? "RELEASING" : "FINISHED",
            "format": id % 11 == 0 ? "MOVIE" : "TV", "episodes": id % 11 == 0 ? 1 : id % 4 == 0 ? 24 : 12, "duration": 24, "genres": genres[id % genres.count],
            "season": ["WINTER", "SPRING", "SUMMER", "FALL"][id % 4], "seasonYear": 2026, "description": synopsis,
            "coverImage": ["extraLarge": "https://catalog-preview.invalid/poster/\(id).png", "color": hex(id)],
            "bannerImage": "https://catalog-preview.invalid/banner/\(id).png", "studios": ["nodes": [["id": id % 9 + 1, "name": "Studio Kumo"]]]]
        if upcoming {
            let date = Calendar.current.dateComponents([.year, .month, .day], from: Date().addingTimeInterval(Double(id % 20 + 9) * 86_400))
            value["startDate"] = ["year": date.year ?? 2027, "month": date.month ?? 1, "day": date.day ?? 1]
        } else { value["averageScore"] = 71 + id * 7 % 22 }
        if airs(id) { value["nextAiringEpisode"] = ["episode": nextEpisode(id), "airingAt": Int(nextAiring(id).timeIntervalSince1970)] }
        return value
    }
    static func library() throws -> [LibraryEntry] {
        let records: [[String: Any]] = watching.enumerated().map { index, item in
            ["id": item.id, "mediaId": item.id, "status": item.status, "progress": item.watched, "score": item.status == "COMPLETED" ? 8.5 : 0,
             "updatedAt": Int(Date().timeIntervalSince1970) - index * 7_200, "media": anime(item.id)]
        }
        return try JSONDecoder().decode([LibraryEntry].self, from: JSONSerialization.data(withJSONObject: records))
    }

    // MARK: Manga and novels

    static let reading: [(id: Int, chapter: Double, state: String)] = [
        (73, 12, "reading"), (301, 44, "reading"), (302, 7, "reading"), (303, 121, "reading"), (304, 3, "reading"), (305, 60, "reading"),
        (306, 0, "plan_to_read"), (307, 0, "plan_to_read"), (308, 40, "completed"), (309, 88, "completed"), (310, 15, "paused"), (75, 40, "completed")]
    static func series(_ id: Int) -> [String: Any] {
        let type = ["manga", "manhwa", "manga", "novel", "manhua", "manga"][id % 6]
        return ["id": id, "title": name(id + 5), "native_title": "灯の港", "type": type, "status": id % 3 == 0 ? "completed" : "releasing",
            "content_rating": "safe", "rating": Double(70 + id * 5 % 25), "total_chapters": 40 + id % 90, "year": 2015 + id % 11, "authors": ["Mara Quill"],
            "cover": ["x350": "https://cdn.mangabaka.dev/owned-preview/poster/\(id).png"], "description": synopsis,
            "genres": genres[id % genres.count].map { $0.lowercased() }, "tags": [], "publishers": []]
    }
    static var listValues: [[String: Any]] {
        reading.enumerated().map { index, item in
            ["series_id": item.id, "series": series(item.id), "state": item.state, "progress_chapter": item.chapter, "rating": item.state == "completed" ? 90 as Any : NSNull(),
             "updated_at": ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Double(index) * 9_000))] as [String: Any]
        }
    }
    /// A page of discovery results, different for each search.
    static func discovery(_ url: URL) -> [String: Any] {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let page = Int(query.first { $0.name == "page" }?.value ?? "1") ?? 1, format = query.first { $0.name == "type" }?.value
        let seed = (url.path + query.filter { $0.name != "page" }.map { $0.name + ($0.value ?? "") }.sorted().joined()).utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF }
        let start = 1000 + seed % 60 * 48 + (page - 1) * 24
        var records = (start..<(start + 24)).map(series)
        if let format { records = records.map { var value = $0; value["type"] = format; return value } }
        return ["data": records, "pagination": ["page": page, "count": 72, "next": page < 3 ? "https://api.mangabaka.org/v2/series/search?page=\(page + 1)" as Any : NSNull()]]
    }
    static let stackNames = ["Quiet harbors", "Lanterns and letters", "One long voyage", "Kitchens worth reading for", "Endings that hold up"]

    // MARK: Series saved from a source

    static func savedTitle(_ index: Int) -> SourceManga {
        SourceManga(url: "/series/\(index)", title: name(index * 7 + 3), author: "Mara Quill", description: synopsis, genre: "Adventure, Fantasy",
                    status: index % 3 == 0 ? 2 : 1, thumbnailURL: "https://webtoon-preview.invalid/cover/\(index)")
    }
    /// Some are read part of the way, so Local has something to go on with.
    @MainActor static func seed(reading store: MangaReadingStore) async {
        guard active, MangaReaderPreview.active else { return }
        await store.load()
        for index in 0..<14 {
            let title = MangaTrackingPreview.title(index), book = MangaReaderPreview.book(title.manga)
            if store.record(title.id)?.saved != true { await store.save(title, saved: true, chapters: book.chapters, confirmed: true) }
            guard index % 3 != 2 else { continue }
            let chapters = book.chapters.sorted { ($0.chapterNumber ?? 0) < ($1.chapterNumber ?? 0) }
            let at = Date().addingTimeInterval(-Double(index + 1) * 5_400)
            _ = await store.progress(title, positions: chapters.prefix(index % 4 + 1).enumerated().map { offset, chapter in
                let last = offset == index % 4
                return MangaReadingPosition(chapterURL: chapter.url, chapterName: chapter.name, pageIndex: last ? 11 : 29, pageCount: 30,
                                            fraction: 0.3, completed: !last, updatedAt: at.addingTimeInterval(Double(offset)))
            })
        }
        let categories = ["Reading now", "Finished", "For the train"]
        if store.categories.value.categories.isEmpty {
            for (index, name) in categories.enumerated() {
                guard let category = store.categories.create(name) else { continue }
                store.categories.set((0..<14).filter { $0 % 3 == index }.map { MangaTrackingPreview.title($0).id }, in: category.id, included: true)
            }
        }
    }

    // MARK: Downloads

    @MainActor static func downloads() -> OfflineDownloadStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TourDownloads", isDirectory: true)
        let store = OfflineDownloadStore(directory: folder, configuration: .ephemeral, observeSystem: false, launchTask: { _ in })
        /// Sizes in megabytes.
        func file(_ id: Int, _ episode: Int, _ received: Int64, of expected: Int64, _ state: OfflineDownloadState, kind: String = "mp4", message: String? = nil) -> OfflineDownload? {
            let slug = name(id).lowercased().replacingOccurrences(of: " ", with: ".")
            guard let url = URL(string: "https://download-preview.invalid/\(id)/\(episode).\(kind)"),
                  var item = try? OfflineDownload(url: url, title: name(id), filename: "\(slug).e\(episode).1080p.\(kind)", provider: "Preview", animeID: id, episode: episode) else { return nil }
            item.state = state; item.received = received * 1_000_000; item.expected = expected * 1_000_000; item.message = message
            return item
        }
        let coming = [file(205, 18, 412, of: 644, .downloading), file(203, 8, 0, of: 0, .preparing)]
        let waiting = [file(206, 6, 134, of: 610, .failed, message: "The source returned HTTP 403. Its link may have expired."), file(202, 5, 190, of: 610, .paused), file(201, 12, 48, of: 598, .queued)]
        let ready = [file(207, 9, 598, of: 598, .ready), file(207, 10, 611, of: 611, .ready), file(204, 1, 570, of: 570, .ready), file(204, 2, 574, of: 574, .ready),
                     file(204, 3, 580, of: 580, .ready), file(204, 4, 566, of: 566, .ready), file(214, 7, 702, of: 702, .ready, kind: "mkv")]
        let values = (coming + waiting + ready).compactMap { $0 }
        store.preview(values, rates: values.first.map { [$0.id: 6_200_000] } ?? [:])
        return store
    }

    // MARK: Pictures

    private static func hue(_ seed: Int) -> CGFloat { CGFloat(abs(seed) * 47 % 360) / 360 }
    static func hex(_ seed: Int) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(hue: hue(seed), saturation: 0.6, brightness: 0.55, alpha: 1).getRed(&red, green: &green, blue: &blue, alpha: nil)
        return String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }
    /// The number at the end of an address, so one title always gets the same picture.
    static func seed(_ url: URL) -> Int {
        let digits = url.deletingPathExtension().lastPathComponent.split(whereSeparator: { !$0.isNumber }).last.flatMap { Int($0) }
        return digits ?? url.path.utf8.reduce(7) { ($0 &* 31 &+ Int($1)) & 0xFFF }
    }
    @MainActor private static var drawn: [String: Data] = [:]
    /// A drawn scene: a sky, a moon, hills and somebody standing on them.
    @MainActor static func picture(_ seed: Int, wide: Bool = false) -> Data {
        let key = "\(seed)-\(wide)"
        if let known = drawn[key] { return known }
        let size = wide ? CGSize(width: 1100, height: 450) : CGSize(width: 600, height: 900)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let hue = hue(seed), other = (hue + 0.09 + CGFloat(seed % 5) * 0.03).truncatingRemainder(dividingBy: 1)
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            let cg = context.cgContext
            let sky = [UIColor(hue: hue, saturation: 0.62, brightness: 0.42, alpha: 1), UIColor(hue: other, saturation: 0.5, brightness: 0.86, alpha: 1)]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky.map(\.cgColor) as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.75), options: [.drawsAfterEndLocation])
            }
            let radius = size.width * (wide ? 0.09 : 0.2) + CGFloat(seed % 4) * 14
            let moon = CGPoint(x: size.width * (0.25 + CGFloat(seed % 6) * 0.1), y: size.height * (0.24 + CGFloat(seed % 3) * 0.05))
            UIColor.white.withAlphaComponent(0.16).setFill()
            cg.fillEllipse(in: CGRect(x: moon.x - radius * 1.35, y: moon.y - radius * 1.35, width: radius * 2.7, height: radius * 2.7))
            UIColor(hue: other, saturation: 0.18, brightness: 1, alpha: 0.95).setFill()
            cg.fillEllipse(in: CGRect(x: moon.x - radius, y: moon.y - radius, width: radius * 2, height: radius * 2))
            for layer in 0..<3 {
                let path = UIBezierPath(), base = size.height * (0.56 + CGFloat(layer) * 0.12)
                path.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...40 {
                    let x = size.width * CGFloat(step) / 40
                    let wave = sin(CGFloat(step) / 40 * .pi * CGFloat(2 + (seed + layer) % 3) + CGFloat(seed + layer * 2)) * size.height * 0.05
                    path.addLine(to: CGPoint(x: x, y: base + wave))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height)); path.close()
                UIColor(hue: hue, saturation: 0.6, brightness: 0.34 - CGFloat(layer) * 0.1, alpha: 1).setFill(); path.fill()
            }
            // Somebody, or a tower with one lit window.
            let x = size.width * (0.34 + CGFloat(seed % 4) * 0.1), ground = size.height * 0.78, unit = size.height * 0.11
            UIColor(hue: hue, saturation: 0.7, brightness: 0.08, alpha: 1).setFill()
            if seed % 3 == 0 {
                cg.fill(CGRect(x: x, y: ground - unit * 3, width: unit * 0.9, height: unit * 4))
                UIColor(hue: other, saturation: 0.35, brightness: 1, alpha: 1).setFill()
                cg.fill(CGRect(x: x + unit * 0.3, y: ground - unit * 2.4, width: unit * 0.3, height: unit * 0.42))
            } else {
                cg.fillEllipse(in: CGRect(x: x, y: ground - unit * 2.6, width: unit * 0.8, height: unit * 0.9))
                UIBezierPath(roundedRect: CGRect(x: x - unit * 0.3, y: ground - unit * 1.8, width: unit * 1.4, height: unit * 3), cornerRadius: unit * 0.6).fill()
            }
        }
        drawn[key] = data
        return data
    }

    static func answer(_ payload: [String: Any], for request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { throw ServiceError.invalidResponse }
        return (try JSONSerialization.data(withJSONObject: payload), response)
    }
}

struct DesignTourAnimeTransport: HTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
        let query = body?["query"] as? String ?? "", variables = body?["variables"] as? [String: Any] ?? [:]
        func page(_ ids: [Int]) -> [String: Any] { ["media": ids.map(DesignTourPreview.anime), "pageInfo": ["hasNextPage": false]] }
        if query.contains("query Explore") {
            return try DesignTourPreview.answer(["data": ["trending": page(Array(1...12)), "seasonal": page(Array(13...28)), "upcoming": page(Array(29...40)),
                "previousSeason": page(Array(45...60)), "topRated": page([211, 212] + Array(61...74))]], for: request)
        }
        if query.contains("query Airings") {
            let start = variables["start"] as? Int ?? 0, end = variables["end"] as? Int ?? 0
            let airings = (Array(201...206) + Array(1...6) + Array(13...28)).flatMap { id -> [[String: Any]] in
                let media = DesignTourPreview.anime(id)
                guard let next = media["nextAiringEpisode"] as? [String: Int], let at = next["airingAt"], let episode = next["episode"] else { return [] }
                return (-2...3).compactMap { week in
                    let date = at + week * 7 * 86_400
                    guard date > start, date < end, episode + week > 0 else { return nil }
                    return ["airingAt": date, "episode": episode + week, "media": media]
                }
            }.sorted { ($0["airingAt"] as? Int ?? 0) < ($1["airingAt"] as? Int ?? 0) }
            let week: [String: Any] = ["airingSchedules": airings, "pageInfo": ["hasNextPage": false]]
            return try DesignTourPreview.answer(["data": ["Page": week]], for: request)
        }
        if query.contains("query Community") {
            let talk = [("The umbrella was there all along", 201, 214), ("Best opening of the season?", 14, 97), ("Where to start with this one", 212, 41), ("Episode 4 discussion", 202, 63)]
            let threads: [[String: Any]] = talk.enumerated().map { index, item in
                ["id": 7000 + index, "title": item.0, "body": "A made-up discussion.", "replyCount": item.2, "repliedAt": Int(Date().timeIntervalSince1970) - index * 4_000,
                 "createdAt": Int(Date().timeIntervalSince1970) - 90_000, "user": ["name": "ren"],
                 "mediaCategories": [["id": item.1, "type": "ANIME", "isAdult": false, "title": ["english": DesignTourPreview.name(item.1)],
                                      "coverImage": ["large": "https://catalog-preview.invalid/poster/\(item.1).png"]]]]
            }
            let page: [String: Any] = ["threads": threads, "pageInfo": ["hasNextPage": false]]
            return try DesignTourPreview.answer(["data": query.contains("query CommunityShows") ? ["s0": page] : ["Page": page]], for: request)
        }
        if query.contains("query Details") { return try DesignTourPreview.answer(["data": ["Media": DesignTourPreview.anime(variables["id"] as? Int ?? 1)]], for: request) }
        let number = variables["page"] as? Int ?? 1
        let ids = variables["ids"] as? [Int] ?? Array((80 + number * 24)..<(104 + number * 24))
        let nodes: [String: Any] = ["nodes": ids.map(DesignTourPreview.anime), "pageInfo": ["hasNextPage": false]]
        return try DesignTourPreview.answer(["data": ["Page": page(ids), "Studio": ["media": nodes]]], for: request)
    }
}

struct DesignTourReadingTransport: HTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw ServiceError.invalidResponse }
        if url.path.hasPrefix("/v2/stacks") {
            let stacks: [[String: Any]] = DesignTourPreview.stackNames.enumerated().map { index, name in
                let members = (0..<4).map { 400 + index * 7 + $0 }
                return ["id": 900 + index, "title": name, "kind": index == 0 ? "official" : "community", "content_rating": "safe", "is_featured": true, "is_spoiler": false,
                        "owner": ["username": "ren", "name": "ren"], "entry_count": 48 - index * 6, "vote_count": 40, "save_count": 7, "updated_at": "2026-11-01T00:00:00Z",
                        "description": NSNull(), "covers": members.map { ["series_id": $0, "cover": ["x250": "https://cdn.mangabaka.dev/owned-preview/poster/\($0).png"]] }]
            }
            return try DesignTourPreview.answer(["data": stacks, "pagination": ["count": stacks.count, "page": 1, "limit": 24, "next": NSNull()]], for: request)
        }
        if url.path == "/v1/genres" || url.path == "/v1/tags" {
            return try DesignTourPreview.answer(["data": url.path == "/v1/genres" ? PerformancePreview.genres : PerformancePreview.tags], for: request)
        }
        if url.path == "/v1/my/library" {
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value
            let values = DesignTourPreview.listValues.filter { state == nil || $0["state"] as? String == state }
            return try DesignTourPreview.answer(["data": values, "pagination": ["page": 1, "count": values.count, "next": NSNull()]], for: request)
        }
        if url.path.hasSuffix("/recommendations") {
            let results: [[String: Any]] = (500..<512).map { id in ["series": DesignTourPreview.series(id), "score": 0.9] }
            return try DesignTourPreview.answer(["results": results], for: request)
        }
        if url.path.contains("/series/search") || url.path.contains("/discover/") { return try DesignTourPreview.answer(DesignTourPreview.discovery(url), for: request) }
        if url.path == "/v1/series/batch" {
            let ids = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).compactMap { $0.value.flatMap { Int($0) } }
            return try DesignTourPreview.answer(["data": ids.map(DesignTourPreview.series)], for: request)
        }
        if url.path.hasPrefix("/v1/series/"), let id = Int(url.lastPathComponent) { return try DesignTourPreview.answer(["data": DesignTourPreview.series(id)], for: request) }
        return try await UnifiedReadingPreviewTransport().data(for: request)
    }
}
#endif
