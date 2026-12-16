import XCTest
@testable import AnimeCore

final class TrackingStatusToneTests: XCTestCase {
    func testAniListStatusesShareThePalette() {
        XCTAssertEqual(TrackingStatusTone(LibraryStatus.watching), .active)
        XCTAssertEqual(TrackingStatusTone(LibraryStatus.rewatching), .repeating)
        XCTAssertEqual(TrackingStatusTone(LibraryStatus.planning), .planned)
        XCTAssertEqual(TrackingStatusTone(LibraryStatus.paused), .paused)
        XCTAssertEqual(TrackingStatusTone(LibraryStatus.completed), .completed)
        XCTAssertEqual(TrackingStatusTone(LibraryStatus.dropped), .dropped)
        XCTAssertEqual(TrackingStatusTone(nil as LibraryStatus?), .untracked)
    }

    func testEveryAniListStatusHasItsOwnTone() {
        let tones = Set(LibraryStatus.allCases.map { TrackingStatusTone($0) })
        XCTAssertEqual(tones.count, LibraryStatus.allCases.count)
        XCTAssertFalse(tones.contains(.untracked))
    }

    func testMangaBakaStatesMatchTheAnimeTones() {
        XCTAssertEqual(TrackingStatusTone(reading: "reading"), TrackingStatusTone(LibraryStatus.watching))
        XCTAssertEqual(TrackingStatusTone(reading: "rereading"), TrackingStatusTone(LibraryStatus.rewatching))
        XCTAssertEqual(TrackingStatusTone(reading: "completed"), TrackingStatusTone(LibraryStatus.completed))
        XCTAssertEqual(TrackingStatusTone(reading: "dropped"), TrackingStatusTone(LibraryStatus.dropped))
        XCTAssertEqual(TrackingStatusTone(reading: "paused"), .paused)
        XCTAssertEqual(TrackingStatusTone(reading: "plan_to_read"), .planned)
        XCTAssertEqual(TrackingStatusTone(reading: "considering"), .planned)
        XCTAssertEqual(TrackingStatusTone(reading: "unknown"), .untracked)
        XCTAssertEqual(TrackingStatusTone(reading: nil), .untracked)
    }

    func testCombinedLibraryFiltersUseTheSameTones() {
        XCTAssertNil(TrackingStatusTone(CombinedLibraryStatus.all))
        XCTAssertEqual(TrackingStatusTone(CombinedLibraryStatus.active), .active)
        XCTAssertEqual(TrackingStatusTone(CombinedLibraryStatus.planned), .planned)
        XCTAssertEqual(TrackingStatusTone(CombinedLibraryStatus.completed), .completed)
        XCTAssertEqual(TrackingStatusTone(CombinedLibraryStatus.paused), .paused)
        XCTAssertEqual(TrackingStatusTone(CombinedLibraryStatus.dropped), .dropped)
    }

    func testOnlyWatchingAndRewatchingAreActive() {
        XCTAssertEqual(TrackingStatusTone.allCases.filter(\.isActive), [.active, .repeating])
    }
}
