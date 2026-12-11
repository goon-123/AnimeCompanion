import SwiftUI
import UIKit

/// Keeps the chapter list underneath the reader during an interactive exit.
struct MangaReaderPresentation: UIViewControllerRepresentable {
    @Environment(\.scenePhase) private var scenePhase
    @Binding var route: MangaReaderRoute?
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIViewController(context: Context) -> Anchor { Anchor() }

    func updateUIViewController(_ anchor: Anchor, context: Context) {
        // The custom UIKit presentation has its own SwiftUI root. Forward
        // the presenting window's phase on launch and every lifecycle change.
        guard let route else { return }
        if let reader = anchor.reader {
            if anchor.phase != scenePhase {
                anchor.phase = scenePhase
                reader.rootView = readerContent(route, anchor: anchor)
            }
            return
        }
        let selection = $route
        anchor.presentWhenReady = { [weak anchor] in
            guard let anchor, selection.wrappedValue?.id == route.id, anchor.reader == nil,
                  var presenter = anchor.view.window?.rootViewController else { return }
            while let presented = presenter.presentedViewController { presenter = presented }
            guard !presenter.isBeingDismissed else { return }
            anchor.phase = scenePhase
            let reader = UIHostingController(rootView: readerContent(route, anchor: anchor))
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

    private func readerContent(_ route: MangaReaderRoute, anchor: Anchor) -> AnyView {
        let content = WebtoonReaderView(route: route, scene: scenePhase) { [weak anchor] in
            anchor?.reader?.dismiss(animated: !reduceMotion)
        }
            .environmentObject(extensions).environmentObject(reading)
            .environmentObject(account).environmentObject(links)
        return AnyView(content)
    }

    final class Anchor: UIViewController {
        var phase: ScenePhase?
        var presentWhenReady: (() -> Void)?
        weak var reader: UIHostingController<AnyView>?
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
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swiped(_:)))
        edge.edges = .left
        edge.maximumNumberOfTouches = 1
        edge.delegate = self
        reader.view.addGestureRecognizer(edge)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let edge = gestureRecognizer as? UIScreenEdgePanGestureRecognizer,
              let reader, reader.presentedViewController == nil,
              reader.transitionCoordinator == nil, !reader.isBeingDismissed else { return false }
        let velocity = edge.velocity(in: edge.view)
        return velocity.x > abs(velocity.y) * 1.2
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer
    }

    @objc private func swiped(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard let reader, let view = gesture.view else { return }
        let distance = gesture.translation(in: view.window).x
        let progress = min(1, max(0, distance / max(1, view.bounds.width)))
        switch gesture.state {
        case .began:
            let driver = UIPercentDrivenInteractiveTransition()
            driver.completionCurve = .easeOut
            interaction = driver
            reader.dismiss(animated: true)
        case .changed:
            interaction?.update(progress)
        case .ended:
            let speed = gesture.velocity(in: view.window).x
            if speed >= 0 && (progress >= 0.28 || (distance >= 32 && speed >= 650)) {
                interaction?.finish()
            } else {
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
    let presenting: Bool
    init(presenting: Bool) { self.presenting = presenting }
    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval { 0.3 }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let key: UITransitionContextViewKey = presenting ? .to : .from
        guard let view = context.view(forKey: key) else { context.completeTransition(false); return }
        let translation = CGAffineTransform(translationX: context.containerView.bounds.width, y: 0)
        if presenting {
            view.frame = context.containerView.bounds
            context.containerView.addSubview(view)
            view.transform = translation
        }
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0, options: .curveLinear) {
            view.transform = self.presenting ? .identity : translation
        } completion: { _ in
            let completed = !context.transitionWasCancelled
            context.completeTransition(completed)
            view.transform = .identity
        }
    }
}
