import NetworkLogKit
import UIKit
import XCTest

final class NetworkLogPresentationTests: XCTestCase {
    @MainActor
    func testRepeatedPresentationKeepsOneInspectorAndCanReopenAfterDismissal() throws {
        let presenter = PresentationRecorder()
        presenter.viewControllers = [UINavigationController(rootViewController: SplashViewController())]
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        window.rootViewController = presenter
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let logger = NetworkLogger.shared
        let previousAdditionalInfo = logger.additionalInfo
        defer { logger.additionalInfo = previousAdditionalInfo }
        logger.additionalInfo = "Custom subtitle"
        logger.presentInspector(from: presenter)
        let inspector = try XCTUnwrap(presenter.presentedViewController)
        XCTAssertEqual(logger.additionalInfo, "Custom subtitle")

        logger.presentInspector(from: presenter, showSourceViewControllerName: true, animated: false)
        logger.presentInspector(from: inspector, showSourceViewControllerName: true, animated: false)
        XCTAssertEqual(presenter.presentationCount, 1)
        XCTAssertTrue(presenter.presentedViewController === inspector)
        XCTAssertEqual(logger.additionalInfo, "Custom subtitle")

        presenter.presented = nil
        logger.presentInspector(from: presenter, showSourceViewControllerName: true, animated: false)
        let reopenedInspector = try XCTUnwrap(presenter.presentedViewController)
        XCTAssertEqual(presenter.presentationCount, 2)
        XCTAssertFalse(reopenedInspector === inspector)
        XCTAssertEqual(logger.additionalInfo, "SplashViewController")

        logger.presentInspector(from: reopenedInspector, showSourceViewControllerName: true, animated: false)
        XCTAssertEqual(logger.additionalInfo, "SplashViewController")
    }
}

private final class SplashViewController: UIViewController {}

private final class PresentationRecorder: UITabBarController {
    var presented: UIViewController?
    private(set) var presentationCount = 0

    override var presentedViewController: UIViewController? { presented }

    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        presentationCount += 1
        presented = viewControllerToPresent
        completion?()
    }
}
