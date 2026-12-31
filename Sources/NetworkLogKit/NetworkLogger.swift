import Alamofire
import Combine
import Foundation

/// Captures the requests of each Alamofire session that installs this monitor.
public final class NetworkLogger: EventMonitor, @unchecked Sendable {
    public typealias PayloadDecoder = @Sendable (NetworkLogPayloadContext) async throws -> NetworkLogDecodedPayload?

    public static let shared = NetworkLogger()
    public let queue = DispatchQueue(label: "NetworkLogKit.eventMonitor", qos: .utility)
    @MainActor static let store = NetworkLogStore()

    /// Overrides the inspector subtitle. Empty or whitespace-only values use the default subtitle.
    @MainActor public var additionalInfo: String {
        get { Self.store.additionalInfo }
        set { Self.store.additionalInfo = newValue }
    }

    /// Prints completed requests to the console when enabled. Defaults to `false`.
    public var logsToConsole: Bool {
        get { settingsLock.withLock { isConsoleLoggingEnabled } }
        set { settingsLock.withLock { isConsoleLoggingEnabled = newValue } }
    }

    /// Set before sending requests to retain body bytes for decoding in the inspector.
    /// Defaults to `nil`. Return `nil` or throw to display the original capture.
    public var payloadDecoder: PayloadDecoder? {
        get { settingsLock.withLock { configuredPayloadDecoder } }
        set { settingsLock.withLock { configuredPayloadDecoder = newValue } }
    }

    private let settingsLock = NSLock()
    private var isConsoleLoggingEnabled = false
    private var configuredPayloadDecoder: PayloadDecoder?

    private init() {}

    private struct Start {
        let date = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
    }

    // Alamofire calls both monitor methods on queue, including when sessions share the monitor.
    private var starts: [UUID: Start] = [:]

    public func request(_ request: Request, didCreateURLRequest urlRequest: URLRequest) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard request is DataRequest, starts[request.id] == nil else { return }
        let start = Start()
        starts[request.id] = start
        let entry = NetworkLogEntry(
            id: request.id, date: start.date, request: urlRequest,
            decodingRequest: payloadDecoder == nil ? nil : urlRequest
        )
        DispatchQueue.main.async { Self.store.insert(entry) }
    }

    public func requestDidFinish(_ request: Request) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let request = request as? DataRequest else { return }
        let start = starts.removeValue(forKey: request.id)
        let seconds = request.metrics?.taskInterval.duration
            ?? start.map { ProcessInfo.processInfo.systemUptime - $0.uptime }
        let retainsDecodingInputs = payloadDecoder != nil
        let entry = NetworkLogEntry(
            id: request.id,
            date: start?.date ?? Date(),
            request: request.firstRequest,
            response: request.response,
            data: request.data,
            duration: seconds.map { $0 * 1_000 },
            failure: request.response == nil ? NetworkLogEntry.Failure(error: request.error) : nil,
            decodingRequest: retainsDecodingInputs ? request.lastRequest : nil,
            retainsResponseForDecoding: retainsDecodingInputs
        )

        DispatchQueue.main.async {
            Self.store.complete(entry, replacingPending: start != nil)
        }
        if logsToConsole {
            print(entry)
        }
    }

    func decodePayload(_ context: NetworkLogPayloadContext) async -> NetworkLogPayload? {
        guard !Task.isCancelled, let payloadDecoder,
              let decoded = try? await payloadDecoder(context), !Task.isCancelled,
              let payload = NetworkLogPayload(decoded.data, contentType: decoded.contentType), payload.isShareable
        else { return nil }
        return payload
    }
}

@MainActor
final class NetworkLogStore: ObservableObject {
    @Published private(set) var entries: [NetworkLogEntry] = []
    @Published var additionalInfo = ""
    private let limit = 200

    func insert(_ entry: NetworkLogEntry) {
        entries.insert(entry, at: 0)
        if entries.count > limit {
            entries.removeLast(entries.count - limit)
        }
    }

    func complete(_ entry: NetworkLogEntry, replacingPending: Bool) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else if !replacingPending {
            insert(entry)
        }
    }

    func clear() {
        entries.removeAll()
    }

    func export() throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try NetworkLogExport.file(named: "network-logs.json", data: encoder.encode(entries))
    }
}

enum NetworkLogExport {
    static func file(named name: String, data: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(name)
        do {
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}

struct NetworkLogEntry: Identifiable, Encodable, CustomStringConvertible {
    struct Failure: Encodable {
        let title: String
        let message: String

        init(error: AFError?) {
            switch (error?.underlyingError as? Foundation.URLError)?.code {
            case .timedOut:
                title = "URLError.timedOut"
                message = "The request timed out before receiving a response."
            case .notConnectedToInternet:
                title = "URLError.notConnectedToInternet"
                message = "The device is offline."
            case .cannotConnectToHost, .cannotFindHost:
                title = "Connection failed"
                message = "The server could not be reached."
            case .cancelled:
                title = "Request cancelled"
                message = "The request ended before receiving a response."
            default:
                if error?.isExplicitlyCancelledError == true {
                    title = "Request cancelled"
                    message = "The request ended before receiving a response."
                } else {
                    title = "Network failure"
                    message = "The request ended before receiving an HTTP response."
                }
            }
        }
    }

    let id: UUID
    let date: Date
    let url: URL?
    let method: String?
    let requestHeaders: [String: String]
    let requestBody: NetworkLogPayload?
    let responseURL: URL?
    let responseHeaders: [String: String]
    let responseBody: NetworkLogPayload?
    let responseTimeMilliseconds: Double?
    let statusCode: Int?
    let failure: Failure?
    let requestDecodingContext: NetworkLogPayloadContext?
    let responseDecodingContext: NetworkLogPayloadContext?

    private enum CodingKeys: String, CodingKey {
        case id, date, url, method, requestHeaders, requestBody, responseURL, responseHeaders
        case responseBody, responseTimeMilliseconds, statusCode, failure
    }

    init(
        id: UUID, date: Date, request: URLRequest?,
        response: HTTPURLResponse? = nil, data: Data? = nil,
        duration: Double? = nil, failure: Failure? = nil,
        decodingRequest: URLRequest? = nil, retainsResponseForDecoding: Bool = false
    ) {
        self.id = id
        self.date = date
        url = request?.url
        method = request?.httpMethod
        requestHeaders = request?.allHTTPHeaderFields ?? [:]
        requestBody = NetworkLogPayload(
            request?.httpBody,
            contentType: request?.value(forHTTPHeaderField: "Content-Type"),
            streamed: request?.httpBodyStream != nil
        )
        responseURL = response?.url
        responseHeaders = response?.headers.dictionary ?? [:]
        responseBody = NetworkLogPayload(data, contentType: response?.value(forHTTPHeaderField: "Content-Type"))
        responseTimeMilliseconds = duration
        statusCode = response?.statusCode
        self.failure = failure

        requestDecodingContext = decodingRequest.flatMap { request in
            NetworkLogPayloadContext(
                requestID: id, direction: .request, data: request.httpBody,
                url: request.url, method: request.httpMethod, headers: request.allHTTPHeaderFields ?? [:],
                contentType: request.value(forHTTPHeaderField: "Content-Type")
            )
        }
        responseDecodingContext = retainsResponseForDecoding ? NetworkLogPayloadContext(
            requestID: id, direction: .response, data: data,
            url: responseURL ?? url, method: decodingRequest?.httpMethod ?? method, headers: responseHeaders,
            contentType: response?.value(forHTTPHeaderField: "Content-Type"), statusCode: statusCode
        ) : nil
    }

    func decodingContext(for direction: NetworkLogDirection) -> NetworkLogPayloadContext? {
        switch direction {
        case .request: requestDecodingContext
        case .response: responseDecodingContext
        }
    }

    var endpoint: String {
        guard let url else { return "Unknown URL" }
        return url.path.isEmpty ? "/" : url.path
    }

    var statusText: String {
        if let statusCode { return String(statusCode) }
        return failure == nil ? "Pending" : "Failed"
    }

    var statusReason: String? {
        guard let statusCode else { return nil }
        if statusCode == 200 { return "OK" }
        return HTTPURLResponse.localizedString(forStatusCode: statusCode).capitalized
    }

    var timeText: String {
        responseTimeMilliseconds.map { String(format: "%.0f ms", $0) } ?? "—"
    }

    var description: String {
        """
        ┌─ Network Request ──────────────────────────────
        │ Method: \(method ?? "—")
        │ URL: \(url?.absoluteString ?? "—")
        │ HTTP Status: \(statusText)
        │ Response Time: \(responseTimeMilliseconds.map { String(format: "%.2f ms", $0) } ?? "—")
        ├─ Request Headers
        \(Self.indent(NetworkLogPayload.headers(requestHeaders)?.pretty ?? "—"))
        ├─ Request Body
        \(Self.indent(requestBody?.pretty ?? "—"))
        ├─ Response Headers
        \(Self.indent(NetworkLogPayload.headers(responseHeaders)?.pretty ?? "—"))
        ├─ Response Body
        \(Self.indent(responseBody?.pretty ?? "—"))
        └────────────────────────────────────────────────
        """
    }

    private static func indent(_ text: String) -> String {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { "│   \($0)" }
            .joined(separator: "\n")
    }
}
