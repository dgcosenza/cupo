import Foundation
import CupoCore

/// The one request of GitHub Copilot’s reading, and how its answer maps to a body or to an error.
enum GitHubCopilotRequest {
    /// The allowances endpoint of the GitHub API. A constant literal, so the force unwrap cannot fail.
    static let endpoint = URL(string: "https://api.github.com/copilot_internal/user")!

    /// The request for `token`: a GET whose only place for the token is the `Authorization` header.
    static func request(token: String, userAgent: String) -> HTTPRequest {
        HTTPRequest(method: "GET", url: endpoint, headers: [
            "Authorization": "token \(token)",
            "Accept": "application/json",
            "User-Agent": userAgent,
        ])
    }

    /// Sends the request. A failure the client already classifies passes through unchanged, any other transport failure
    /// is a connection failure, and a cancelled task is rethrown as it is.
    static func send(token: String, in environment: ProviderEnvironment) async throws -> HTTPResponse {
        do {
            return try await environment.http.send(request(token: token, userAgent: environment.userAgent))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ProviderError {
            throw error
        } catch {
            throw ProviderError.network(NetworkMessages.connectionFailed)
        }
    }

    /// The reading of a response, or the error that says why there is none. The status codes map as the other providers map them.
    static func reading(for response: HTTPResponse, now: Date) throws -> ProviderReading {
        switch response.status {
        case 200:
            return try GitHubCopilotUsageMapper.reading(fromBody: response.body)
        case 401:
            throw ProviderError.needsAuthentication(ProviderCatalog.gitHubCopilot.signInHint)
        case 403, 404:
            throw ProviderError.unavailable(GitHubCopilotMessage.noCopilotAccess)
        case 429, 503:
            if let retryAfter = response.retryAfter(relativeTo: now) {
                throw ProviderError.rateLimited(retryAfter: retryAfter)
            }
            if response.status == 429 {
                throw ProviderError.rateLimited(retryAfter: nil)
            }
            throw ProviderError.network(GitHubCopilotMessage.temporarilyUnavailable)
        case 500...599:
            throw ProviderError.network(GitHubCopilotMessage.temporarilyUnavailable)
        default:
            throw ProviderError.invalidResponse(GitHubCopilotMessage.unexpectedStatus(response.status))
        }
    }
}
