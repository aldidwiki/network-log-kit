import Alamofire
import Combine
import Foundation
import XCTest
@testable import NetworkLogKit

final class NetworkLoggerTests: XCTestCase {
    @MainActor
    func testSingletonCollectsRequestsFromTwoSessionsWithoutAnInspector() async throws {
        let store = NetworkLogger.store
        store.clear()
        defer { store.clear() }

        var pendingIDs = Set<UUID>()
        let observation = store.$entries.sink { entries in
            let pending = entries.filter { $0.statusText == "Pending" }
            pendingIDs.formUnion(pending.map(\.id))
        }
        defer { observation.cancel() }

        let firstSession = makeSession()
        let secondSession = makeSession()
        let first = await firstSession.request(
            "https://network-log-kit.test/first",
            headers: ["Authorization": "Bearer test-token"]
        ).validate().serializingData().response
        let second = await secondSession.request(
            "https://network-log-kit.test/second"
        ).validate().serializingData().response

        XCTAssertNil(first.error)
        XCTAssertEqual(second.error?.responseCode, 422)
        try await waitForCompletedEntries(2, in: store)

        let entries = store.entries
        XCTAssertEqual(Set(entries.map(\.endpoint)), Set(["/first", "/second"]))
        XCTAssertEqual(Set(entries.map(\.id)), pendingIDs)
        let successful = try XCTUnwrap(entries.first { $0.statusCode == 200 })
        XCTAssertEqual(successful.requestHeaders["Authorization"], "Bearer test-token")
        XCTAssertEqual(successful.responseBody?.raw, #"{"result":"fixture"}"#)
        XCTAssertNotNil(successful.responseTimeMilliseconds)
        XCTAssertNil(successful.decodingContext(for: .response))
        XCTAssertTrue(entries.contains { $0.statusCode == 422 })
    }

    @MainActor
    func testPayloadDecoderUsesAdaptedRequestAndBinaryResponseWithoutChangingExport() async throws {
        let logger = NetworkLogger.shared
        let store = NetworkLogger.store
        store.clear()
        defer {
            logger.payloadDecoder = nil
            store.clear()
        }

        let decodedRequest = #"{"decoded":"request"}"#
        let decodedResponse = #"{"decoded":"response"}"#
        logger.payloadDecoder = { context in
            let text = context.direction == .request ? decodedRequest : decodedResponse
            return NetworkLogDecodedPayload(data: Data(text.utf8), contentType: "application/json")
        }

        let adapter = Adapter { request, _, completion in
            var adaptedRequest = request
            adaptedRequest.httpBody = FixtureProtocol.encryptedRequest
            adaptedRequest.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            completion(.success(adaptedRequest))
        }
        let session = makeSession(interceptor: Interceptor(adapters: [adapter]))
        var request = URLRequest(url: URL(string: "https://network-log-kit.test/encrypted")!)
        request.httpMethod = "POST"
        request.httpBody = Data(#"{"original":"request"}"#.utf8)
        let response = await session.request(request).serializingData().response
        XCTAssertEqual(response.value, FixtureProtocol.encryptedResponse)
        try await waitForCompletedEntries(1, in: store)

        let entry = try XCTUnwrap(store.entries.first)
        let requestContext = try XCTUnwrap(entry.decodingContext(for: .request))
        let responseContext = try XCTUnwrap(entry.decodingContext(for: .response))
        XCTAssertEqual(requestContext.requestID, entry.id)
        XCTAssertEqual(responseContext.requestID, entry.id)
        XCTAssertEqual(requestContext.data, FixtureProtocol.encryptedRequest)
        XCTAssertEqual(requestContext.contentType, "application/octet-stream")
        XCTAssertEqual(requestContext.method, "POST")
        XCTAssertEqual(responseContext.data, FixtureProtocol.encryptedResponse)
        XCTAssertEqual(responseContext.contentType, "application/octet-stream")
        XCTAssertEqual(responseContext.statusCode, 200)
        XCTAssertEqual(responseContext.url, request.url)

        let requestPreview = await logger.decodePayload(requestContext)
        let responsePreview = await logger.decodePayload(responseContext)
        XCTAssertEqual(requestPreview?.raw, decodedRequest)
        XCTAssertEqual(responsePreview?.raw, decodedResponse)
        XCTAssertEqual(responsePreview?.format, .json)

        let export = try JSONEncoder().encode(entry)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: export) as? [String: Any])
        XCTAssertEqual((object["requestBody"] as? [String: Any])?["raw"] as? String, #"{"original":"request"}"#)
        XCTAssertEqual((object["responseBody"] as? [String: Any])?["raw"] as? String, "Binary payload")
        XCTAssertNil(object["requestDecodingContext"])
        XCTAssertNil(object["responseDecodingContext"])

        logger.payloadDecoder = { context in
            if context.direction == .request { throw URLError(.cannotDecodeRawData) }
            return nil
        }
        let failedPreview = await logger.decodePayload(requestContext)
        let skippedPreview = await logger.decodePayload(responseContext)
        XCTAssertNil(failedPreview)
        XCTAssertNil(skippedPreview)
        logger.payloadDecoder = nil
        let disabledPreview = await logger.decodePayload(requestContext)
        XCTAssertNil(disabledPreview)
    }

    @MainActor
    private func waitForCompletedEntries(_ count: Int, in store: NetworkLogStore) async throws {
        for _ in 0..<100 {
            if store.entries.count == count, store.entries.allSatisfy({ $0.statusCode != nil }) {
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Expected \(count) completed entries in the shared log store")
    }

    private func makeSession(interceptor: (any RequestInterceptor)? = nil) -> Session {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureProtocol.self]
        return Session(configuration: configuration, interceptor: interceptor, eventMonitors: [NetworkLogger.shared])
    }
}

private final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    static let encryptedRequest = Data([0xFF, 0xFE, 0x80])
    static let encryptedResponse = Data([0xFF, 0x80, 0x81, 0x82])

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "network-log-kit.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let isEncrypted = url.path == "/encrypted"
        let contentType = isEncrypted ? "application/octet-stream" : "application/json"
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: url.path == "/second" ? 422 : 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": contentType]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let data = isEncrypted ? Self.encryptedResponse : Data(#"{"result":"fixture"}"#.utf8)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
