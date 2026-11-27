import Foundation

/// `HTTPClient` backed by `URLSession`. Keeps no cookies and no cache, never follows a redirect, and bounds
/// both how long a request may take and how large a response may be.
public struct LiveHTTPClient: HTTPClient {
    /// The longest a whole request may take. The request timeout alone is an idle limit, which a slow trickle never trips.
    static let maximumDuration: TimeInterval = 60
    /// The largest response body kept. Usage endpoints send a few kilobytes; this matches the process output limit.
    static let maximumBodyBytes = 8 * 1024 * 1024

    /// Internal so the tests can read the configuration the session really runs with.
    let session: SessionOwner
    private let maximumBodyBytes: Int

    /// - Parameter configuration: Copied before use, so the caller’s object is never changed.
    public init(configuration: URLSessionConfiguration = .ephemeral) {
        self.init(configuration: configuration, maximumBodyBytes: Self.maximumBodyBytes)
    }

    /// Lets the tests lower the body limit so that the limit can be reached with a small response.
    init(configuration: URLSessionConfiguration, maximumBodyBytes: Int) {
        session = SessionOwner(configuration: configuration)
        self.maximumBodyBytes = maximumBodyBytes
    }

    /// Returns the response for any HTTP status, including 3xx. Throws `ProviderError.network` for transport failures,
    /// `ProviderError.invalidResponse` for a non-HTTPS address or a body over the size limit and `CancellationError`
    /// when the caller was cancelled. The address is never part of an error.
    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard request.url.scheme?.lowercased() == "https" else {
            throw ProviderError.invalidResponse(NetworkMessages.notHTTPS)
        }
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.timeoutInterval = request.timeout
        urlRequest.httpBody = request.body
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        do {
            let (bytes, response) = try await session.urlSession.bytes(for: urlRequest)
            guard let http = response as? HTTPURLResponse else {
                bytes.task.cancel()
                throw ProviderError.invalidResponse(NetworkMessages.notHTTP)
            }
            let body = try await collect(bytes)
            return HTTPResponse(status: http.statusCode, headers: Self.lowercasedHeaders(http), body: body)
        } catch let error as ProviderError {
            throw error
        } catch {
            // A caller that cancelled is not a transport failure, so it must not be recorded as one.
            if Task.isCancelled {
                throw CancellationError()
            }
            throw Self.transportError(for: error)
        }
    }

    /// Reads the body byte by byte and stops, cancelling the transfer, as soon as it exceeds the limit.
    private func collect(_ bytes: URLSession.AsyncBytes) async throws -> Data {
        var body = Data()
        for try await byte in bytes {
            guard body.count < maximumBodyBytes else {
                bytes.task.cancel()
                throw ProviderError.invalidResponse(NetworkMessages.tooLarge)
            }
            body.append(byte)
        }
        return body
    }

    /// Maps a transport failure to one of the user-facing sentences. The URL is never included.
    private static func transportError(for error: Error) -> ProviderError {
        guard let urlError = error as? URLError else {
            return .network(NetworkMessages.connectionFailed)
        }
        switch urlError.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return .network(NetworkMessages.offline)
        case .timedOut:
            return .network(NetworkMessages.timedOut)
        default:
            return .network(NetworkMessages.connectionFailed)
        }
    }

    private static func lowercasedHeaders(_ response: HTTPURLResponse) -> [String: String] {
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            guard let name = key as? String, let text = value as? String else { continue }
            headers[name.lowercased()] = text
        }
        return headers
    }
}

/// The sentences the network layer reports. Each is written once here, and none includes a URL, a header or a body.
public enum NetworkMessages {
    /// The device has no connection.
    public static var offline: String { String(localized: "You appear to be offline.") }
    /// The request did not finish within its time limit.
    public static var timedOut: String { String(localized: "The request timed out.") }
    /// Any other transport failure.
    public static var connectionFailed: String { String(localized: "The connection failed.") }
    static var notHTTP: String { String(localized: "The server sent a response that is not HTTP.") }
    static var tooLarge: String { String(localized: "The server sent more data than Cupo accepts.") }
    /// A request that would send a bearer token without transport encryption.
    static var notHTTPS: String { String(localized: "Cupo only sends requests to HTTPS addresses.") }
}

/// Owns the `URLSession` and invalidates it when the last copy of the client is released.
final class SessionOwner: Sendable {
    let urlSession: URLSession

    init(configuration: URLSessionConfiguration) {
        let settings = (configuration.copy() as? URLSessionConfiguration) ?? configuration
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCache = nil
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        // The default resource limit is seven days, which lets one slow response hold a refresh for a week.
        settings.timeoutIntervalForResource = min(configuration.timeoutIntervalForResource, LiveHTTPClient.maximumDuration)
        urlSession = URLSession(configuration: settings, delegate: RedirectRefusal(), delegateQueue: nil)
    }

    deinit {
        urlSession.finishTasksAndInvalidate()
    }
}

/// Answers every redirect with `nil`, so the 3xx response is returned to the caller and a bearer token is never replayed to another host.
private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
