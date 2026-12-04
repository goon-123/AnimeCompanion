import SwiftUI
import UIKit
import ObjectiveC

/// Observe double taps on the native bar without delaying its normal selection
/// or installing gestures in the page's scrolling content.
struct CompanionDockScrollToTopBridge: UIViewControllerRepresentable {
    let reduceMotion: Bool
    func makeUIViewController(context: Context) -> CompanionDockScrollToTopController {
        CompanionDockScrollToTopController(reduceMotion: reduceMotion)
    }
    func updateUIViewController(_ controller: CompanionDockScrollToTopController, context: Context) {
        controller.reduceMotion = reduceMotion
        if let tabs = controller.tabBarController { CompanionDockScrollToTop.install(in: tabs, reduceMotion: reduceMotion) }
    }
}

final class CompanionDockScrollToTopController: UIViewController {
    var reduceMotion: Bool
    init(reduceMotion: Bool) { self.reduceMotion = reduceMotion; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func loadView() {
        view = UIView(); view.backgroundColor = .clear; view.isUserInteractionEnabled = false
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let tabs = tabBarController { CompanionDockScrollToTop.install(in: tabs, reduceMotion: reduceMotion) }
    }
}

@MainActor
private final class CompanionDockDoubleTapHandler: NSObject, UIGestureRecognizerDelegate {
    weak var tabs: UITabBarController?
    var reduceMotion = false
    private lazy var doubleTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(returnToTop))
        tap.numberOfTapsRequired = 2
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        return tap
    }()
    init(tabs: UITabBarController) {
        self.tabs = tabs
        super.init()
        tabs.tabBar.addGestureRecognizer(doubleTap)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    @objc private func returnToTop() {
        guard let tabs, let selected = tabs.selectedViewController, tabs.presentedViewController == nil else { return }
        CompanionDockScrollToTop.perform(in: selected, animated: !reduceMotion)
    }
}

@MainActor
enum CompanionDockScrollToTop {
    private static var handlerKey: UInt8 = 0
    static func install(in tabs: UITabBarController, reduceMotion: Bool) {
        // One recognizer stays on the bar across tab switches. The first tap
        // can select a different tab and the second still returns it to the top.
        let handler: CompanionDockDoubleTapHandler
        if let existing = objc_getAssociatedObject(tabs.tabBar, &handlerKey) as? CompanionDockDoubleTapHandler { handler = existing }
        else {
            handler = CompanionDockDoubleTapHandler(tabs: tabs)
            objc_setAssociatedObject(tabs.tabBar, &handlerKey, handler, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        handler.reduceMotion = reduceMotion
    }
    static func perform(in controller: UIViewController, animated: Bool) {
        guard controller.presentedViewController == nil, let view = controller.viewIfLoaded else { return }
        view.endEditing(true)
        view.layoutIfNeeded()
        guard let scroll = primaryScrollView(in: view) else { return }
        // Preserve horizontal carousels, filters and the current navigation path.
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: -scroll.adjustedContentInset.top), animated: animated)
    }

    static func primaryScrollView(in root: UIView) -> UIScrollView? {
        guard let window = root.window else { return nil }
        var best: UIScrollView?
        var largestArea: CGFloat = 0
        func visit(_ view: UIView, visibleIn clip: CGRect) {
            guard !view.isHidden, view.alpha > 0.01 else { return }
            let visible = view.convert(view.bounds, to: window).intersection(clip)
            guard !visible.isNull, !visible.isEmpty else { return }
            if let scroll = view as? UIScrollView, scroll.isScrollEnabled,
               !(scroll is UITextView),
               scroll.alwaysBounceVertical || scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom > scroll.bounds.height + 1 {
                let area = visible.width * visible.height
                if area > largestArea { best = scroll; largestArea = area }
                // The outer page owns vertical scrolling; nested rails keep their positions.
                return
            }
            for child in view.subviews { visit(child, visibleIn: view.clipsToBounds ? visible : clip) }
        }
        visit(root, visibleIn: window.bounds)
        return best
    }
}
