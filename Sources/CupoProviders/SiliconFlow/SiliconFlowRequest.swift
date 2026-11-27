import Foundation
import CupoCore

/// The one request of SiliconFlow’s reading, and how its answer maps to a body or to an error.
enum SiliconFlowRequest {
    /// The user info endpoint. A constant literal, so the force unwrap cannot fail.
    static let endpoint = URL(string: "https://api.siliconflow.com/v1/user/info")!

    /// A GET whose only place for the key is the `Authorization` header.
    static func request(key: String, userAgent: String) -> HTTPRequest {
        HTTPRequest(method: "GET", url: endpoint, headers: [
            "Authorization": "Bearer \(key)",
            "Accept": "application/json",
            "User-Agent": userAgent,
        ])
    }

    /// Sends the request. A client-classified failure passes through unchanged, any other transport failure is a connection
    /// failure, and a cancelled task is rethrown as it is.
    static func send(key: String, in environment: ProviderEnvironment) async throws -> HTTPResponse {
        do {
            return try await environment.http.send(request(key: key, userAgent: environment.userAgent))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ProviderError {
            throw error
        } catch {
            throw ProviderError.network(NetworkMessages.connectionFailed)
        }
    }

    /// The reading of a response, or the error that says why there is none.
    static func reading(for response: HTTPResponse) throws -> ProviderReading {
        switch response.status {
        case 200:
            return try SiliconFlowUsageMapper.reading(fromBody: response.body)
        case 401:
            throw ProviderError.needsAuthentication(SiliconFlowMessage.needsSignIn)
        case 403:
            throw ProviderError.unavailable(SiliconFlowMessage.unavailable)
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500...599:
            throw ProviderError.network(SiliconFlowMessage.temporarilyUnavailable)
        default:
            throw ProviderError.invalidResponse(SiliconFlowMessage.unexpectedStatus(response.status))
        }
    }
}
