import NetworkLogKit
import UIKit
import XCTest

final class NetworkLogPresentationTests: XCTestCase {
    @MainActor
    func testRepeatedPresentationKeepsOneInspectorAndCanReopenAfterDismissal() throws {
        let presenter = PresentationRecorder()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        window.rootViewController = presenter
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let logger = NetworkLogger.shared
        logger.presentInspector(from: presenter)
        let inspector = try XCTUnwrap(presenter.presentedViewController)

        logger.presentInspector(from: presenter, animated: false)
        logger.presentInspector(from: inspector, animated: false)
        XCTAssertEqual(presenter.presentationCount, 1)
        XCTAssertTrue(presenter.presentedViewController === inspector)

        presenter.presented = nil
        logger.presentInspector(from: presenter, animated: false)
        let reopenedInspector = try XCTUnwrap(presenter.presentedViewController)
        XCTAssertEqual(presenter.presentationCount, 2)
        XCTAssertFalse(reopenedInspector === inspector)
    }
}

private final class PresentationRecorder: UIViewController {
    var presented: UIViewController?
    private(set) var presentationCount = 0

    override var presentedViewController: UIViewController? { presented }

    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        presentationCount += 1
        presented = viewControllerToPresent
        completion?()
    }
}
