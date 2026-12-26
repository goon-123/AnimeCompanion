import SwiftUI
import UIKit
import WebKit

/// Keep UIKit's interactive back gesture first in line. A public edge recognizer
/// supplies Back when a hidden bar disables it, and closes a sheet at its root.
/// No global navigation-controller delegates or private gesture targets change.
struct AppNavigationStack<Root: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @StateObject private var navigator = StackNavigator()
    private let path: Binding<NavigationPath>?
    private let rootBack: (() -> Void)?
    private let root: Root

    init(path: Binding<NavigationPath>? = nil, rootBack: (() -> Void)? = nil,
         @ViewBuilder content: () -> Root) {
        self.path = path; self.rootBack = rootBack; root = content()
    }

    var body: some View {
        let _ = navigator.attach(path)
        Group {
            if let path { NavigationStack(path: path) { supportedRoot } }
            else { NavigationStack(path: $navigator.path) { supportedRoot } }
        }.environment(\.stackNavigator, navigator)
    }
    private var supportedRoot: some View {
        // Every route works in every stack, including sheets.
        root.appRoutes()
            .background(BackSwipeBridge(enabled: true, rootBack: rootBack ?? (isPresented ? { dismiss() } : nil)))
    }
}

extension View {
    /// Full-screen readers/viewers use their existing close action, including
    /// saving reading progress, instead of dismissing their presenting screen.
    func backSwipe(enabled: Bool = true, action: @escaping () -> Void) -> some View {
        background(BackSwipeBridge(enabled: enabled, rootBack: action))
    }
}

private struct BackSwipeBridge: UIViewControllerRepresentable {
    let enabled: Bool
    let rootBack: (() -> Void)?
    func makeUIViewController(context: Context) -> BackSwipeController {
        let controller = BackSwipeController()
        controller.enabled = enabled; controller.rootBack = rootBack
        return controller
    }
    func updateUIViewController(_ controller: BackSwipeController, context: Context) {
        controller.enabled = enabled; controller.rootBack = rootBack
        controller.attachWhenReady()
    }
    static func dismantleUIViewController(_ controller: BackSwipeController, coordinator: ()) { controller.detach() }
}

private final class BackSwipeController: UIViewController, UIGestureRecognizerDelegate {
    var enabled = true
    var rootBack: (() -> Void)?
    private weak var host: UIViewController?
    private var pendingBack: (() -> Void)?
    private lazy var edge: UIScreenEdgePanGestureRecognizer = {
        let gesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swiped(_:)))
        gesture.edges = .left; gesture.maximumNumberOfTouches = 1
        gesture.delegate = self
        return gesture
    }()

    override func loadView() {
        let view = UIView(); view.backgroundColor = .clear; view.isUserInteractionEnabled = false
        self.view = view
    }
    override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); attachWhenReady() }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); attach() }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); attach() }

    func attachWhenReady() { DispatchQueue.main.async { [weak self] in self?.attach() } }
    private func attach() {
        guard parent != nil else { return }
        let target: UIViewController
        if let navigationController { target = navigationController }
        else {
            var current: UIViewController = self
            while let parent = current.parent { current = parent }
            target = current
        }
        guard target !== host else { return }
        detach(); host = target
        target.view.addGestureRecognizer(edge)
        if let native = (target as? UINavigationController)?.interactivePopGestureRecognizer {
            // A normal push continues to use the native interactive transition.
            edge.require(toFail: native)
            #if DEBUG
            if SwipeRecorder.isOn { native.addTarget(self, action: #selector(nativeMoved(_:))) }
            #endif
        }
    }
    #if DEBUG
    @objc private func nativeMoved(_ gesture: UIGestureRecognizer) {
        guard gesture.state != .changed, let navigation = host as? UINavigationController else { return }
        SwipeRecorder.note("iOS \(SwipeRecorder.name(gesture.state)) at \(Int(gesture.location(in: navigation.view).x))", in: navigation.view)
        guard gesture.state == .began else { return }
        let count = navigation.viewControllers.count
        SwipeRecorder.note("pages \(count), moving \(navigation.transitionCoordinator != nil)", in: navigation.view)
        navigation.transitionCoordinator?.notifyWhenInteractionChanges { [weak navigation] context in
            SwipeRecorder.note("let go, \(context.isCancelled ? "stays" : "goes back") from \(Int(context.percentComplete * 100))%", in: navigation?.view)
        }
    }
    #endif
    func detach() { edge.view?.removeGestureRecognizer(edge); host = nil; pendingBack = nil }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        #if DEBUG
        if SwipeRecorder.isOn, let host {
            let native = (host as? UINavigationController)?.interactivePopGestureRecognizer
            SwipeRecorder.note("touch at \(Int(touch.location(in: nil).x)), iOS's gesture \(native?.isEnabled == true ? "on" : "off")", in: host.view)
        }
        #endif
        // Embedded source/add-on browsers retain their own page-back history.
        var touched = touch.view
        while let view = touched {
            // Text selection and paste-menu gestures belong to the editor.
            if view is UITextField || view is UITextView { return false }
            if let web = view as? WKWebView, web.allowsBackForwardNavigationGestures, web.canGoBack { return false }
            touched = view.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // A reader/collection pan waits for the edge gesture. Vertical movement
        // promptly fails Back in shouldBegin, so normal scrolling is unaffected.
        guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        pendingBack = nil
        guard enabled, let host, host.viewIfLoaded?.window != nil,
              !host.isBeingDismissed, !host.isBeingPresented, host.transitionCoordinator == nil else { return false }
        var ancestor: UIViewController? = host
        while let current = ancestor {
            if current.presentedViewController != nil { return false }
            ancestor = current.parent
        }
        let velocity = edge.velocity(in: edge.view)
        guard velocity.x > abs(velocity.y) * 1.2 else { return false }
        if let navigation = host as? UINavigationController, navigation.viewControllers.count > 1,
           let top = navigation.topViewController {
            pendingBack = { [weak navigation, weak top] in
                guard let navigation, let top, navigation.topViewController === top,
                      navigation.transitionCoordinator == nil else { return }
                navigation.popViewController(animated: true)
            }
        } else {
            // Respect interactiveDismissDisabled while an editor is saving.
            ancestor = host
            while let current = ancestor {
                if current.isModalInPresentation { return false }
                ancestor = current.parent
            }
            pendingBack = rootBack
        }
        return pendingBack != nil
    }

    @objc private func swiped(_ gesture: UIScreenEdgePanGestureRecognizer) {
        #if DEBUG
        if SwipeRecorder.isOn, gesture.state != .changed { SwipeRecorder.note("AniNext \(SwipeRecorder.name(gesture.state))", in: gesture.view) }
        #endif
        switch gesture.state {
        case .ended:
            let distance = gesture.translation(in: gesture.view).x
            let speed = gesture.velocity(in: gesture.view).x
            let threshold = min(140, max(64, (gesture.view?.bounds.width ?? 320) * 0.25))
            let action = pendingBack; pendingBack = nil
            if enabled && (distance >= threshold || (distance >= 24 && speed >= 650)) { action?() }
        case .cancelled, .failed: pendingBack = nil
        default: break
        }
    }
}

#if DEBUG
/// What became of each swipe from the edge, for the UI tests that ask with
/// `--ui-swipe-recorder`. They read it from a label too small to see.
@MainActor private enum SwipeRecorder {
    static let isOn = CommandLine.arguments.contains("--ui-swipe-recorder")
    private static let label: UILabel = {
        let label = UILabel(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        label.font = .systemFont(ofSize: 1); label.alpha = 0.02
        label.isAccessibilityElement = true; label.accessibilityIdentifier = "swipe-recorder"
        return label
    }()
    static func note(_ text: String, in view: UIView?) {
        guard isOn, let window = view?.window else { return }
        if label.window !== window { window.addSubview(label) }
        label.accessibilityLabel = String(((label.accessibilityLabel ?? "") + " | " + text).suffix(900))
    }
    static func name(_ state: UIGestureRecognizer.State) -> String {
        switch state {
        case .began: "began"
        case .ended: "ended"
        case .cancelled: "cancelled"
        case .failed: "failed"
        case .changed: "moved"
        default: "waiting"
        }
    }
}
#endif
