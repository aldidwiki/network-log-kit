# NetworkLogKit

NetworkLogKit is an iOS 15+ network inspector for apps that use Alamofire. Attach its shared event monitor to your app's `Session` to inspect requests, responses, and failures from SwiftUI or UIKit. Capture runs while the inspector is closed and keeps the 200 most recent entries in memory.

## Screenshots

| Request list | Request detail | JSON response viewer |
| :---: | :---: | :---: |
| [<img src="screenshots/network-log-list.png" width="240" alt="Network Log list showing HTTP statuses, a pending request, and a transport failure">](screenshots/network-log-list.png) | [<img src="screenshots/request-detail.png" width="240" alt="POST order detail with HTTP 201, timing, and request and response sections">](screenshots/request-detail.png) | [<img src="screenshots/response-json.png" width="240" alt="Response Body viewer showing formatted JSON with line numbers and folding controls">](screenshots/response-json.png) |

Captured on an iPhone 17 simulator using local fixture data. Select an image to open it at full size.

## Installation

1. In Xcode, select **File → Add Package Dependencies**.
2. Enter `https://github.com/aldidwiki/network-log-kit.git` and select a version starting at `1.0.0`.
3. Add the `NetworkLogKit` product to your app target.

The package targets iOS 15+, declares Swift tools 5.9, and accepts Alamofire 5.x starting at `5.6.4`. The Alamofire version resolved for your app must also support your toolchain. The `logsToConsole` option was added after tag `1.0.0`. Select the `master` branch in Xcode to use that API before it appears in a tagged release.

## Capture requests

Pass `NetworkLogger.shared` in `eventMonitors` when constructing the `Session` that sends your requests. Multiple sessions can register the same monitor and write to the same history. The example attaches the monitor in Debug builds.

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

Route calls through `APIClient.session.request(...)`. Standalone `AF.request(...)` calls use Alamofire's default session and fall outside this configuration.

### Console output

Console logging is off by default. To print completed entries, including their original headers and bodies, enable it before sending requests. This setting applies to every session that uses the shared monitor.

```swift
NetworkLogger.shared.logsToConsole = true
```

Set the option back to `false` to stop console output. The monitor continues to capture requests for the inspector and export in either setting.

### Decode payloads in your app

Set `NetworkLogger.shared.payloadDecoder` before sending requests. The hook defaults to `nil` and applies to all sessions on the shared monitor. Your app supplies the decoding or decryption functions and owns their keys and configuration. The hook receives the captured `Data`, direction, URL, method, headers, content type, request ID, and the HTTP status when available for a response.

```swift
import Foundation
import NetworkLogKit

func configureNetworkLogDecoder(
    decodeRequest: @escaping @Sendable (Data) async throws -> Data,
    decodeResponse: @escaping @Sendable (Data) async throws -> Data
) {
    NetworkLogger.shared.payloadDecoder = { context in
        guard context.url?.host == "api.example.com" else { return nil }

        let data: Data
        switch context.direction {
        case .request: data = try await decodeRequest(context.data)
        case .response: data = try await decodeResponse(context.data)
        }
        return NetworkLogDecodedPayload(data: data, contentType: "application/json")
    }
}
```

Opening a request detail automatically runs the decoder for the body cards shown there. A successful result is labeled **Decoded**, expands in place, and can be opened in the full-screen viewer. Copy and Share from the decoded body use the displayed text. The console and **Export** of the complete history use the standard captured entries.

Request decoding uses the body and headers from the latest Alamofire `URLRequest`, including changes made by a request adapter. Response decoding uses the received body and response metadata. The inspector falls back to the original capture if the hook returns `nil`, throws, or returns an empty or unsupported body. Decoding can run concurrently for the request and response, so make your app's decoder safe to call concurrently. Setting the hook to `nil` restores capture without retaining extra body bytes for future requests.

## Open the inspector

The host app decides where to present the inspector. A debug menu or toolbar action can open it even after requests have already finished.

Set `NetworkLogger.shared.additionalInfo` on the main actor to show a custom subtitle in the inspector.

```swift
NetworkLogger.shared.additionalInfo = "SplashViewController"
```

The subtitle updates while the inspector is open. An empty or whitespace-only value restores the default subtitle.

### SwiftUI

Use `NetworkLogView()` in an app-owned presentation. For both a button and a shake handler, set the same `showsNetworkLog` binding to `true` and attach a single `.fullScreenCover` to the enclosing view. For a custom container, pass an `onClose` closure to control the close button.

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

### UIKit

Call `presentInspector(from:)` from a button or your existing shake handler. Repeated calls in the same window leave the open inspector on screen, including when it has presented a share sheet. After dismissal, the next shake or button tap can open it again.

Pass `showSourceViewControllerName: true` to set the subtitle to the visible UIKit screen's class name when the inspector opens. A repeated shake keeps the original subtitle.

```swift
import NetworkLogKit
import UIKit

final class DebugViewController: UIViewController {
    @IBAction func showNetworkLog(_ sender: UIButton) {
        NetworkLogger.shared.presentInspector(from: self)
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        guard motion == .motionShake else { return }
        NetworkLogger.shared.presentInspector(from: self, showSourceViewControllerName: true)
    }
}
```

Use `makeViewController()` when your app manages the inspector's presentation directly.

## How capture works

1. Alamofire delivers callbacks on the shared monitor's serial queue. When it creates the first URL request for a supported request ID, the monitor records a start time and submits a **Pending** entry.
2. When the request finishes, the monitor uses the first request and the received response to build the final entry. It records the HTTP status, headers, available bodies, and duration. If the request ends before receiving an HTTP response, the entry carries a failure such as timeout, offline, connection failure, or cancellation.
3. The main-actor store replaces the pending entry using the same ID. If a request finishes without a recorded start, the monitor can add a completed entry directly. The inspector observes the store live, and new entries appear at the top.

Duration is shown in milliseconds. The monitor uses Alamofire's last available task interval, falling back to elapsed time since the recorded start. Retries share one entry. After a redirect, the detail view can show the final response URL alongside the original request URL.

## Read and export logs

| Control | Behavior |
| --- | --- |
| **Search** | Matches request URL, response URL, HTTP method, and status text or reason. Use the payload viewer to search inside a body. |
| **Success**, **Error**, **Pending** | Success covers HTTP `200`–`399`. Error covers HTTP `400` and above and failures without an HTTP response. Pending means the request is still awaiting completion. The counts reflect the full history. |
| **Request Detail** | Switch between Overview, Request, and Response. Expand headers and bodies, copy available values, or step through the requests from the list where you opened the detail. |
| **Payload viewer** | Open a text body full screen. Pretty mode formats JSON with syntax highlighting and collapsible sections. Raw shows the captured text. Use line wrapping and case-insensitive search to navigate the body. Copy and Share use the text from the selected mode. |
| **Clear** | Prompts for confirmation, then removes every entry in the shared history. A request whose pending entry was cleared stays out of the history when it finishes. New requests continue to appear. |
| **Export** | Opens the iOS share sheet for `network-logs.json`, a snapshot of the entire current history, including pending entries and entries hidden by the active filter. |

The JSON export is an array of entries with IDs, ISO 8601 timestamps, request and response URLs, headers and bodies, HTTP statuses, durations, and failure details when available. Each captured body stores its format and raw text, along with a byte count when available. A JSON body is stored as a string inside the export. The inspector stages export and payload files in a temporary directory and attempts to remove them when the share sheet closes. Copies saved or shared elsewhere remain at their destination.

## Limitations

- **Capture scope.** The monitor observes `DataRequest` instances from Alamofire sessions that register it. Standalone `URLSession` traffic, `DownloadRequest`, and `DataStreamRequest` are outside that scope. Upload entries can include metadata and responses, but request body capture is limited to the data Alamofire exposes through the `URLRequest`.
- **Retention.** The 200-entry limit is fixed and shared across monitored sessions. The oldest entries are evicted as new ones arrive, including pending entries. History lasts for the app process, with JSON export available when you need a snapshot.
- **Payload fidelity.** The inspector handles JSON, UTF-8 text, HTML, and URL-encoded forms as text. A binary body is represented by a placeholder with its byte count when available. A streamed request body is represented by a placeholder. The logger retains complete captured text bodies without a per-body size cap, so large responses can increase memory use and slow formatting, search, or export.
- **HTTP status and errors.** The filters reflect HTTP status or the absence of an HTTP response. A `2xx` response can appear under **Success** even if your app later reports a decoding or validation error. Durations describe the available task interval or elapsed time, with one entry per request ID.
- **Sensitive values.** URLs, query strings, headers, and captured text bodies can include credentials or personal data. Values are preserved in the inspector and exports, and printed when console logging is on. Use controlled debug builds and review logs before sharing them.
- **Presentation.** The inspector uses a light appearance. The host app supplies the entry point and controls where the inspector is available. The shared history is exposed through the inspector and its export UI.

## Tests

Run the `NetworkLogKit` scheme's tests in Xcode with an iOS simulator selected. The integration tests use a local `URLProtocol` fixture to verify shared history and pending updates, and to exercise request and response decoding with binary inputs, fallback, and the original export format.
