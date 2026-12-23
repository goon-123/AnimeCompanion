import XCTest
@testable import AnimeCore

final class WebtoonScrollSpeedTests: XCTestCase {
    func testLabelsReadAsMultipliers() {
        XCTAssertEqual(WebtoonScrollSpeed.levels.map(WebtoonScrollSpeed.label),
                       ["0.25×", "0.5×", "0.75×", "1×", "1.25×", "1.5×", "2×", "3×", "4×", "6×", "10×"])
        XCTAssertEqual(WebtoonScrollSpeed.label(45), "0.38×", "A speed saved before keeps its exact pace")
        XCTAssertEqual(WebtoonScrollSpeed.label(126), "1.05×")
        XCTAssertEqual(WebtoonScrollSpeed.label(WebtoonScrollSpeed.rounded(164)), "1.35×")
    }
    func testStepsMoveToTheNextLevelFromAnySpeed() {
        XCTAssertEqual(WebtoonScrollSpeed.faster(than: 120), 150)
        XCTAssertEqual(WebtoonScrollSpeed.slower(than: 120), 90)
        XCTAssertEqual(WebtoonScrollSpeed.faster(than: 45), 60)
        XCTAssertEqual(WebtoonScrollSpeed.slower(than: 45), 30)
        XCTAssertEqual(WebtoonScrollSpeed.slower(than: 15), 15)
        XCTAssertEqual(WebtoonScrollSpeed.faster(than: 1200), 1200)
        XCTAssertEqual(WebtoonScrollSpeed.levels[WebtoonScrollSpeed.nearestIndex(to: 45)], 60)
    }
    func testHoldingStillKeepsTheSpeedAndSlidingChangesIt() {
        var hold = WebtoonHoldSpeed(speed: 120, at: 400)
        XCTAssertFalse(hold.move(to: 410)); XCTAssertFalse(hold.move(to: 392))
        XCTAssertEqual(hold.speed, 120); XCTAssertFalse(hold.changed)
        _ = hold.move(to: 400 + WebtoonHoldSpeed.slack + WebtoonHoldSpeed.doubling)
        XCTAssertEqual(hold.speed, 240, accuracy: 0.01); XCTAssertTrue(hold.changed)
        _ = hold.move(to: 400 + WebtoonHoldSpeed.slack)
        XCTAssertEqual(hold.speed, 120, accuracy: 0.01)
        _ = hold.move(to: 400 + WebtoonHoldSpeed.slack - WebtoonHoldSpeed.doubling)
        XCTAssertEqual(hold.speed, 60, accuracy: 0.01)
    }
    func testHoldStopsAtItsLimitsAndTurnsBackAtOnce() {
        var hold = WebtoonHoldSpeed(speed: 120, at: 0)
        _ = hold.move(to: 5000); XCTAssertEqual(hold.speed, 360)
        _ = hold.move(to: 5000 - WebtoonHoldSpeed.doubling); XCTAssertEqual(hold.speed, 180, accuracy: 0.01)
        _ = hold.move(to: -5000); XCTAssertEqual(hold.speed, 30)
        var fast = WebtoonHoldSpeed(speed: 720, at: 0)
        _ = fast.move(to: 500); XCTAssertEqual(fast.speed, 720, "A faster saved speed isn't cut")
    }
    func testEachLevelIsFeltOnceAndAWobbleOnItIsNot() {
        var hold = WebtoonHoldSpeed(speed: 120, at: 0), ticks = 0
        for y in 1...200 where hold.move(to: Double(y)) { ticks += 1 }
        XCTAssertEqual(hold.speed, 360)
        XCTAssertEqual(ticks, 4, "1.25×, 1.5×, 2× and 3×")
        var wobble = WebtoonHoldSpeed(speed: 120, at: 0); ticks = 0
        for y in [15.0, 40, 41, 39, 41, 39, 40] where wobble.move(to: y) { ticks += 1 }
        XCTAssertEqual(ticks, 1)
    }
    func testPaceEasesInAndSettlesOnTheTarget() {
        var pace = WebtoonScrollPace(), last = 0.0
        for frame in 0...240 {
            let speed = pace.next(timestamp: Double(frame) / 120, target: 240)
            XCTAssertGreaterThanOrEqual(speed, last); XCTAssertLessThanOrEqual(speed - last, 12)
            last = speed
        }
        XCTAssertEqual(last, 240)
        pace.reset()
        XCTAssertEqual(pace.next(timestamp: 500, target: 240), 0, "Resuming starts from rest")
    }
    func testBackSwipeNeedsAClearlySidewaysDrag() {
        XCTAssertEqual(ReaderBackSwipe.decide(dx: 3, dy: 2, fromEdge: false), .wait)
        XCTAssertEqual(ReaderBackSwipe.decide(dx: 12, dy: 3, fromEdge: false), .begin)
        XCTAssertEqual(ReaderBackSwipe.decide(dx: 12, dy: 9, fromEdge: false), .fail)
        XCTAssertEqual(ReaderBackSwipe.decide(dx: 12, dy: 9, fromEdge: true), .begin)
        XCTAssertEqual(ReaderBackSwipe.decide(dx: 1, dy: -7, fromEdge: false), .fail)
        XCTAssertEqual(ReaderBackSwipe.decide(dx: -12, dy: 0, fromEdge: true), .fail)
    }
    func testBackSwipeFinishesOnDistanceOrFlickAndNotWhenPulledBack() {
        XCTAssertTrue(ReaderBackSwipe.finishes(distance: 130, width: 390, velocity: 0))
        XCTAssertTrue(ReaderBackSwipe.finishes(distance: 210, width: 1024, velocity: 0))
        XCTAssertTrue(ReaderBackSwipe.finishes(distance: 45, width: 390, velocity: 800))
        XCTAssertFalse(ReaderBackSwipe.finishes(distance: 60, width: 390, velocity: 100))
        XCTAssertFalse(ReaderBackSwipe.finishes(distance: 300, width: 390, velocity: -300))
    }
    func testReaderSpeedsAreSeparateAndOldSettingsKeepTheirs() throws {
        XCTAssertEqual(WebtoonPreferences().autoScrollSpeed, 120)
        let old = try JSONDecoder().decode(WebtoonPreferences.self, from: Data(#"{"autoScrollSpeed":90}"#.utf8))
        XCTAssertEqual(old.autoScrollSpeed, 90); XCTAssertEqual(old.holdScrollSpeed, 90); XCTAssertTrue(old.speedHaptics)
        var changed = old; changed.holdScrollSpeed = 240; changed.speedHaptics = false
        XCTAssertEqual(try JSONDecoder().decode(WebtoonPreferences.self, from: JSONEncoder().encode(changed)), changed)
    }
}
