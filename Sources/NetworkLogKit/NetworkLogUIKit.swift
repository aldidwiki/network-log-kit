import SwiftUI
import UIKit

public extension NetworkLogger {
    /// Presents the inspector once in the presenter's window, including when called repeatedly by a shake handler.
    @MainActor
    func presentInspector(from presenter: UIViewController, animated: Bool = true) {
        var top = presenter.viewIfLoaded?.window?.rootViewController ?? presenter
        while true {
            if top is UIHostingController<NetworkLogView> { return }
            guard let presented = top.presentedViewController else { break }
            top = presented
        }

        guard top.viewIfLoaded?.window != nil, !top.isBeingPresented, !top.isBeingDismissed else { return }
        top.present(makeViewController(), animated: animated)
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
