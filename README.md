# NetworkLogKit

NetworkLogKit is an iOS 15+ network inspector for Alamofire. It keeps the most recent 200 requests in memory through a shared event monitor. Capture starts when a session registers the monitor and continues while the inspector is closed. The inspector shows pending requests, request and response metadata, and bodies in Pretty or Raw mode. It also supports search, status filters, copy, and JSON export.

## Installation

In Xcode, select **File → Add Package Dependencies**, enter https://github.com/aldidwiki/network-log-kit.git, and choose a package version starting at 1.0.0. Add the `NetworkLogKit` product to your app target. The package uses Alamofire 5.6.4 or a compatible 5.x version.

## Capture requests

Register `NetworkLogger.shared` when you create the Alamofire session your app uses. Multiple sessions can register the same monitor and write to the same history. The example enables capture in Debug and lets the app decide how to expose the inspector.

```swift
import Alamofire
#if DEBUG
import NetworkLogKit
#endif

enum APIClient {
    #if DEBUG
    static let session = Session(eventMonitors: [NetworkLogger.shared])
    #else
    static let session = Session.default
    #endif
}
```

Send requests through `APIClient.session`. The monitor captures Alamofire data requests and preserves their original values in the inspector and exports.

Console logging is off by default. To print completed entries, including their original headers and bodies, enable it before sending requests. This setting applies to every session that uses the shared monitor.

```swift
NetworkLogger.shared.logsToConsole = true
```

## Present with SwiftUI

Use `NetworkLogView()` in an app-owned presentation. For a custom container, pass an `onClose` closure to control the close button.

```swift
import NetworkLogKit
import SwiftUI

struct DebugToolsView: View {
    @State private var showsNetworkLog = false

    var body: some View {
        Button("Open Network Log") { showsNetworkLog = true }
            .fullScreenCover(isPresented: $showsNetworkLog) {
                NetworkLogView()
            }
    }
}
```

## Present with UIKit

Call the factory from a `UIViewController`. The returned controller presents full screen and dismisses itself when the close button is tapped.

```swift
import NetworkLogKit
import UIKit

final class DebugViewController: UIViewController {
    @IBAction func showNetworkLog(_ sender: UIButton) {
        present(NetworkLogger.shared.makeViewController(), animated: true)
    }
}
```
