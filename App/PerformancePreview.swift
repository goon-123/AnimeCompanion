#if DEBUG
import Foundation
import AnimeCore

/// Owned fixtures for the build 223 measurements: MangaBaka's taxonomy, paged
/// stacks whose pages overlap, larger discovery feeds and a reading library
/// big enough to show the cost of matching feeds against it. Never reads
/// Keychain or account data, and never reaches a real service.
enum PerformancePreview {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    /// `/v1/genres` and `/v1/tags` answer with owned names: 12 genres and 480 tags in 4 categories.
    static var taxonomy: Bool { arguments.contains("--ui-taxonomy-preview") }
    /// Stacks' Trending answers 4 pages of 20, each overlapping the one before by 5.
    static var pagedStacks: Bool { arguments.contains("--ui-stacks-paging") }
    /// Discovery feeds answer 24 series a page instead of 3.
    static var largeFeeds: Bool { arguments.contains("--ui-large-feeds") }
    /// Six feeds, pinned to Home and Manga Explore, before the app starts.
    static var seedFeeds: Bool { arguments.contains("--ui-seed-feeds") }
    /// The reading library has 400 saved series, so feeds that leave out the
    /// library have real work to do.
    static var largeLibrary: Bool { arguments.contains("--ui-large-reading-library") }
    /// Anime Explore keeps its catalog on disk between launches.
    static var persistExplore: Bool { arguments.contains("--ui-persist-explore-cache") }

    static let genreNames = ["Action", "Adventure", "Comedy", "Drama", "Fantasy", "Horror", "Mystery",
                             "Psychological", "Romance", "Sci-Fi", "Slice of Life", "Sports"]
    static let tagCategories = ["Theme", "Setting", "Cast", "Plot"]
    static var genres: [[String: Any]] {
        genreNames.map { ["value": $0.lowercased().replacingOccurrences(of: " ", with: "_"), "label": $0] }
    }
    /// The first few have the names the feed examples look for.
    static var tags: [[String: Any]] {
        let named = ["Cultivation", "Survival", "Dark Fantasy", "Found Family", "Time Loop", "Overpowered Protagonist"]
        return (0..<480).map { index in
            let name = index < named.count ? named[index] : String(format: "Owned tag %03d", index)
            let category = tagCategories[index % tagCategories.count]
            return ["id": 5000 + index, "name": name, "name_path": "\(category) > \(name)",
                    "description": "An owned tag fixture.", "is_spoiler": index % 37 == 0]
        }
    }

    /// Page `page` of Trending: 20 stacks, the first 5 repeated from the page before.
    static func stackPage(_ page: Int, summary: (Int, String, [Int]) -> [String: Any]) -> [String: Any] {
        let start = 1000 + (page - 1) * 15
        let items = (start..<(start + 20)).map { summary($0, "Paged stack \($0 - 999)", [73, 74, 75]) }
        return ["data": items, "pagination": ["count": 65, "page": page, "limit": 20,
                "next": page < 4 ? "https://api.mangabaka.org/v2/stacks/search?page=\(page + 1)" as Any : NSNull()]]
    }
    /// Requests per Trending page, so the browser can show repeated requests.
    static let stackRequests = RequestCounter()
    final class RequestCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var pages: [Int: Int] = [:]
        func count(_ page: Int) { lock.lock(); pages[page, default: 0] += 1; lock.unlock() }
        /// Requests beyond the first for any page.
        var repeated: Int { lock.lock(); defer { lock.unlock() }; return pages.values.reduce(0) { $0 + max(0, $1 - 1) } }
        var total: Int { lock.lock(); defer { lock.unlock() }; return pages.values.reduce(0, +) }
    }

    /// Discovery results for a feed: 24 owned series, a different set for each search.
    static func feedRecords(page: Int, seed: String) -> [[String: Any]] {
        let stable = seed.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF }
        let base = 2000 + (stable % 40) * 48 + (page - 1) * 24
        return (base..<(base + 24)).map { id in
            var value = LibraryCustomizationPreview.series(73)
            value["id"] = id
            value["title"] = "Owned feed series \(id)"
            value["cover"] = ["x350": "https://cdn.mangabaka.dev/owned-preview/poster/\(id).png"]
            return value
        }
    }

    /// Six feeds with every display style, pinned to Home and Manga Explore.
    @MainActor static func seed() {
        guard seedFeeds, DiscoveryFeedActions.feeds.items.isEmpty else { return }
        let looks: [(String, String, DiscoveryFeedAccent, DiscoveryFeedStyle, MangaBakaShelf)] = [
            ("Harbor Picks", "sailboat.fill", .sky, .carousel, .popular),
            ("Quiet Evenings", "moon.stars.fill", .indigo, .grid, .topRated),
            ("Lantern Reads", "flame.fill", .orange, .featured, .trending),
            ("Glass Stories", "sparkles", .mint, .compact, .newReleases),
            ("Rising Tides", "chart.line.uptrend.xyaxis", .violet, .carousel, .rising),
            ("Hidden Shelves", "diamond.fill", .pink, .grid, .hiddenGems)]
        for (index, look) in looks.enumerated() {
            let feed = DiscoveryFeed(name: look.0, symbol: look.1, accent: look.2,
                query: DiscoveryFeedQuery(MangaBakaQuery(shelf: look.4, text: "")), style: look.3, excludeLibrary: index % 2 == 0)
            DiscoveryFeedActions.save(feed, home: true, explore: true)
        }
    }

    /// 400 saved reading series for the library-matching work feeds do.
    static func libraryValues() -> [[String: Any]] {
        (0..<400).map { index in
            let id = 4000 + index
            var series = LibraryCustomizationPreview.series(73)
            series["id"] = id
            series["title"] = "Owned library story \(index): The Long Road Home"
            return ["series_id": id, "series": series, "state": index % 3 == 0 ? "completed" : "reading", "progress_chapter": index % 40]
        }
    }

    static func cacheDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AnimeCompanion-UITest-Explore", isDirectory: true)
    }
}
#endif
