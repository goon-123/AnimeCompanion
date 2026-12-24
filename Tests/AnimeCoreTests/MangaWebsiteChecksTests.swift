import XCTest
@testable import AnimeCore

final class MangaWebsiteChecksTests: XCTestCase {
    private func verdict(_ states: [MangaWebsiteCheckState]) -> (MangaWebsiteCheckWatch.Verdict, Int) {
        var watch = MangaWebsiteCheckWatch()
        for (index, state) in states.enumerated() {
            let verdict = watch.read(state)
            if verdict != .waiting { return (verdict, index + 1) }
        }
        return (.waiting, states.count)
    }

    func testACheckThatClearsItselfPassesOnceTheWebsiteStays() {
        XCTAssertEqual(verdict([.loading, .challenge, .challenge, .clear, .clear]).0, .passed)
        // One clear glance between two checks is the page reloading.
        XCTAssertEqual(verdict([.challenge, .clear, .challenge, .clear]).0, .waiting)
    }

    func testAWebsiteThatOpensWithoutACheckPassesAfterAWhile() {
        let (result, glances) = verdict(Array(repeating: .clear, count: 10))
        XCTAssertEqual(result, .passed)
        XCTAssertEqual(glances, 5, "Long enough for a check to show up first")
    }

    func testACheckThatWaitsForATapGoesToThePerson() {
        let (result, glances) = verdict(Array(repeating: .challenge, count: 60))
        XCTAssertEqual(result, .needsPerson)
        XCTAssertEqual(Double(glances) * MangaWebsiteCheckWatch.interval, 15.4, accuracy: 0.01)
    }

    func testABlockedOrSilentWebsiteGoesToThePerson() {
        XCTAssertEqual(verdict([.loading, .blocked, .blocked, .blocked]).0, .needsPerson)
        let (result, glances) = verdict(Array(repeating: .loading, count: 60))
        XCTAssertEqual(result, .needsPerson)
        XCTAssertEqual(glances, 43)
    }

    func testANewPassFromTheWebsiteCountsEvenWhereAWidgetStays() {
        var watch = MangaWebsiteCheckWatch()
        XCTAssertEqual(watch.read(.challenge), .waiting)
        XCTAssertEqual(watch.read(.challenge, cleared: true), .passed)
        var blocked = MangaWebsiteCheckWatch()
        XCTAssertEqual(blocked.read(.blocked, cleared: true), .waiting)
    }

    func testSourcesOnOneWebsiteShareAVisit() {
        func source(_ id: String, _ page: String) -> MangaWebsiteVisit.Source {
            .init(id: id, key: "key-" + id, page: URL(string: page)!)
        }
        let visits = MangaWebsiteVisit.plan([
            source("a-en", "https://www.owned.example/search?q=1"), source("b", "https://other.example/"),
            source("a-fr", "https://owned.example/"), source("a-en", "https://owned.example/")
        ])
        XCTAssertEqual(visits.map(\.host), ["owned.example", "other.example"])
        XCTAssertEqual(visits[0].sources.map(\.id), ["a-en", "a-fr"])
        XCTAssertEqual(visits[0].page.absoluteString, "https://www.owned.example/search?q=1", "The page that was challenged")
    }

    func testAWebsiteIsTriedOnceInTenMinutes() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var attempts = MangaWebsiteAttempts()
        XCTAssertTrue(attempts.mayTry("owned.example", now: start))
        attempts.began("owned.example", now: start)
        XCTAssertFalse(attempts.mayTry("owned.example", now: start.addingTimeInterval(599)))
        XCTAssertTrue(attempts.mayTry("owned.example", now: start.addingTimeInterval(600)))
        XCTAssertTrue(attempts.mayTry("other.example", now: start))
        XCTAssertFalse(attempts.justPassed("owned.example", now: start))
        attempts.passed("owned.example", now: start)
        XCTAssertTrue(attempts.justPassed("owned.example", now: start.addingTimeInterval(60)))
        attempts.began("owned.example", now: start.addingTimeInterval(700))
        XCTAssertFalse(attempts.justPassed("owned.example", now: start.addingTimeInterval(701)), "A new visit starts over")
    }
}
