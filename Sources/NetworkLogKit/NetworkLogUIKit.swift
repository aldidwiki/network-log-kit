import SwiftUI
import UIKit

public extension NetworkLogger {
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
