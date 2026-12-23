import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import AnimeCore

/// Back from anywhere on the page. It gives up as soon as a drag isn't clearly
/// sideways, so scrolling, which waits for that answer, starts without a delay.
final class ReaderBackPan: UIPanGestureRecognizer {
    private(set) var fromEdge = false
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard start == nil, numberOfTouches <= 1, let touch = touches.first else {
            // A second finger is a zoom.
            if state == .possible { state = .failed }
            return
        }
        start = touch.location(in: view?.window)
        fromEdge = Self.isEdge(touch, in: view)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let start, let point = touches.first?.location(in: view?.window) {
            decision = ReaderBackSwipe.decide(dx: Double(point.x - start.x), dy: Double(point.y - start.y), fromEdge: fromEdge)
            if decision == .fail { state = .failed; return }
        }
        super.touchesMoved(touches, with: event)
    }
    override func reset() { super.reset(); start = nil; fromEdge = false; decision = .wait }
    private(set) var decision = ReaderBackSwipe.Decision.wait

    static func isEdge(_ touch: UITouch, in view: UIView?) -> Bool {
        guard let view else { return false }
        return Double(touch.location(in: view).x) <= ReaderBackSwipe.edge
    }
}

/// Knows whether any finger is on the reader, page or controls, from the moment
/// it lands. It never recognizes anything, so it can't get in another gesture's way.
final class ReaderTouchObserver: UIGestureRecognizer {
    var changed: ((Bool) -> Void)?
    private var active = Set<UITouch>()
    /// Asks the touches themselves, so one a menu took over never counts as still down.
    var isDown: Bool { active.contains { $0.phase != .ended && $0.phase != .cancelled } }
    /// Whether the page was coasting when a finger landed, asked at that moment.
    var isCoasting: (() -> Bool)?
    /// The touch that last lifted, from its first finger to its last.
    struct Touch { var began = 0.0, ended = 0.0, start = CGPoint.zero, travel = 0.0, fingers = 0, stoppedThePage = false }
    private(set) var last: Touch?
    private var current = Touch()

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false; delaysTouchesBegan = false; delaysTouchesEnded = false
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let started = active.isEmpty
        active.formUnion(touches)
        if started, let touch = touches.first {
            current = Touch(began: touch.timestamp, start: touch.location(in: view?.window), stoppedThePage: isCoasting?() == true)
        }
        current.fingers = max(current.fingers, active.count)
        if started { changed?(true) }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            let point = touch.location(in: view?.window)
            current.travel = max(current.travel, Double(hypot(point.x - current.start.x, point.y - current.start.y)))
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches) }
    override func reset() { super.reset(); lifted(active) }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    private func lifted(_ touches: Set<UITouch>) {
        guard !active.isEmpty else { return }
        active.subtract(touches)
        guard active.isEmpty else { return }
        current.ended = touches.map(\.timestamp).max() ?? current.began
        last = current
        changed?(false)
        if state == .possible { state = .failed }
    }
}

/// The speed shown while holding. Its own object, so a sliding finger redraws
/// this label and not the whole reader.
@MainActor @Observable
final class ReaderSpeedIndicator {
    private(set) var speed = WebtoonScrollSpeed.baseline
    private(set) var visible = false
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ speed: Double) {
        if self.speed != speed { self.speed = speed }
        if !visible { visible = true }
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.1))
            guard !Task.isCancelled else { return }
            self?.visible = false
        }
    }
    func hide() { hiding?.cancel(); hiding = nil; if visible { visible = false } }
}

/// At the top of the page, where the holding hand doesn't cover it.
struct ReaderSpeedIndicatorView: View {
    let indicator: ReaderSpeedIndicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack {
            if indicator.visible {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
                    Text(WebtoonScrollSpeed.label(indicator.speed)).font(.subheadline.bold().monospacedDigit())
                        .contentTransition(reduceMotion ? ContentTransition.identity : ContentTransition.numericText(value: indicator.speed))
                }.foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 9)
                    .readerControlSurface(in: Capsule())
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: AnyTransition.scale(scale: 0.92)))
            }
            Spacer()
        }.padding(.top, 14).frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.18), value: indicator.visible)
            .animation(.snappy(duration: 0.15), value: indicator.speed)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
