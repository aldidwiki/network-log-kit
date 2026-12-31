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
        try await waitForCompletedEntries(in: store)

        let entries = store.entries
        XCTAssertEqual(Set(entries.map(\.endpoint)), Set(["/first", "/second"]))
        XCTAssertEqual(Set(entries.map(\.id)), pendingIDs)
        let successful = try XCTUnwrap(entries.first { $0.statusCode == 200 })
        XCTAssertEqual(successful.requestHeaders["Authorization"], "Bearer test-token")
        XCTAssertEqual(successful.responseBody?.raw, #"{"result":"fixture"}"#)
        XCTAssertNotNil(successful.responseTimeMilliseconds)
        XCTAssertTrue(entries.contains { $0.statusCode == 422 })
    }

    @MainActor
    private func waitForCompletedEntries(in store: NetworkLogStore) async throws {
        for _ in 0..<100 {
            if store.entries.count == 2, store.entries.allSatisfy({ $0.statusCode != nil }) {
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Both events should complete in the shared log store")
    }

    private func makeSession() -> Session {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureProtocol.self]
        return Session(configuration: configuration, eventMonitors: [NetworkLogger.shared])
    }
}

private final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "network-log-kit.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: url.path == "/first" ? 200 : 422,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
              )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"result":"fixture"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
