import Foundation

public enum NetworkLogDirection: Hashable, Sendable {
    case request
    case response

    var title: String {
        switch self {
        case .request: "Request Body"
        case .response: "Response Body"
        }
    }

    func payload(in entry: NetworkLogEntry) -> NetworkLogPayload? {
        switch self {
        case .request: entry.requestBody
        case .response: entry.responseBody
        }
    }
}

/// The captured bytes and metadata passed to the host app's decoder.
public struct NetworkLogPayloadContext: Equatable, Sendable {
    public let requestID: UUID
    public let direction: NetworkLogDirection
    public let data: Data
    public let url: URL?
    public let method: String?
    public let headers: [String: String]
    public let contentType: String?
    /// The HTTP status for a response, when available.
    public let statusCode: Int?

    init?(
        requestID: UUID, direction: NetworkLogDirection, data: Data?, url: URL?, method: String?,
        headers: [String: String], contentType: String?, statusCode: Int? = nil
    ) {
        guard let data, !data.isEmpty else { return nil }
        self.requestID = requestID
        self.direction = direction
        self.data = data
        self.url = url
        self.method = method
        self.headers = headers
        self.contentType = contentType
        self.statusCode = statusCode
    }
}

/// Text or JSON returned by the host app for display in the inspector.
public struct NetworkLogDecodedPayload: Sendable {
    public let data: Data
    public let contentType: String?

    public init(data: Data, contentType: String? = nil) {
        self.data = data
        self.contentType = contentType
    }
}
