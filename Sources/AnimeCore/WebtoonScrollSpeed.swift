import Foundation

/// Reader scroll speeds as people see them: multiples of a comfortable pace.
/// Speeds stay stored in points per second, so nothing saved before changes.
public enum WebtoonScrollSpeed {
    /// 1×: a phone screen of artwork about every seven seconds.
    public static let baseline = 120.0
    public static let multipliers = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4, 6, 10]
    public static let levels = multipliers.map { $0 * baseline }

    public static func label(_ speed: Double) -> String {
        let hundredths = Int((speed / baseline * 100).rounded())
        let whole = hundredths / 100, rest = hundredths % 100
        if rest == 0 { return "\(whole)×" }
        return rest % 10 == 0 ? "\(whole).\(rest / 10)×" : "\(whole)." + (rest < 10 ? "0\(rest)×" : "\(rest)×")
    }
    /// The next level up or down; the speed itself at either end.
    public static func faster(than speed: Double) -> Double { levels.first { $0 > speed + 0.5 } ?? speed }
    public static func slower(than speed: Double) -> Double { levels.last { $0 < speed - 0.5 } ?? speed }
    /// The closest level, by ratio: 2.5× is as far from 2× as it feels.
    public static func nearestIndex(to speed: Double) -> Int {
        let value = log(max(1, speed))
        return levels.indices.min { abs(log(levels[$0]) - value) < abs(log(levels[$1]) - value) } ?? 0
    }
    /// Speeds set by hand are kept to a twentieth, so they read well.
    public static func rounded(_ speed: Double) -> Double { (speed / baseline * 20).rounded() / 20 * baseline }
}

/// Changes the speed of a hold as the finger slides: down is faster and up is
/// slower, or the other way round. Every hold can reach every speed. The same distance always multiplies the speed by the same amount,
/// so slow speeds are as easy to set as fast ones.
public struct WebtoonHoldSpeed {
    /// How far to slide to double or halve the speed.
    public static let doubling = 80.0
    /// A resting finger wobbles this much without changing anything.
    public static let slack = 14.0
    public private(set) var speed: Double
    private let range: ClosedRange<Double>
    /// 1 when down is faster, -1 when up is.
    private let direction: Double
    private var position: Double
    private var moving = false
    private var lastLevel: Double?

    public init(speed: Double, at position: Double, inverted: Bool = false) {
        self.speed = speed; self.position = position
        direction = inverted ? -1 : 1
        range = min(speed, WebtoonScrollSpeed.levels[0])...max(speed, WebtoonPreferences.scrollSpeedRange.upperBound)
        lastLevel = WebtoonScrollSpeed.levels.first { abs($0 - speed) < 0.5 }
    }

    /// Whether the finger has set a speed, rather than only held still.
    public var changed: Bool { moving }

    /// Follows the finger. True when it reached another speed level.
    public mutating func move(to next: Double) -> Bool {
        var distance = next - position
        if !moving {
            guard abs(distance) > Self.slack else { return false }
            moving = true
            distance -= distance > 0 ? Self.slack : -Self.slack
        }
        position = next
        let previous = speed
        // Clamping here, not at the end, makes a turn back at a limit answer at once.
        speed = min(range.upperBound, max(range.lowerBound, previous * pow(2, direction * distance / Self.doubling)))
        if let last = lastLevel, abs(speed / last - 1) > 0.08 { lastLevel = nil }
        let passed = min(previous, speed) - 0.01...max(previous, speed) + 0.01
        guard speed != previous, let level = WebtoonScrollSpeed.levels.last(where: { passed.contains($0) && $0 != lastLevel }),
              abs(previous - level) > 0.01 else { return false }
        lastLevel = level
        return true
    }
}

/// Eases the scroll speed toward its target, so starting, resuming and changing
/// speed never jerk the page.
public struct WebtoonScrollPace {
    private static let ease = 0.2
    private var speed = 0.0
    private var previousTime: Double?
    public init() {}
    public mutating func reset() { speed = 0; previousTime = nil }
    public mutating func next(timestamp: Double, target: Double) -> Double {
        let elapsed = previousTime.map { min(0.1, max(0, timestamp - $0)) } ?? 0
        previousTime = timestamp
        speed += (target - speed) * (1 - exp(-elapsed / Self.ease))
        if abs(target - speed) < 0.5 { speed = target }
        return speed
    }
}

/// Whether a touch was a tap meant to show or hide the reader's controls, and not
/// a finger that paused the page, stopped it or moved it.
public enum ReaderTap {
    /// A touch that rests longer than this was a pause. Auto-scroll is stricter:
    /// there, resting a finger on the page is how to pause.
    public static let longest = 0.35
    public static let longestWhileScrolling = 0.2
    /// A finger that wandered further than this was dragging.
    public static let travel = 10.0

    public static func isIntended(duration: Double, travel: Double, fingers: Int, autoScrolling: Bool, stoppedThePage: Bool) -> Bool {
        fingers == 1 && !stoppedThePage && travel <= Self.travel
            && duration <= (autoScrolling ? longestWhileScrolling : longest)
    }
}

/// When a drag in the reader means Back. It can start anywhere on the page, so
/// it has to be clearly sideways; from the left edge it can be looser.
public enum ReaderBackSwipe {
    public enum Decision: Equatable, Sendable { case wait, begin, fail }
    public static let edge = 28.0

    public static func decide(dx: Double, dy: Double, fromEdge: Bool) -> Decision {
        guard max(abs(dx), abs(dy)) >= 6 else { return .wait }
        guard dx > 0, dx > abs(dy) * (fromEdge ? 1.2 : 1.8) else { return .fail }
        return dx >= 9 ? .begin : .wait
    }
    /// Whether letting go closes the reader: far enough, or a quick flick.
    public static func finishes(distance: Double, width: Double, velocity: Double) -> Bool {
        guard velocity > -80 else { return false }
        return distance >= min(200, width * 0.32) || (distance >= 36 && velocity >= 550)
    }
}
