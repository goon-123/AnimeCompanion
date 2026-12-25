import SwiftUI
import UIKit

extension View {
    /// Keeps a text field above the keyboard on a page that scrolls. SwiftUI
    /// does this by itself for a field that is already there when it gets the
    /// keyboard, but not for one that appears and takes it in the same step.
    /// - Parameter text: What was typed: a list that gets shorter moves the field.
    func staysAboveKeyboard(_ focused: Bool, text: String) -> some View {
        background(KeyboardReveal(active: focused, text: text).accessibilityHidden(true))
    }
}

private struct KeyboardReveal: UIViewRepresentable {
    let active: Bool
    let text: String
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {
        let changed = view.active != active || view.text != text
        view.active = active; view.text = text
        if changed { view.reveal(after: 0.3) }
    }

    final class Probe: UIView {
        var active = false
        var text = ""
        /// The keyboard's top edge on screen, while it is up.
        private var keyboardTop: CGFloat?
        private var pending: DispatchWorkItem?
        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false; isAccessibilityElement = false
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(shown), name: UIResponder.keyboardDidShowNotification, object: nil)
            center.addObserver(self, selector: #selector(shown), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
            center.addObserver(self, selector: #selector(hidden), name: UIResponder.keyboardWillHideNotification, object: nil)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        @objc private func shown(_ note: Notification) {
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardTop = frame.height > 0 ? frame.minY : nil
            reveal(after: 0.05)
        }
        @objc private func hidden() { keyboardTop = nil; pending?.cancel() }
        /// Waits for the page to settle, then moves it only as far as needed.
        func reveal(after delay: TimeInterval) {
            pending?.cancel()
            guard active else { return }
            let work = DispatchWorkItem { [weak self] in self?.reveal() }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
        private func reveal() {
            guard active, let keyboardTop, let window, let scroll = enclosingScroll,
                  !scroll.isDragging, !scroll.isDecelerating else { return }
            let onScreen = window.convert(convert(bounds, to: nil), to: window.screen.coordinateSpace)
            let covered = onScreen.maxY + 16 - keyboardTop
            guard covered > 0.5 else { return }
            let inset = scroll.adjustedContentInset
            let last = max(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
            let target = min(scroll.contentOffset.y + covered, last)
            guard target > scroll.contentOffset.y else { return }
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: !UIAccessibility.isReduceMotionEnabled)
        }
        private var enclosingScroll: UIScrollView? {
            var ancestor = superview
            while let view = ancestor {
                if let scroll = view as? UIScrollView { return scroll }
                ancestor = view.superview
            }
            return nil
        }
    }
}
