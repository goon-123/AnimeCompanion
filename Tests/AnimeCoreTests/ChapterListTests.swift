import XCTest
@testable import AnimeCore

final class ChapterListTests: XCTestCase {
    private let source = MangaSourceReference(extensionID: "ext.alpha", sourceID: "1", name: "Alpha", language: "en", homeURL: "https://alpha.example")

    private func chapter(_ number: Double?, group: String = "", uploaded: Int64 = 0, name: String? = nil, url: String? = nil) -> SourceMangaChapter {
        let label = number.map { String(format: "%g", $0) } ?? "Extra"
        return SourceMangaChapter(url: url ?? "/c/\(label)/\(group)", name: name ?? "Chapter \(label)", uploadedAt: uploaded, scanlator: group, chapterNumber: number)
    }
    private func record(read: [SourceMangaChapter], bookmarked: [SourceMangaChapter] = []) -> MangaReadingRecord {
        var state = MangaReadingState()
        let title = MangaTitleReference(source: source, manga: SourceManga(url: "/series", title: "Series"))
        state.save(title, saved: true)
        state.mark(title, chapters: read, read: true)
        let index = state.records.firstIndex { $0.id == title.id }!
        state.records[index].bookmarks = Set(bookmarked.map(\.url))
        return state.records[index]
    }

    func testEachSortReversesWithTheArrowAndKeepsUnknownsLast() {
        let list = [chapter(1, uploaded: 300, name: "b"), chapter(3, uploaded: 100, name: "a"), chapter(nil, name: "c"), chapter(2, uploaded: 200, name: "d")]
        func order(_ sort: ChapterSortKey, _ descending: Bool) -> [String] {
            ChapterList.arrange(list, options: .init(sort: sort, descending: descending), record: nil).chapters.map(\.name)
        }
        XCTAssertEqual(order(.source, false), ["b", "a", "c", "d"])
        XCTAssertEqual(order(.source, true), ["d", "c", "a", "b"])
        XCTAssertEqual(order(.number, false), ["b", "d", "a", "c"])
        XCTAssertEqual(order(.number, true), ["a", "d", "b", "c"], "A chapter without a number stays last")
        XCTAssertEqual(order(.uploaded, false), ["a", "d", "b", "c"])
        XCTAssertEqual(order(.uploaded, true), ["b", "d", "a", "c"])
        XCTAssertEqual(order(.name, false), ["a", "b", "c", "d"])
        XCTAssertEqual(order(.name, true), ["d", "c", "b", "a"])
        // Numbers compare as numbers, not text: 10 comes after 9.
        let numbered = (1...12).map { chapter(Double($0), name: "Chapter \($0)") }
        XCTAssertEqual(ChapterList.arrange(numbered.shuffled(), options: .init(sort: .name), record: nil).chapters.last?.name, "Chapter 12")
    }

    func testFiltersCombineAndCount() {
        let list = (1...6).map { chapter(Double($0)) }
        let state = record(read: Array(list.prefix(3)), bookmarked: [list[1], list[4]])
        func shown(_ options: ChapterListOptions, query: String = "", downloaded: Set<String> = []) -> [Double] {
            ChapterList.arrange(list, options: options, record: state, query: query, downloaded: downloaded).chapters.compactMap(\.chapterNumber)
        }
        XCTAssertEqual(shown(.init(read: .unread)), [4, 5, 6])
        XCTAssertEqual(shown(.init(read: .read)), [1, 2, 3])
        XCTAssertEqual(shown(.init(read: .unread, bookmarked: .only)), [5])
        XCTAssertEqual(shown(.init(bookmarked: .hide)), [1, 3, 4, 6])
        XCTAssertEqual(shown(.init(downloaded: .only), downloaded: [list[5].url]), [6])
        XCTAssertEqual(shown(.init(), query: "5"), [5])
        XCTAssertEqual(ChapterListOptions(read: .unread, bookmarked: .only).activeFilterCount, 2)
        XCTAssertFalse(ChapterListOptions(sort: .name, descending: true).isFiltering, "Sorting is not filtering")
    }

    func testGroupsCanBeHiddenOrRankedWithFallbackAndAlternates() {
        let list = [chapter(1, group: "Alpha"), chapter(1, group: "Beta"), chapter(2, group: "Beta"),
                    chapter(3, group: "Alpha"), chapter(3, group: "Gamma"), chapter(nil, group: "Gamma"), chapter(4)]
        let groups = ChapterList.groups(list)
        XCTAssertEqual(groups.map(\.name), ["Alpha", "Beta", "Gamma", ChapterList.noGroup])
        XCTAssertEqual(groups.map(\.count), [2, 2, 2, 1])

        let hidden = ChapterList.arrange(list, options: .init(hiddenGroups: ["Beta"]), record: nil).chapters
        XCTAssertFalse(hidden.contains { $0.scanlator == "Beta" })
        XCTAssertEqual(hidden.count, 5)

        let ranked = ChapterList.arrange(list, options: .init(groupMode: .priority, groupPriority: ["Gamma", "Beta"]), record: nil)
        // One version per chapter: Gamma first, then Beta, then the rest; 2 falls back to Beta.
        XCTAssertEqual(ranked.chapters.map(\.scanlator), ["Beta", "Beta", "Gamma", "Gamma", ""])
        XCTAssertEqual(ranked.chapters.map(\.chapterNumber), [1, 2, 3, nil, 4])
        let one = ranked.chapters[0].url, three = ranked.chapters[2].url
        XCTAssertEqual(ranked.alternates[one]?.map(\.scanlator), ["Alpha"], "The other version stays reachable")
        XCTAssertEqual(ranked.alternates[three]?.map(\.scanlator), ["Alpha"])
        XCTAssertEqual(ChapterList.ranked(groups, priority: ["Gamma", "Missing"]).map(\.name), ["Gamma", "Alpha", "Beta", ChapterList.noGroup])
    }

    func testPreferencesArePerSeriesWithDefaultsAndApplyEverywhere() {
        var preferences = ChapterListPreferences(saved: nil, legacyNewestFirst: true)
        XCTAssertTrue(preferences.defaults.descending, "The old Newest first switch carries over")
        var mine = preferences.options(for: "a")
        mine.sort = .number; mine.read = .unread; mine.hiddenGroups = ["Beta"]
        preferences.set(mine, for: "a")
        XCTAssertEqual(preferences.options(for: "a"), mine)
        XCTAssertEqual(preferences.options(for: "b"), preferences.defaults)
        var restored = ChapterListPreferences(saved: preferences.saved)
        XCTAssertEqual(restored.options(for: "a"), mine)
        XCTAssertEqual(restored.defaults.groupHiddenCount, 0, "Defaults never carry one series' groups")

        restored.applyEverywhere(ChapterListOptions(sort: .uploaded, descending: false, read: .all, hiddenGroups: ["Ignored"]))
        XCTAssertEqual(restored.defaults.sort, .uploaded)
        XCTAssertEqual(restored.options(for: "b").sort, .uploaded)
        XCTAssertEqual(restored.options(for: "a").sort, .uploaded)
        XCTAssertEqual(restored.options(for: "a").hiddenGroups, ["Beta"], "A series keeps its own group choices")
        XCTAssertTrue(restored.defaults.hiddenGroups.isEmpty)
        restored.reset("a")
        XCTAssertFalse(restored.hasOwnSettings("a"))
        XCTAssertTrue(DeviceSyncPreferences.keys.contains(ChapterListPreferences.storageKey))
    }

    func testEpisodeOrderIsRememberedPerAnime() {
        var order = EpisodeOrderPreferences()
        order.set(true, for: 21); order.set(true, for: 5); order.set(true, for: 21)
        XCTAssertEqual(order.ids, [5, 21], "Changing a show again moves it to the newest end")
        var restored = EpisodeOrderPreferences(saved: order.saved)
        XCTAssertTrue(restored.newestFirst(21))
        XCTAssertFalse(restored.newestFirst(99))
        restored.set(false, for: 21)
        XCTAssertEqual(EpisodeOrderPreferences(saved: restored.saved).ids, [5])
        for id in 0..<(EpisodeOrderPreferences.limit + 10) { restored.set(true, for: 1000 + id) }
        XCTAssertEqual(restored.ids.count, EpisodeOrderPreferences.limit)
        XCTAssertFalse(restored.newestFirst(5), "The oldest choice goes first")
        XCTAssertEqual(EpisodeOrderPreferences(saved: "not json").ids, [])
        XCTAssertTrue(DeviceSyncPreferences.keys.contains(EpisodeOrderPreferences.storageKey))
    }

    func testALongListStaysQuick() {
        let groups = ["Alpha", "Beta", "Gamma"]
        let list = (0..<6000).map { chapter(Double($0 / 3), group: groups[$0 % 3], uploaded: Int64($0), url: "/c/\($0)") }
        measure {
            _ = ChapterList.arrange(list, options: .init(sort: .number, descending: true, groupMode: .priority, groupPriority: ["Gamma"]), record: nil)
        }
    }
}

private extension ChapterListOptions {
    var groupHiddenCount: Int { hiddenGroups.count }
}
