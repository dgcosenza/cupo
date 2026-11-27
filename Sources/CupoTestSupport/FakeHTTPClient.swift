import Foundation
import CupoCore

/// `HTTPClient` that answers from registered routes and records every request.
///
/// Routes are tried in registration order. The first whose fragment occurs in the request URL, and whose
/// method matches when one was given, answers. A request that no route matches fails with a network error.
/// Invariant: `routes` and `received` are accessed only under `lock`; handlers run outside it and may send requests.
public final class FakeHTTPClient: HTTPClient, @unchecked Sendable {
    /// Builds the response for one request. A handler may throw to simulate a failure.
    public typealias Handler = @Sendable (HTTPRequest) throws -> HTTPResponse

    private struct Route {
        let method: String?
        let fragment: String
        let respond: Handler

        func matches(_ request: HTTPRequest) -> Bool {
            guard request.url.absoluteString.contains(fragment) else { return false }
            guard let method else { return true }
            return method.uppercased() == request.method.uppercased()
        }
    }

    private let lock = NSLock()
    private var routes: [Route] = []
    private var received: [HTTPRequest] = []

    /// Creates a client with no routes.
    public init() {}

    /// Registers a route whose handler builds the response from the request.
    public func on(_ method: String? = nil, urlContaining fragment: String, respond: @escaping Handler) {
        lock.withLock {
            routes.append(Route(method: method, fragment: fragment, respond: respond))
        }
    }

    /// Registers a route that always answers with `status`, `json` and `headers`. Header names are lower-cased.
    public func on(
        _ method: String? = nil,
        urlContaining fragment: String,
        status: Int,
        json: String,
        headers: [String: String] = [:]
    ) {
        let lowercased = headers.reduce(into: [String: String]()) { $0[$1.key.lowercased()] = $1.value }
        let response = HTTPResponse(status: status, headers: lowercased, body: Data(json.utf8))
        on(method, urlContaining: fragment) { _ in response }
    }

    /// Every request received so far, in order, including requests that no route matched.
    public var requests: [HTTPRequest] {
        lock.withLock { received }
    }

    /// Records the request, then answers with the first matching route. Throws `ProviderError.network` when none matches.
    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let route: Route? = lock.withLock {
            received.append(request)
            return routes.first { $0.matches(request) }
        }
        guard let route else {
            throw ProviderError.network("No fake route for this request.")
        }
        return try route.respond(request)
    }
}
