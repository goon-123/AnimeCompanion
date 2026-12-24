import XCTest
@testable import AnimeCore

final class HomeLayoutTests: XCTestCase {
    // MARK: Migration
    func testTwoShortcutWidgetsBecomeOneWithoutLosingAnAction() {
        let both = HomePreferences(saved: #"{"version":5,"order":["search","featureLinks","reading","shortcuts"],"hidden":[],"shortcuts":["library","community","news"]}"#)
        XCTAssertEqual(both.shortcuts, [.library, .community, .news, .reading, .sourcesPlayback, .recommendations, .settings])
        XCTAssertEqual(Array(both.order.prefix(3)), [.search, .featureLinks, .reading])
        XCTAssertFalse(both.order.contains(.shortcuts))

        let quickOnly = HomePreferences(saved: #"{"version":5,"order":["featureLinks","shortcuts"],"hidden":["shortcuts"],"shortcuts":["library","","news"]}"#)
        XCTAssertEqual(quickOnly.shortcuts, [.library, .news], "Someone who hid Your companion doesn't get it back")
        XCTAssertFalse(quickOnly.hidden.contains(.featureLinks))

        let companionOnly = HomePreferences(saved: #"{"version":5,"order":["featureLinks","reading","shortcuts","news"],"hidden":["featureLinks"],"shortcuts":["library","community","news"]}"#)
        XCTAssertEqual(companionOnly.shortcuts, HomeShortcut.companion)
        XCTAssertEqual(Array(companionOnly.order.prefix(3)), [.reading, .featureLinks, .news], "It stands where Your companion stood")
        XCTAssertFalse(companionOnly.hidden.contains(.featureLinks))

        let neither = HomePreferences(saved: #"{"version":5,"order":["featureLinks","shortcuts"],"hidden":["featureLinks","shortcuts"],"shortcuts":["library","community","news"]}"#)
        XCTAssertTrue(neither.hidden.contains(.featureLinks))
        for value in [both, quickOnly, companionOnly, neither] { XCTAssertEqual(HomePreferences(saved: value.saved), value, "Migrated once") }
    }
    func testFeedsStayBesideTheirNeighboursWhenYourCompanionGoes() {
        let id = UUID()
        let old = #"{"version":6,"order":["shortcuts","weekly","reading"],"hidden":[],"slots":["shortcuts","weekly","feed.\#(id.uuidString.lowercased())","reading"]}"#
        let value = HomePreferences(saved: old)
        XCTAssertEqual(Array(value.slots.prefix(3)), [.section(.weekly), .feed(id), .section(.reading)])
        XCTAssertEqual(HomePreferences(saved: value.saved), value)
    }
    func testExploreKeepsItsTwoShortcutRowsApart() {
        let saved = #"{"version":2,"order":["widget.featureLinks","widget.shortcuts"],"hidden":[],"widgets":"{\"version\":5,\"order\":[],\"hidden\":[],\"shortcuts\":[\"library\",\"news\",\"\"]}"}"#
        let explore = ExplorePreferences(surface: .anime, saved: saved)
        XCTAssertEqual(explore.widgetOptions.shortcuts, [.library, .news])
        XCTAssertTrue(explore.visible.contains(.widget(.shortcuts)))
        let reopened = ExplorePreferences(surface: .anime, saved: explore.saved)
        XCTAssertEqual(reopened, explore)
    }
    func testEarlierSizesBecomeCountsAndOlderVersionsStillReadTheFile() throws {
        var value = HomePreferences(saved: #"{"version":5,"order":["reading"],"hidden":[],"sizes":{"reading":"expanded","watching":"compact"},"layouts":{"news":"compact"}}"#)
        XCTAssertEqual(value.count(for: .reading), 10); XCTAssertEqual(value.count(for: .watching), 3)
        XCTAssertEqual(value.layout(for: .news), .compact)
        value.setCount(7, for: .reading)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(value.saved.utf8)) as? [String: Any])
        XCTAssertEqual((object["sizes"] as? [String: String])?["reading"], "standard")
        XCTAssertEqual((object["shortcuts"] as? [String])?.count, 3)
        XCTAssertEqual(HomePreferences(saved: value.saved).count(for: .reading), 7)
    }

    // MARK: The picture on top
    private let untouched = #"{"version":7,"order":["greeting","search","featureLinks","welcome","syncStatus","weekly","news","community","watching","reading","airing"],"hidden":["today","catchUp","newChapters","activity","libraryStats","nextEpisode","tonightPick"],"actions":["news","calendar"],"shortcutLabels":false}"#
    func testAHomeNobodyArrangedOpensInTheNewLayoutWithItsShortcutsAndFeeds() {
        let value = HomePreferences(saved: untouched)
        XCTAssertEqual(value.visible, HomePreferences().visible)
        XCTAssertEqual(value.order, HomePreferences().order)
        XCTAssertEqual(value.shortcuts, [.news, .calendar]); XCTAssertFalse(value.shortcutLabels)
        XCTAssertEqual(HomePreferences(saved: value.saved), value, "Upgraded once")
        let id = UUID()
        let pinned = HomePreferences(saved: #"{"version":7,"order":["greeting"],"hidden":[],"slots":["feed.\#(id.uuidString.lowercased())","greeting"]}"#)
        XCTAssertEqual(pinned.pageSlots(feeds: [id]).last, .feed(id), "A pinned feed ends the new Home")
        XCTAssertEqual(HomePreferences(saved: pinned.saved), pinned)
    }
    func testAnArrangedHomeKeepsItsWidgetsOrderAndChoicesUnderThePicture() {
        let old = #"{"version":7,"order":["greeting","weekly","search","watching","planned","reading","news"],"hidden":["news","airing","community","featureLinks"],"styles":{"watching":"list","weekly":"featured","planned":"grid"},"counts":{"reading":9},"widths":{"weekly":"half"},"actions":["calendar"]}"#
        let value = HomePreferences(saved: old)
        XCTAssertEqual(value.pictures, [.watching, .reading], "What to go on with moves into the picture")
        XCTAssertEqual(value.pageSlots(feeds: []).compactMap(\.section), [.weekly, .planned, .welcome, .syncStatus])
        XCTAssertEqual(value.style(for: .weekly), .featured); XCTAssertEqual(value.style(for: .planned), .grid)
        XCTAssertEqual(value.count(for: .reading), 9); XCTAssertEqual(value.width(for: .section(.weekly)), .half)
        XCTAssertTrue(value.hidden.contains(.search), "The header has the search button")
        XCTAssertTrue(value.hidden.isSuperset(of: [.news, .airing, .community, .featureLinks, .nextEpisode, .newChapters, .tonightPick]))
        XCTAssertEqual(HomePreferences(saved: value.saved), value, "Upgraded once")
        // Widget options on Explore were never part of Home's layout.
        let explore = HomePreferences(saved: old, mergesCompanion: false)
        XCTAssertEqual(explore.style(for: .watching), .list); XCTAssertFalse(explore.hidden.contains(.search))
    }
    func testThePictureHoldsOnlyWidgetsWithThatStyleAndTheListStartsWithThem() {
        var value = HomePreferences()
        XCTAssertEqual(HomeSection.watching.title(of: .featured), "Picture on top")
        value.move(.reading, after: .libraryStats)
        XCTAssertEqual(Array(value.arrangement(feeds: []).prefix(3)), [.section(.watching), .section(.reading), .section(.welcome)])
        XCTAssertFalse(value.pageSlots(feeds: []).contains(.section(.reading)))
        XCTAssertFalse(value.arrangement(feeds: []).contains(.section(.greeting)), "The greeting is in the header")
        value.setStyle(.carousel, for: .reading)
        XCTAssertEqual(value.pictures, [.watching])
        XCTAssertEqual(value.pageSlots(feeds: []).last, .section(.reading), "Back in its own place as a shelf")
        value.setVisible(.watching, false)
        XCTAssertTrue(value.pictures.isEmpty)
    }
    func testMovingTheListLeavesHiddenWidgetsAndThePictureWhereTheyAre() {
        let id = UUID(); var value = HomePreferences(); value.pinFeed(id)
        value.setVisible(.weekly, false)
        let page = value.pageSlots(feeds: [id])
        let last = page.count - 1
        value.movePage(feeds: [id], fromOffsets: IndexSet(integer: last), toOffset: 0)
        XCTAssertEqual(value.pageSlots(feeds: [id]), [.feed(id)] + page.dropLast())
        XCTAssertEqual(value.slots.prefix(3), [.section(.greeting), .section(.watching), .section(.reading)])
        XCTAssertTrue(value.hidden.contains(.weekly))
        XCTAssertEqual(Set(value.order), Set(HomeSection.allCases)); XCTAssertEqual(value.slots.count, HomeSection.allCases.count + 1)
        let before = value
        value.movePage(feeds: [id], fromOffsets: IndexSet(integer: 99), toOffset: 0)
        value.movePage(feeds: [id], fromOffsets: IndexSet(integer: 0), toOffset: 99)
        XCTAssertEqual(value, before)
        XCTAssertEqual(HomePreferences(saved: value.saved), value)
    }

    // MARK: Options
    func testEveryChoiceRoundTripsAndResetsForOneWidgetOnly() {
        var value = HomePreferences()
        value.setStyle(.grid, for: .reading); value.setLayout(.compact, for: .reading); value.setCount(12, for: .reading)
        value.setWidth(.full, for: .section(.reading)); value.setStyle(.list, for: .watching)
        value.setShortcuts([.settings, .calendar]); value.shortcutLabels = false
        let id = UUID(); value.pinFeed(id); value.setWidth(.half, for: .feed(id))
        let reopened = HomePreferences(saved: value.saved)
        XCTAssertEqual(reopened, value)
        XCTAssertEqual(reopened.style(for: .reading), .grid); XCTAssertFalse(reopened.shortcutLabels)
        XCTAssertEqual(reopened.width(for: .feed(id)), .half)
        value.reset(.section(.reading))
        XCTAssertEqual(value.style(for: .reading), .featured); XCTAssertEqual(value.layout(for: .reading), .poster)
        XCTAssertEqual(value.count(for: .reading), 6); XCTAssertEqual(value.width(for: .section(.reading)), .automatic)
        XCTAssertEqual(value.style(for: .watching), .list, "Other widgets are left alone")
    }
    func testTheWeeklyCalendarHasTwoDesignsOfItsOwn() {
        var value = HomePreferences()
        XCTAssertEqual(value.style(for: .weekly), .grid)
        XCTAssertEqual(HomeSection.weekly.styles.map(HomeSection.weekly.title(of:)), ["Classic", "Day by day"])
        value.setStyle(.featured, for: .weekly)
        XCTAssertEqual(HomePreferences(saved: value.saved).style(for: .weekly), .featured)
        value.setStyle(.list, for: .weekly)
        XCTAssertEqual(value.style(for: .weekly), .featured, "Only its own two styles")
    }
    func testChoicesAWidgetDoesNotOfferAreIgnored() {
        var value = HomePreferences()
        value.setStyle(.grid, for: .weekly); value.setLayout(.compact, for: .weekly); value.setCount(3, for: .weekly)
        value.setStyle(.grid, for: .news); value.setCount(400, for: .reading); value.setCount(0, for: .news)
        XCTAssertEqual(value.style(for: .news), .featured)
        XCTAssertEqual(value.count(for: .reading), 20); XCTAssertEqual(value.count(for: .news), 1)
        XCTAssertEqual(HomePreferences(saved: value.saved), value)
        XCTAssertEqual(HomePreferences(saved: #"{"version":7,"order":[],"hidden":[],"counts":{"reading":-5},"styles":{"news":"grid","reading":"spiral"},"widths":{"feed.x":"half"}}"#).count(for: .reading), 1)
    }
    func testShortcutsReorderWithoutRepeatsOrLimitsBeingPassed() {
        var value = HomePreferences()
        value.setShortcuts([.news, .news, .calendar])
        XCTAssertEqual(value.shortcuts, [.news, .calendar])
        value.setShortcut(.library, true); value.setShortcut(.library, true); value.setShortcut(.news, false)
        XCTAssertEqual(value.shortcuts, [.calendar, .library])
        value.moveShortcuts(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(value.shortcuts, [.library, .calendar])
        value.setShortcuts(HomeShortcut.allCases)
        XCTAssertEqual(value.shortcuts.count, HomeShortcut.limit)
        value.setShortcuts([])
        XCTAssertEqual(HomePreferences(saved: value.saved).shortcuts, [], "An empty list stays empty")
    }
    func testNewWidgetsStartHiddenAndEveryWidgetIsInTheGalleryOnce() {
        let old = HomePreferences(saved: #"{"version":6,"order":["reading"],"hidden":[]}"#)
        XCTAssertTrue(old.hidden.contains(.newChapters)); XCTAssertTrue(old.hidden.contains(.activity))
        let offered = HomeWidgetCategory.allCases.flatMap(\.sections)
        XCTAssertEqual(offered.count, HomeSection.allCases.count); XCTAssertEqual(Set(offered), Set(HomeSection.allCases))
        XCTAssertFalse(offered.contains(.shortcuts))
    }

    // MARK: Rows
    func testHalvesPairInOrderAndALoneHalfTakesTheLine() {
        let slots: [HomeSlot] = [.weekly, .airing, .community, .news, .today, .weekly, .search].map(HomeSlot.section)
        let half: Set<HomeSlot> = [.section(.airing), .section(.community), .section(.today), .section(.search)]
        let rows = HomeRow.pack(slots, columns: 2) { half.contains($0) }
        XCTAssertEqual(rows.map { $0.slots.compactMap(\.section) }, [[.weekly], [.airing, .community], [.news], [.today], [.weekly], [.search]])
        XCTAssertEqual(rows.flatMap(\.slots), slots, "Order never changes")
        XCTAssertTrue(HomeRow.pack(slots, columns: 1) { _ in true }.allSatisfy { $0.slots.count == 1 })
        XCTAssertEqual(HomeColumns.single.count(width: 1200), 1)
        XCTAssertEqual(HomeColumns.automatic.count(width: 390), 1); XCTAssertEqual(HomeColumns.automatic.count(width: 760), 2)
    }
    func testAiringThisWeekAlwaysHasItsOwnLineUnlessAskedOtherwise() {
        var value = HomePreferences()
        XCTAssertFalse(value.isHalf(.section(.weekly))); XCTAssertTrue(value.isHalf(.section(.airing)))
        value.setStyle(.carousel, for: .airing); XCTAssertFalse(value.isHalf(.section(.airing)))
        value.setWidth(.half, for: .section(.weekly)); XCTAssertTrue(value.isHalf(.section(.weekly)))
    }

    // MARK: Content
    private func record(_ name: String, saved: Bool = true, read: [Int], chapters: [Int], upload: Int64 = 0) -> MangaReadingRecord {
        let title = MangaTitleReference(source: MangaSourceReference(extensionID: "fixture", sourceID: "1", name: "Fixture", language: "en", homeURL: "https://example.com"),
                                        manga: SourceManga(url: "/" + name, title: name))
        var record = MangaReadingRecord(title: title, saved: saved)
        record.positions = read.map { MangaReadingPosition(chapterURL: "/\($0)", chapterName: "Chapter \($0)", pageIndex: 1, pageCount: 2, fraction: 1, completed: true, updatedAt: Date(timeIntervalSince1970: 1_000_000)) }
        record.setChapters(chapters.map { SourceMangaChapter(url: "/\($0)", name: "Chapter \($0)", uploadedAt: upload) }, checkedAt: Date(timeIntervalSince1970: 1))
        return record
    }
    func testNewChaptersCountPastTheFurthestReadOnly() {
        let values = HomeReadingContent.newChapters([
            record("skipped", read: [5], chapters: [1, 2, 3, 4, 5, 6, 7], upload: 1_000),
            record("newest", read: [1], chapters: [1, 2], upload: 9_000_000),
            record("caught up", read: [3], chapters: [1, 2, 3]),
            record("never opened", read: [], chapters: [1, 2, 3]),
            record("not saved", saved: false, read: [1], chapters: [1, 2]),
        ])
        XCTAssertEqual(values.map(\.record.title.manga.title), ["newest", "skipped"])
        XCTAssertEqual(values.map(\.count), [1, 2])
    }
    func testActivityCoversSevenDaysEndingToday() {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
        var reading = record("a", read: [], chapters: [1])
        reading.positions = [ago(0.01), ago(1), ago(1.1), ago(9)].enumerated().map {
            MangaReadingPosition(chapterURL: "/\($0.offset)", chapterName: "C", pageIndex: 0, pageCount: 1, fraction: 1, completed: true, updatedAt: $0.element)
        }
        let playback = ["1:1": PlaybackProgress(position: 0, duration: 10, finished: true, updatedAt: ago(2)),
                        "1:2": PlaybackProgress(position: 5, duration: 10, finished: false, updatedAt: ago(2))]
        let value = HomeActivity(records: [reading], playback: playback, now: now, calendar: calendar)
        XCTAssertEqual(value.days.count, 7); XCTAssertEqual(value.chapters, 3); XCTAssertEqual(value.episodes, 1)
        XCTAssertEqual(value.days.last?.chapters, 1); XCTAssertEqual(value.busiest, 2)
        XCTAssertTrue(HomeActivity(records: [], playback: [:], now: now, calendar: calendar).isEmpty)
    }
    func testCountdownsAndTimeLeftReadNaturally() {
        let now = Date(timeIntervalSince1970: 0)
        func label(_ seconds: Double) -> String { HomeCountdown.label(to: now.addingTimeInterval(seconds), now: now) }
        XCTAssertEqual(label(-1), "Now"); XCTAssertEqual(label(30), "1m"); XCTAssertEqual(label(3600), "1h")
        XCTAssertEqual(label(18_720), "5h 12m"); XCTAssertEqual(label(86_400), "1d"); XCTAssertEqual(label(273_600), "3d 4h")
        XCTAssertEqual(HomeCountdown.remaining(PlaybackProgress(position: 720, duration: 1440, finished: false)), "12 min left")
        XCTAssertEqual(HomeCountdown.remaining(PlaybackProgress(position: 0, duration: 7200, finished: false)), "2 hr 0 min left")
        XCTAssertNil(HomeCountdown.remaining(PlaybackProgress(position: 5, duration: nil, finished: false)))
    }
}
