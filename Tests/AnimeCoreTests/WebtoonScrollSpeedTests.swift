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
        _ = hold.move(to: 5000); XCTAssertEqual(hold.speed, 1200)
        _ = hold.move(to: 5000 - WebtoonHoldSpeed.doubling); XCTAssertEqual(hold.speed, 600, accuracy: 0.01)
        _ = hold.move(to: -5000); XCTAssertEqual(hold.speed, 30)
    }
    /// Slowing down once used to lower the ceiling to 3× for good.
    func testEveryHoldReachesEverySpeedAgain() {
        var speed = 1200.0
        for target in [30.0, 1200, 360, 1200] {
            var hold = WebtoonHoldSpeed(speed: speed, at: 0)
            let distance = WebtoonHoldSpeed.doubling * log2(target / speed)
            _ = hold.move(to: distance + (distance > 0 ? WebtoonHoldSpeed.slack : -WebtoonHoldSpeed.slack))
            XCTAssertEqual(hold.speed, target, accuracy: 0.01)
            speed = WebtoonScrollSpeed.rounded(hold.speed)
            XCTAssertEqual(WebtoonScrollSpeed.label(speed), WebtoonScrollSpeed.label(target))
        }
    }
    func testInvertedHoldSpeedsUpWhenSlidUp() {
        var hold = WebtoonHoldSpeed(speed: 120, at: 400, inverted: true)
        _ = hold.move(to: 400 - WebtoonHoldSpeed.slack - WebtoonHoldSpeed.doubling)
        XCTAssertEqual(hold.speed, 240, accuracy: 0.01)
        _ = hold.move(to: 5000); XCTAssertEqual(hold.speed, 30)
        _ = hold.move(to: -5000); XCTAssertEqual(hold.speed, 1200)
    }
    func testOnlyAQuickStillTapOpensTheControls() {
        func tap(_ duration: Double, travel: Double = 2, fingers: Int = 1, auto: Bool = false, stopped: Bool = false) -> Bool {
            ReaderTap.isIntended(duration: duration, travel: travel, fingers: fingers, autoScrolling: auto, stoppedThePage: stopped)
        }
        XCTAssertTrue(tap(0.08)); XCTAssertTrue(tap(0.08, auto: true))
        XCTAssertFalse(tap(0.3, auto: true), "Resting a finger pauses auto-scroll")
        XCTAssertTrue(tap(0.3)); XCTAssertFalse(tap(0.5))
        XCTAssertFalse(tap(0.08, travel: 24)); XCTAssertFalse(tap(0.08, fingers: 2)); XCTAssertFalse(tap(0.08, stopped: true))
    }
    func testEachLevelIsFeltOnceAndAWobbleOnItIsNot() {
        var hold = WebtoonHoldSpeed(speed: 120, at: 0), ticks = 0
        for y in 1...300 where hold.move(to: Double(y)) { ticks += 1 }
        XCTAssertEqual(hold.speed, 1200)
        XCTAssertEqual(ticks, 7, "1.25×, 1.5×, 2×, 3×, 4×, 6× and 10×")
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
        XCTAssertEqual(old.autoScrollSpeed, 90); XCTAssertEqual(old.holdScrollSpeed, 90); XCTAssertTrue(old.speedHaptics); XCTAssertFalse(old.holdInverted)
        var changed = old; changed.holdScrollSpeed = 240; changed.speedHaptics = false; changed.holdInverted = true
        XCTAssertEqual(try JSONDecoder().decode(WebtoonPreferences.self, from: JSONEncoder().encode(changed)), changed)
    }
}
