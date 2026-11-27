import Foundation
import Testing
@testable import CupoCore

/// A request as the stub protocol received it, as plain values.
private struct SeenRequest: Sendable {
    let method: String?
    let path: String
    let headers: [String: String]
    let body: Data?
    let timeout: TimeInterval
}

private enum StubReply: Sendable {
    case respond(status: Int, headers: [String: String], body: Data)
    case fail(URLError.Code)
    /// Never answers, so the request stays in flight until it is cancelled.
    case hang
    /// Answers 200 at once and then sends `chunks` single bytes, one every `interval` seconds, like a slow proxy.
    case trickle(chunks: Int, interval: TimeInterval)
}

private struct ConditionNeverHeld: Error {}

/// Routes `stub-<id>.test` hosts to per-test handlers, so tests that run in parallel never share a route.
private final class StubRegistry: @unchecked Sendable {
    static let shared = StubRegistry()

    private let lock = NSLock()
    private var handlers: [String: @Sendable (SeenRequest) -> StubReply] = [:]
    private var seen: [String: [SeenRequest]] = [:]

    func register(host: String, _ handler: @escaping @Sendable (SeenRequest) -> StubReply) {
        lock.lock()
        defer { lock.unlock() }
        handlers[host] = handler
    }

    func requests(for host: String) -> [SeenRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seen[host] ?? []
    }

    /// Records the request, then asks the host’s handler. The handler runs outside the lock.
    func reply(to request: SeenRequest, host: String) -> StubReply? {
        lock.lock()
        seen[host, default: []].append(request)
        let handler = handlers[host]
        lock.unlock()
        return handler?(request)
    }
}

/// Answers requests to `stub-*` hosts from `StubRegistry` and never touches the network.
private final class StubURLProtocol: URLProtocol {
    private let stateLock = NSLock()
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasPrefix("stub-") ?? false
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {
        stateLock.lock()
        stopped = true
        stateLock.unlock()
    }

    private var isStopped: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopped
    }

    /// Sends one byte after each interval until `remaining` bytes have gone out, stopping early when URLSession cancels the load.
    private func sendChunk(remaining: Int, every interval: TimeInterval) {
        DispatchQueue.global().asyncAfter(deadline: .now() + interval) { [self] in
            if isStopped {
                return
            }
            guard remaining > 0 else {
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            client?.urlProtocol(self, didLoad: Data("x".utf8))
            sendChunk(remaining: remaining - 1, every: interval)
        }
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let seen = SeenRequest(
            method: request.httpMethod,
            path: url.path,
            headers: request.allHTTPHeaderFields ?? [:],
            body: Self.body(of: request),
            timeout: request.timeoutInterval
        )
        guard let reply = StubRegistry.shared.reply(to: seen, host: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch reply {
        case .fail(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .hang:
            // Leaves the request in flight until URLSession cancels it through stopLoading.
            return
        case .trickle(let chunks, let interval):
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:]) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            sendChunk(remaining: chunks, every: interval)
        case .respond(let status, let headers, let body):
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            // Cacheable, so a client that kept a cache would reuse the response and the cache test would see it.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// The request body. URLSession hands a body to a protocol as a stream, so `httpBody` is often nil.
    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return nil
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

@Suite struct LiveHTTPClientTests {
    private func makeHost() -> String {
        "stub-\(UUID().uuidString.lowercased()).test"
    }

    private func makeClient() -> LiveHTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return LiveHTTPClient(configuration: configuration)
    }

    /// Polls `condition` every 10 ms for up to two seconds and throws when it never holds.
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ConditionNeverHeld()
    }

    /// Sends a request to a host with `reply` and asserts that it fails with `message`, without the host in it.
    private func expectTransportFailure(_ code: URLError.Code, message: String) async {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in .fail(code) }
        do {
            _ = try await makeClient().send(HTTPRequest(url: URL(string: "https://\(host)/usage")!))
            Issue.record("send returned normally for \(code)")
        } catch let error as ProviderError {
            #expect(error == .network(message))
            #expect(!error.message.contains(host))
        } catch {
            Issue.record("Unexpected error for \(code): \(error)")
        }
    }

    @Test func statusAndBodyPassThroughForEveryCode() async throws {
        let client = makeClient()
        for status in [200, 401, 403, 429, 500] {
            let host = makeHost()
            let json = "{\"status\":\(status)}"
            StubRegistry.shared.register(host: host) { _ in
                .respond(status: status, headers: [:], body: Data(json.utf8))
            }
            let response = try await client.send(HTTPRequest(url: URL(string: "https://\(host)/usage")!))
            #expect(response.status == status)
            #expect(response.body == Data(json.utf8))
        }
    }

    @Test func headerNamesAreLowerCasedAndRetryAfterIsParsed() async throws {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in
            .respond(status: 429, headers: ["Retry-After": "30", "X-Request-ID": "req-1", "Content-Type": "application/json"], body: Data())
        }
        let response = try await makeClient().send(HTTPRequest(url: URL(string: "https://\(host)/usage")!))
        #expect(response.headers["retry-after"] == "30")
        #expect(response.headers["x-request-id"] == "req-1")
        #expect(response.headers["content-type"] == "application/json")
        #expect(response.retryAfter == 30)
        #expect(response.headers.keys.allSatisfy { $0 == $0.lowercased() })
    }

    @Test func redirectIsReturnedAsIsAndNotFollowed() async throws {
        let host = makeHost()
        let location = "https://\(host)/elsewhere"
        StubRegistry.shared.register(host: host) { request in
            if request.path == "/start" {
                return .respond(status: 302, headers: ["Location": location], body: Data())
            }
            return .respond(status: 200, headers: [:], body: Data("followed".utf8))
        }
        let response = try await makeClient().send(HTTPRequest(url: URL(string: "https://\(host)/start")!))
        #expect(response.status == 302)
        #expect(response.headers["location"] == location)
        #expect(StubRegistry.shared.requests(for: host).map(\.path) == ["/start"])
    }

    /// A 302 to another host is still returned as is: the refusal is in the session delegate, so it applies across hosts and
    /// the bearer token is never replayed to the second one.
    @Test func aCrossHostRedirectIsReturnedAndNeverReceivesTheAuthorizationHeader() async throws {
        let first = makeHost()
        let second = makeHost()
        let location = "https://\(second)/elsewhere"
        StubRegistry.shared.register(host: first) { _ in
            .respond(status: 302, headers: ["Location": location], body: Data())
        }
        StubRegistry.shared.register(host: second) { _ in
            .respond(status: 200, headers: [:], body: Data("followed".utf8))
        }
        let response = try await makeClient().send(HTTPRequest(
            url: URL(string: "https://\(first)/start")!,
            headers: ["Authorization": "Bearer test-token"]
        ))
        #expect(response.status == 302)
        #expect(response.headers["location"] == location)
        let firstRequests = StubRegistry.shared.requests(for: first)
        #expect(firstRequests.count == 1)
        #expect(firstRequests.first?.headers["Authorization"] == "Bearer test-token")
        let secondRequests = StubRegistry.shared.requests(for: second)
        #expect(secondRequests.isEmpty)
        #expect(secondRequests.allSatisfy { $0.headers["Authorization"] == nil })
    }

    /// A non-HTTPS address is refused before a request is made, and the refusal names neither the host nor the scheme.
    @Test func nonHTTPSAddressesAreRefusedWithoutNamingTheAddress() async throws {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in .respond(status: 200, headers: [:], body: Data()) }
        let addresses = [
            URL(string: "http://\(host)/usage")!,
            URL(string: "ftp://\(host)/usage")!,
            URL(fileURLWithPath: "/tmp/usage"),
        ]
        for address in addresses {
            let error = await thrownProviderError {
                try await makeClient().send(HTTPRequest(url: address, headers: ["Authorization": "Bearer test-token"]))
            }
            #expect(error == .invalidResponse("Cupo only sends requests to HTTPS addresses."))
            #expect(error?.message.contains(host) == false)
            #expect(error?.message.contains("http") == false)
        }
        #expect(StubRegistry.shared.requests(for: host).isEmpty)
    }

    @Test func offlineFailuresMapToTheOfflineSentence() async {
        await expectTransportFailure(.notConnectedToInternet, message: "You appear to be offline.")
        await expectTransportFailure(.dataNotAllowed, message: "You appear to be offline.")
    }

    @Test func timeoutsMapToTheTimeoutSentence() async {
        await expectTransportFailure(.timedOut, message: "The request timed out.")
    }

    @Test func otherTransportFailuresMapToTheConnectionSentence() async {
        await expectTransportFailure(.cannotFindHost, message: "The connection failed.")
        await expectTransportFailure(.networkConnectionLost, message: "The connection failed.")
        await expectTransportFailure(.cancelled, message: "The connection failed.")
    }

    @Test func cancellingTheCallerIsNotReportedAsANetworkFailure() async throws {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in .hang }
        let client = makeClient()
        let request = HTTPRequest(url: URL(string: "https://\(host)/usage")!)
        let task = Task { try await client.send(request) }
        try await waitUntil { !StubRegistry.shared.requests(for: host).isEmpty }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("a cancelled request returned a response")
        } catch is CancellationError {
            // Expected: cancelling is the caller’s choice, so it is not a transport failure.
        } catch {
            Issue.record("Expected CancellationError, got \(error)")
        }
    }

    @Test func methodHeadersBodyAndTimeoutReachTheWire() async throws {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in .respond(status: 200, headers: [:], body: Data()) }
        let body = Data("{\"ping\":1}".utf8)
        _ = try await makeClient().send(HTTPRequest(
            method: "POST",
            url: URL(string: "https://\(host)/v1/check")!,
            headers: ["Authorization": "Bearer test-token", "User-Agent": "Cupo/1.0 (test)"],
            body: body,
            timeout: 7
        ))
        let seen = StubRegistry.shared.requests(for: host)
        #expect(seen.count == 1)
        #expect(seen.first?.method == "POST")
        #expect(seen.first?.path == "/v1/check")
        #expect(seen.first?.headers["Authorization"] == "Bearer test-token")
        #expect(seen.first?.headers["User-Agent"] == "Cupo/1.0 (test)")
        #expect(seen.first?.body == body)
        #expect(seen.first?.timeout == 7)
    }

    /// A smoke check through the stub. The stub bypasses URLSession’s cookie layer, so `theSessionHasNoCookieStorageAndNoCache` is the real check.
    @Test func cookiesAreNeitherStoredNorSentBack() async throws {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in
            let count = StubRegistry.shared.requests(for: host).count
            if count == 1 {
                return .respond(status: 200, headers: ["Set-Cookie": "session=test-cookie; Path=/"], body: Data())
            }
            return .respond(status: 200, headers: [:], body: Data())
        }
        let client = makeClient()
        _ = try await client.send(HTTPRequest(url: URL(string: "https://\(host)/one")!))
        _ = try await client.send(HTTPRequest(url: URL(string: "https://\(host)/two")!))
        let seen = StubRegistry.shared.requests(for: host)
        #expect(seen.count == 2)
        #expect(seen.last?.headers["Cookie"] == nil)
    }

    /// A smoke check through the stub. The stub bypasses URLSession’s cache layer, so `theSessionHasNoCookieStorageAndNoCache` is the real check.
    @Test func responsesAreNeverServedFromACache() async throws {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in
            .respond(
                status: 200,
                headers: ["Cache-Control": "max-age=600", "Last-Modified": "Mon, 12 Oct 2026 00:00:00 GMT"],
                body: Data("fresh".utf8)
            )
        }
        let client = makeClient()
        _ = try await client.send(HTTPRequest(url: URL(string: "https://\(host)/usage")!))
        _ = try await client.send(HTTPRequest(url: URL(string: "https://\(host)/usage")!))
        #expect(StubRegistry.shared.requests(for: host).count == 2)
    }

    /// The stub protocol bypasses URLSession’s cookie and cache layers, so the cookie and cache guarantees are
    /// checked on the configuration the session actually runs with.
    @Test func theSessionHasNoCookieStorageAndNoCache() {
        let configuration = makeClient().session.urlSession.configuration
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.httpShouldSetCookies == false)
        #expect(configuration.urlCache == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func theCallersConfigurationObjectIsNotModified() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        _ = LiveHTTPClient(configuration: configuration)
        #expect(configuration.httpShouldSetCookies)
        #expect(configuration.httpCookieStorage != nil)
    }

    /// A client whose configuration has the given whole-request limit and whose body limit is `maximumBodyBytes`.
    private func makeLimitedClient(resourceTimeout: TimeInterval, maximumBodyBytes: Int = LiveHTTPClient.maximumBodyBytes) -> LiveHTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.timeoutIntervalForResource = resourceTimeout
        return LiveHTTPClient(configuration: configuration, maximumBodyBytes: maximumBodyBytes)
    }

    /// The session has a whole-request limit of one minute, where the system default is seven days (F3, F8).
    @Test func theSessionLimitsAWholeRequestToOneMinute() {
        #expect(makeClient().session.urlSession.configuration.timeoutIntervalForResource == 60)
    }

    @Test func aShorterWholeRequestLimitOfTheCallerIsKept() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 5
        let limit = LiveHTTPClient(configuration: configuration).session.urlSession.configuration.timeoutIntervalForResource
        #expect(limit == 5)
    }

    @Test func aResponseThatTricklesPastTheWholeRequestLimitTimesOut() async throws {
        // Six seconds of single bytes against a one-second limit: the idle timeout alone would never fire, so the timeout
        // error itself shows that the whole-request limit ended the request. No elapsed time is asserted, because a loaded
        // machine would stretch it; if the limit did not work, the trickle would finish and the request would succeed.
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in .trickle(chunks: 60, interval: 0.1) }
        let client = makeLimitedClient(resourceTimeout: 1)

        let error = await thrownProviderError {
            try await client.send(HTTPRequest(url: URL(string: "https://\(host)/usage")!, timeout: 20))
        }

        #expect(error == .network("The request timed out."))
    }

    @Test func aBodyLargerThanTheLimitIsRefusedWithoutItsContents() async throws {
        let host = makeHost()
        StubRegistry.shared.register(host: host) { _ in
            .respond(status: 200, headers: [:], body: Data(repeating: 0x41, count: 4_096))
        }
        let client = makeLimitedClient(resourceTimeout: 60, maximumBodyBytes: 1_024)

        let error = await thrownProviderError {
            try await client.send(HTTPRequest(url: URL(string: "https://\(host)/usage")!))
        }

        #expect(error == .invalidResponse("The server sent more data than Cupo accepts."))
        #expect(error?.message.contains(host) == false)
    }

    @Test func aBodyExactlyAtTheLimitIsKept() async throws {
        let host = makeHost()
        let body = Data(repeating: 0x42, count: 1_024)
        StubRegistry.shared.register(host: host) { _ in .respond(status: 200, headers: [:], body: body) }
        let client = makeLimitedClient(resourceTimeout: 60, maximumBodyBytes: 1_024)

        let response = try await client.send(HTTPRequest(url: URL(string: "https://\(host)/usage")!))

        #expect(response.body == body)
    }

    /// The provider error `operation` throws, or `nil` when it returns normally or throws something else.
    private func thrownProviderError<T>(_ operation: () async throws -> T) async -> ProviderError? {
        do {
            _ = try await operation()
            return nil
        } catch let error as ProviderError {
            return error
        } catch {
            return nil
        }
    }
}
