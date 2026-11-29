import XCTest
import UIKit
@testable import AnimeCompanion

final class CompanionDockScrollToTopTests: XCTestCase {
    @MainActor func testVisiblePageReturnsToInsetTopAndKeepsCarouselPosition() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let controller = UIViewController()
        window.rootViewController = controller; window.isHidden = false
        defer { window.isHidden = true }
        controller.view.layoutIfNeeded()
        let page = UIScrollView(frame: controller.view.bounds)
        page.contentInsetAdjustmentBehavior = .never
        page.contentInset.top = 64
        page.contentSize = CGSize(width: 390, height: 3000)
        page.contentOffset = CGPoint(x: 0, y: 650)
        // SwiftUI may disable status-bar scrolling when multiple panes exist.
        page.scrollsToTop = false
        controller.view.addSubview(page)
        let rail = UIScrollView(frame: CGRect(x: 0, y: 680, width: 390, height: 120))
        rail.contentSize = CGSize(width: 2000, height: 120)
        rail.contentOffset.x = 300
        page.addSubview(rail)
        XCTAssertTrue(CompanionDockScrollToTop.primaryScrollView(in: controller.view) === page)
        CompanionDockScrollToTop.perform(in: controller, animated: false)
        XCTAssertEqual(page.contentOffset.y, -64, accuracy: 0.1)
        XCTAssertEqual(rail.contentOffset.x, 300)
        XCTAssertTrue(window.rootViewController === controller)
    }

    @MainActor func testHiddenAndOffscreenPagesCannotWinTheScrollTarget() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let controller = UIViewController()
        window.rootViewController = controller; window.isHidden = false
        defer { window.isHidden = true }
        controller.view.layoutIfNeeded()
        let page = UIScrollView(frame: CGRect(x: 0, y: 100, width: 390, height: 600))
        page.contentSize = CGSize(width: 390, height: 2000)
        controller.view.addSubview(page)
        for hidden in [true, false] {
            let other = UIScrollView(frame: CGRect(x: hidden ? 0 : 500, y: 0, width: 390, height: 844))
            other.contentSize = CGSize(width: 390, height: 4000)
            other.isHidden = hidden
            controller.view.addSubview(other)
        }
        XCTAssertTrue(CompanionDockScrollToTop.primaryScrollView(in: controller.view) === page)
    }

    @MainActor func testRepeatedInstallationKeepsOneNonblockingDoubleTapAcrossTabSwitches() {
        let tabs = UITabBarController()
        tabs.viewControllers = [UIViewController(), UIViewController()]
        let initial = tabs.tabBar.gestureRecognizers?.count ?? 0
        CompanionDockScrollToTop.install(in: tabs, reduceMotion: false)
        tabs.selectedIndex = 1
        CompanionDockScrollToTop.install(in: tabs, reduceMotion: true)
        XCTAssertEqual(tabs.tabBar.gestureRecognizers?.count, initial + 1)
        let recognizer = tabs.tabBar.gestureRecognizers?.last as? UITapGestureRecognizer
        XCTAssertEqual(recognizer?.numberOfTapsRequired, 2)
        XCTAssertEqual(recognizer?.cancelsTouchesInView, false)
        XCTAssertEqual(recognizer?.delaysTouchesBegan, false)
        XCTAssertEqual(recognizer?.delaysTouchesEnded, false)
    }
}
