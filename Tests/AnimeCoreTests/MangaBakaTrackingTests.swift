import XCTest
@testable import AnimeCore

final class MangaBakaTrackingTests: XCTestCase {
    private let alpha = MangaSourceReference(extensionID: "ext.alpha", sourceID: "1", name: "Alpha", language: "en", homeURL: "https://alpha.example")
    private let beta = MangaSourceReference(extensionID: "ext.beta", sourceID: "2", name: "Beta", language: "en", homeURL: "https://beta.example")
    private let base = Date(timeIntervalSince1970: 1_780_000_000)

    private func title(_ source: MangaSourceReference, _ name: String) -> MangaTitleReference {
        MangaTitleReference(source: source, manga: SourceManga(url: "/" + source.sourceID + "/" + name, title: name))
    }
    private func link(_ title: MangaTitleReference, series: Int, account: String = "reader", at offset: TimeInterval = 0) -> MangaSourceLink {
        MangaSourceLink(library: MangaSourceLinkTarget(accountID: account, seriesID: series, title: title.manga.title, searchTitles: [title.manga.title]),
                        title: title, updatedAt: base.addingTimeInterval(offset))
    }
    private func entry(_ id: Int, state: String, chapter: Double?) throws -> MangaBakaLibraryEntry {
        var record: [String: Any] = ["series_id": id, "state": state, "series": ["id": id, "title": "Series \(id)", "type": "manga"]]
        if let chapter { record["progress_chapter"] = chapter }
        return try JSONDecoder().decode(MangaBakaLibraryEntry.self, from: JSONSerialization.data(withJSONObject: record))
    }
    private func saved(_ titles: [MangaTitleReference], read: [String: [String]] = [:]) -> MangaReadingState {
        var state = MangaReadingState()
        for title in titles {
            state.save(title, saved: true)
            for name in read[title.id] ?? [] {
                state.record(title, position: MangaReadingPosition(chapterURL: title.manga.url + "/" + name, chapterName: name,
                                                                   pageIndex: 9, pageCount: 10, fraction: 1, completed: true, updatedAt: base))
            }
        }
        return state
    }

    func testLinkAloneIsNotTracking() throws {
        let one = title(alpha, "Blue Lantern")
        let links = [link(one, series: 7)]
        XCTAssertEqual(MangaBakaTrackingState(links: [], accountID: "reader", list: nil), .local)
        XCTAssertEqual(MangaBakaTrackingState(links: links, accountID: "reader", list: nil), .unchecked)
        let empty = MangaBakaReadingList(accountID: "reader", library: [])
        XCTAssertEqual(MangaBakaTrackingState(links: links, accountID: "reader", list: empty), .notInList)
        XCTAssertFalse(MangaBakaTrackingState(links: links, accountID: "reader", list: empty).isTracked)
        XCTAssertTrue(MangaBakaTrackingState(links: links, accountID: "reader", list: empty).isLinked)
        let list = MangaBakaReadingList(accountID: "reader", library: [try entry(7, state: "dropped", chapter: 12)])
        let state = MangaBakaTrackingState(links: links, accountID: "reader", list: list)
        XCTAssertEqual(state.entry?.status, .dropped)
        XCTAssertEqual(state.entry?.chapter, 12)
        XCTAssertEqual(state.entry?.label, "Dropped")
    }

    func testOtherAccountAndStaleListAreNeverTracked() throws {
        let one = title(alpha, "Blue Lantern")
        let list = MangaBakaReadingList(accountID: "reader", library: [try entry(7, state: "reading", chapter: 3)])
        // Linked through another account: the connected list says nothing about it.
        XCTAssertEqual(MangaBakaTrackingState(links: [link(one, series: 7, account: "other")], accountID: "reader", list: list), .otherAccount)
        // A list checked for another account is no evidence for this one.
        XCTAssertEqual(MangaBakaTrackingState(links: [link(one, series: 7, account: "second")], accountID: "second", list: list), .unchecked)
        // The newest link of the connected account decides.
        let state = MangaBakaTrackingState(links: [link(one, series: 9, at: 0), link(one, series: 7, at: 10)], accountID: "reader", list: list)
        XCTAssertTrue(state.isTracked)
    }

    func testCheckSplitsTrackedFromLinkedOnlyAcrossSources() throws {
        let tracked = title(alpha, "Tracked One"), missing = title(alpha, "Imported Only"), plain = title(beta, "Plain Saved")
        let sibling = title(beta, "Imported Only")
        var state = saved([tracked, missing, plain, sibling], read: [sibling.id: ["Chapter 4", "Chapter 5", "Chapter 5.5", "Extra 1"]])
        _ = state.link([missing.id, sibling.id])
        let entries = state.libraryEntries { _ in true }
        let links = [link(tracked, series: 1), link(missing, series: 2), link(title(alpha, "Unsaved"), series: 3)]
        let list = MangaBakaReadingList(accountID: "reader", library: [try entry(1, state: "completed", chapter: 40), try entry(3, state: "reading", chapter: 1)])
        let check = MangaBakaTrackingCheck(entries: entries, links: links, list: list)
        XCTAssertEqual(check.tracked.map(\.seriesID), [1])
        XCTAssertEqual(check.notInList.map(\.seriesID), [2], "Only saved series are checked; a link alone is not tracking")
        XCTAssertEqual(check.unlinked, 1)
        // Progress read on any source of the series counts; extras and half chapters don't.
        XCTAssertEqual(check.notInList.first?.localChapter, 5)
    }

    func testAddingSendsStatusAndLocalChapterOnly() throws {
        let one = title(alpha, "Imported Only")
        let state = saved([one], read: [one.id: ["Chapter 1", "Chapter 2"]])
        let check = MangaBakaTrackingCheck(entries: state.libraryEntries { _ in true }, links: [link(one, series: 2)],
                                           list: MangaBakaReadingList(accountID: "reader", library: []))
        let item = try XCTUnwrap(check.notInList.first)
        XCTAssertEqual(MangaBakaTrackingCheck.status(for: item, choice: nil), .reading)
        let update = try MangaBakaTrackingCheck.update(for: item, choice: nil, isPrivate: true)
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(update)) as? [String: Any])
        XCTAssertEqual(sent["state"] as? String, "reading")
        XCTAssertEqual((sent["progress_chapter"] as? NSNumber)?.doubleValue, 2)
        XCTAssertTrue(sent["rating"] == nil || sent["rating"] is NSNull, "Adding never sets a rating")
        XCTAssertTrue(sent["note"] == nil || sent["note"] is NSNull, "Adding never sets a note")
        XCTAssertEqual(sent["is_private"] as? Bool, true)
        // Plan to read never claims progress.
        let planned = try MangaBakaTrackingCheck.update(for: item, choice: .planToRead, isPrivate: true)
        XCTAssertEqual(planned.state, "plan_to_read")
        XCTAssertNil(planned.chapter)

        let unread = title(beta, "Never Opened")
        let fresh = MangaBakaTrackingCheck(entries: saved([unread]).libraryEntries { _ in true }, links: [link(unread, series: 5)],
                                           list: MangaBakaReadingList(accountID: "reader", library: []))
        XCTAssertEqual(MangaBakaTrackingCheck.status(for: try XCTUnwrap(fresh.notInList.first), choice: nil), .planToRead)
    }

    func testReadingListAndSyncLogRoundTrip() throws {
        var list = MangaBakaReadingList(accountID: "reader", checkedAt: base, library: [try entry(1, state: "paused", chapter: 3)])
        list.record(try entry(2, state: "plan_to_read", chapter: nil))
        list.remove(1)
        let decoded = try JSONDecoder().decode(MangaBakaReadingList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(decoded, list)
        XCTAssertEqual(decoded.entry(2)?.status, .planToRead)
        XCTAssertNil(decoded.entry(1))

        var log = MangaBakaSyncLog()
        log.set(.init(outcome: .failed, chapter: 4, message: "Offline", at: base), for: "a")
        log.set(.init(outcome: .synced, chapter: 4, at: base.addingTimeInterval(5)), for: "a")
        XCTAssertEqual(log.record(for: "a")?.outcome, .synced)
        for index in 0..<(MangaBakaSyncLog.limit + 5) {
            log.set(.init(outcome: .synced, chapter: 1, at: base.addingTimeInterval(Double(index + 10))), for: "k\(index)")
        }
        XCTAssertEqual(log.records.count, MangaBakaSyncLog.limit)
        XCTAssertNil(log.record(for: "a"), "The oldest results are dropped first")
        XCTAssertEqual(try JSONDecoder().decode(MangaBakaSyncLog.self, from: JSONEncoder().encode(log)), log)
    }

    func testRunStopsOnlyForAccountAndConnectionProblems() {
        XCTAssertEqual(MangaBakaRunProblem(MangaBakaError.unauthorized), .signIn)
        XCTAssertEqual(MangaBakaRunProblem(MangaBakaError.http(403)), .signIn)
        XCTAssertEqual(MangaBakaRunProblem(MangaBakaError.rateLimited(30)), .busy(30))
        XCTAssertEqual(MangaBakaRunProblem(URLError(.notConnectedToInternet)), .offline)
        XCTAssertNil(MangaBakaRunProblem(MangaBakaError.http(404)))
        XCTAssertNil(MangaBakaRunProblem(MangaBakaError.http(500)))
        XCTAssertNil(MangaBakaRunProblem(MangaBakaError.message("Check the reading status, progress and rating.")))
    }
}
