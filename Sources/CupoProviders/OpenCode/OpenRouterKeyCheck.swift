import Foundation
import CupoCore

/// What OpenRouter answered, as far as OpenCode's reading needs it.
enum OpenRouterAnswer: Equatable {
    /// The key is valid, and its allowance is known. The credit is the account's credit, when the credits request answered.
    case allowance(OpenRouterAllowance, credits: OpenRouterCredits?)
    /// OpenRouter refused the key (HTTP 401 or 403).
    case rejected
    /// The request failed, or its answer could not be read.
    case unreachable
}

/// The requests OpenCode's reading makes to OpenRouter: the allowance of the saved key, and then the account's credit.
enum OpenRouterKeyCheck {
    /// The key endpoint. A literal, so it cannot fail to parse.
    static let keyURL = URL(string: "https://openrouter.ai/api/v1/key")!
    /// The credits endpoint. A literal, so it cannot fail to parse.
    static let creditsURL = URL(string: "https://openrouter.ai/api/v1/credits")!

    /// The answer for `key`. A failed request is never a thrown error, so it cannot fail the reading; the credit is
    /// asked only after the key was accepted, and a failed credits request only leaves the credit out.
    /// Throws `CancellationError` when the calling task was cancelled.
    static func answer(key: String, in environment: ProviderEnvironment) async throws -> OpenRouterAnswer {
        let keyAnswer = try await keyAnswer(key: key, in: environment)
        guard case .allowance(let allowance, _) = keyAnswer else { return keyAnswer }
        return .allowance(allowance, credits: try await credits(key: key, in: environment))
    }

    /// The answer of the key endpoint for `key`.
    private static func keyAnswer(key: String, in environment: ProviderEnvironment) async throws -> OpenRouterAnswer {
        let response: HTTPResponse
        do {
            response = try await environment.http.send(request(for: keyURL, key: key, in: environment))
        } catch let error as CancellationError {
            throw error
        } catch {
            return .unreachable
        }
        return answer(for: response)
    }

    /// The credit of `key`, or `nil` when the request fails or its answer cannot be read. Throws `CancellationError`
    /// when the calling task was cancelled.
    static func credits(key: String, in environment: ProviderEnvironment) async throws -> OpenRouterCredits? {
        let response: HTTPResponse
        do {
            response = try await environment.http.send(request(for: creditsURL, key: key, in: environment))
        } catch let error as CancellationError {
            throw error
        } catch {
            return nil
        }
        return credits(for: response)
    }

    /// The answer for a key response: 200 with a readable allowance is the allowance (without a credit yet), 401 and 403
    /// are a rejection, and anything else is unreachable.
    static func answer(for response: HTTPResponse) -> OpenRouterAnswer {
        switch response.status {
        case 200:
            guard let allowance = OpenRouterAllowance(body: response.body) else {
                return .unreachable
            }
            return .allowance(allowance, credits: nil)
        case 401, 403:
            return .rejected
        default:
            return .unreachable
        }
    }

    /// The credit of a credits response: 200 with a readable body is the credit, and anything else is `nil`.
    static func credits(for response: HTTPResponse) -> OpenRouterCredits? {
        guard response.status == 200 else { return nil }
        return OpenRouterCredits(body: response.body)
    }

    /// The GET request of one endpoint, with the key as its bearer token.
    private static func request(for url: URL, key: String, in environment: ProviderEnvironment) -> HTTPRequest {
        HTTPRequest(
            method: "GET",
            url: url,
            headers: [
                "Authorization": "Bearer \(key)",
                "Accept": "application/json",
                "User-Agent": environment.userAgent,
            ]
        )
    }
}
