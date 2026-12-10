import UIKit
import WebKit
import AnimeCore

/// A source's own site check, on screen for the person to complete.
///
/// Some extensions (MangaCloud, Comix) draw Cloudflare's check in a page of
/// their own and take the result from that page, so passing the check on the
/// website does not help them. The runtime marks such a page as a check; it
/// is never run out of sight. The page's own web view is shown here, and the
/// sheet closes when the source is done with it. Nothing here answers the
/// check: the person does, or Cloudflare lets them through.
@MainActor
enum MangaSiteCheckSheet {
    /// The screen to present over, while AniNext is in front.
    static func topController() -> UIViewController? {
        guard UIApplication.shared.applicationState == .active else { return nil }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }),
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first,
              var top = window.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// Shows the page; throws when no one could see it (AniNext in the
    /// background, or a check run that nobody is watching).
    static func present(_ web: WKWebView, onClose: @escaping @MainActor () -> Void) throws -> UIViewController {
        guard let top = topController() else { throw MangaExtensionError.websiteVerification }
        let sheet = UINavigationController(rootViewController: MangaSiteCheckController(web: web, onClose: onClose))
        // Only Cancel closes it: a swipe would leave the source waiting.
        sheet.isModalInPresentation = true
        sheet.view.accessibilityIdentifier = "manga-site-check"
        top.present(sheet, animated: true)
        return sheet
    }
}

private final class MangaSiteCheckController: UIViewController {
    private let web: WKWebView
    private let onClose: @MainActor () -> Void
    init(web: WKWebView, onClose: @escaping @MainActor () -> Void) {
        self.web = web; self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Site check"
        view.backgroundColor = .systemBackground
        let cancel = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.onClose() })
        cancel.accessibilityIdentifier = "manga-site-check-cancel"
        navigationItem.leftBarButtonItem = cancel

        let notice = UILabel()
        notice.text = "This source asks for a quick check before it can load. If a box appears, tap it. The check closes on its own when it is done."
        notice.font = .preferredFont(forTextStyle: .footnote)
        notice.adjustsFontForContentSizeCategory = true
        notice.numberOfLines = 0
        notice.textColor = .secondaryLabel
        notice.accessibilityIdentifier = "manga-site-check-notice"
        let banner = UIView()
        banner.backgroundColor = .secondarySystemBackground
        for item in [banner, notice, web] as [UIView] { item.translatesAutoresizingMaskIntoConstraints = false }
        banner.addSubview(notice)
        view.addSubview(banner)
        view.addSubview(web)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: guide.topAnchor),
            banner.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            notice.topAnchor.constraint(equalTo: banner.topAnchor, constant: 12),
            notice.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -12),
            notice.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            notice.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            web.topAnchor.constraint(equalTo: banner.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
}
