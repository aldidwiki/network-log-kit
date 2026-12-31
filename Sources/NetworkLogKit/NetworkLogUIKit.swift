import SwiftUI
import UIKit

public extension NetworkLogger {
    /// Presents the inspector once in the presenter's window, including when called repeatedly by a shake handler.
    @MainActor
    func presentInspector(from presenter: UIViewController, animated: Bool = true) {
        presentInspector(from: presenter, showSourceViewControllerName: false, animated: animated)
    }

    /// When enabled, uses the visible UIKit screen's class name as the subtitle when the inspector opens.
    @MainActor
    func presentInspector(from presenter: UIViewController, showSourceViewControllerName: Bool, animated: Bool = true) {
        var presentingController = presenter.viewIfLoaded?.window?.rootViewController ?? presenter
        var source = presentingController
        while true {
            if source is UIHostingController<NetworkLogView> { return }
            if let presented = source.presentedViewController {
                presentingController = presented
                source = presented
            } else if let visible = (source as? UINavigationController)?.visibleViewController
                ?? (source as? UITabBarController)?.selectedViewController {
                source = visible
            } else {
                break
            }
        }

        guard presentingController.viewIfLoaded?.window != nil,
              !presentingController.isBeingPresented, !presentingController.isBeingDismissed
        else { return }

        if showSourceViewControllerName {
            additionalInfo = String(describing: type(of: source))
        }
        presentingController.present(makeViewController(), animated: animated)
    }

    /// Creates a full-screen inspector for presentation from a UIKit view controller.
    @MainActor
    func makeViewController() -> UIViewController {
        let controller = UIHostingController(rootView: NetworkLogView())
        controller.rootView = NetworkLogView(onClose: { [weak controller] in
            controller?.dismiss(animated: true)
        })
        controller.modalPresentationStyle = .fullScreen
        controller.overrideUserInterfaceStyle = .light
        return controller
    }
}
