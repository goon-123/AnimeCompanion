import SwiftUI
import UIKit
import AnimeCore

/// Keeps the chapter list underneath the reader during an interactive exit.
struct MangaReaderPresentation: UIViewControllerRepresentable {
    @Binding var route: MangaReaderRoute?
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIViewController(context: Context) -> Anchor { Anchor() }

    func updateUIViewController(_ anchor: Anchor, context: Context) {
        guard let route, anchor.reader == nil else { return }
        let selection = $route
        anchor.presentWhenReady = { [weak anchor] in
            guard let anchor, selection.wrappedValue?.id == route.id, anchor.reader == nil,
                  let window = anchor.view.window, let scene = window.windowScene,
                  var presenter = window.rootViewController else { return }
            while let presented = presenter.presentedViewController { presenter = presented }
            guard !presenter.isBeingDismissed else { return }
            let reader = UIHostingController(rootView: readerContent(route, scene: scene, anchor: anchor))
            reader.modalPresentationStyle = .custom
            reader.modalPresentationCapturesStatusBarAppearance = true
            reader.transitioningDelegate = anchor.transition
            anchor.transition.finished = { [weak anchor] in
                anchor?.reader = nil
                if selection.wrappedValue?.id == route.id { selection.wrappedValue = nil }
            }
            anchor.reader = reader
            anchor.transition.attach(to: reader)
            presenter.present(reader, animated: !reduceMotion)
        }
        DispatchQueue.main.async { [weak anchor] in anchor?.presentWhenReady?() }
    }

    private func readerContent(_ route: MangaReaderRoute, scene: UIWindowScene, anchor: Anchor) -> AnyView {
        let content = WebtoonReaderView(route: route, scene: scene) { [weak anchor] in
            anchor?.reader?.dismiss(animated: !reduceMotion)
        }
            .environmentObject(extensions).environmentObject(reading)
            .environmentObject(account).environmentObject(links)
        return AnyView(content)
    }

    final class Anchor: UIViewController {
        var presentWhenReady: (() -> Void)?
        weak var reader: UIViewController?
        fileprivate let transition = ReaderTransition()

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            presentWhenReady?()
        }
    }
}

@MainActor
private final class ReaderTransition: NSObject, UIViewControllerTransitioningDelegate, UIGestureRecognizerDelegate {
    weak var reader: UIViewController?
    var finished: (() -> Void)?
    private var interaction: UIPercentDrivenInteractiveTransition?

    func attach(to reader: UIViewController) {
        self.reader = reader
        let back = ReaderBackPan(target: self, action: #selector(swiped(_:)))
        back.maximumNumberOfTouches = 1
        back.delegate = self
        reader.view.addGestureRecognizer(back)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if ReaderBackPan.isEdge(touch, in: gestureRecognizer.view) { return true }
        var view = touch.view
        while let current = view {
            // Sliders and buttons keep their own drags.
            if current is UIControl { return false }
            if let scroll = current as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 {
                // A zoomed or sideways page moves sideways instead.
                return false
            }
            if current is WebtoonScrollView { return true }
            view = current.superview
        }
        // On the reader's controls only the edge goes back. With no page shown
        // (loading, or an error) there is nothing else to drag.
        return gestureRecognizer.view.map { !Self.showsPages($0) } ?? false
    }
    private static func showsPages(_ view: UIView) -> Bool {
        view is WebtoonScrollView || view.subviews.contains { showsPages($0) }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let back = gestureRecognizer as? ReaderBackPan, back.decision == .begin,
              let reader, reader.presentedViewController == nil,
              reader.transitionCoordinator == nil, !reader.isBeingDismissed else { return false }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer
    }

    @objc private func swiped(_ gesture: ReaderBackPan) {
        guard let reader, let view = gesture.view else { return }
        let width = max(1, view.bounds.width)
        let distance = gesture.translation(in: view.window).x
        let progress = min(1, max(0, distance / width))
        switch gesture.state {
        case .began:
            // Starts from here, so the page doesn't jump to the finger.
            gesture.setTranslation(.zero, in: view.window)
            let driver = UIPercentDrivenInteractiveTransition()
            driver.completionCurve = .easeOut
            interaction = driver
            reader.dismiss(animated: true)
        case .changed:
            interaction?.update(progress)
        case .ended:
            let speed = gesture.velocity(in: view.window).x
            if ReaderBackSwipe.finishes(distance: Double(distance), width: Double(width), velocity: Double(speed)) {
                // Carries on at about the finger's own speed.
                let natural = speed / width * CGFloat(ReaderSlide.duration)
                interaction?.completionSpeed = min(1.8, max(0.9, natural))
                interaction?.finish()
            } else {
                interaction?.completionSpeed = 0.9
                interaction?.cancel()
            }
            interaction = nil
        case .cancelled, .failed:
            interaction?.cancel()
            interaction = nil
        default:
            break
        }
    }

    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        ReaderSlide(presenting: true)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        ReaderSlide(presenting: false)
    }

    func interactionControllerForDismissal(using animator: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        interaction
    }

    func presentationController(forPresented presented: UIViewController, presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        ReaderPresentationController(presentedViewController: presented, presenting: presenting) { [weak self] in self?.finished?() }
    }
}

private final class ReaderPresentationController: UIPresentationController {
    private let dismissed: () -> Void

    init(presentedViewController: UIViewController, presenting: UIViewController?, dismissed: @escaping () -> Void) {
        self.dismissed = dismissed
        super.init(presentedViewController: presentedViewController, presenting: presenting)
    }

    override var shouldRemovePresentersView: Bool { false }
    override var shouldPresentInFullscreen: Bool { true }
    override var frameOfPresentedViewInContainerView: CGRect { containerView?.bounds ?? .zero }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        if presentedViewController.transitionCoordinator == nil {
            presentedView?.frame = frameOfPresentedViewInContainerView
        }
    }

    override func dismissalTransitionDidEnd(_ completed: Bool) {
        super.dismissalTransitionDidEnd(completed)
        if completed { dismissed() }
    }
}

private final class ReaderSlide: NSObject, UIViewControllerAnimatedTransitioning {
    static let duration: TimeInterval = 0.3
    let presenting: Bool
    init(presenting: Bool) { self.presenting = presenting }
    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval { Self.duration }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let key: UITransitionContextViewKey = presenting ? .to : .from
        guard let view = context.view(forKey: key) else { context.completeTransition(false); return }
        let container = context.containerView
        let translation = CGAffineTransform(translationX: container.bounds.width, y: 0)
        if presenting {
            view.frame = container.bounds
            container.addSubview(view)
            view.transform = translation
        }
        // The page underneath brightens as the reader slides away, as in a push.
        let shade = UIView(frame: container.bounds)
        shade.backgroundColor = .black
        shade.alpha = presenting ? 0 : 0.35
        shade.isUserInteractionEnabled = false
        container.insertSubview(shade, belowSubview: view)
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0,
                       options: context.isInteractive ? .curveLinear : .curveEaseOut) {
            view.transform = self.presenting ? .identity : translation
            shade.alpha = self.presenting ? 0.35 : 0
        } completion: { _ in
            let completed = !context.transitionWasCancelled
            shade.removeFromSuperview()
            context.completeTransition(completed)
            view.transform = .identity
        }
    }
}
