import Foundation
import CupoCore

/// The Code Assist requests, and the status rules that every Google endpoint of this provider shares.
enum GeminiCLIRequests {
    private static let codeAssistBase = "https://cloudcode-pa.googleapis.com/v1internal:"

    /// The body of `loadCodeAssist`: the CLI’s own metadata, byte for byte.
    static let loadCodeAssistBody = Data(#"{"metadata":{"ideType":"IDE_UNSPECIFIED","platform":"PLATFORM_UNSPECIFIED","pluginType":"GEMINI"}}"#.utf8)

    /// The body of `retrieveUserQuota` for `project`, or `nil` when it cannot be encoded.
    static func quotaBody(project: String) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return try? encoder.encode(QuotaBody(project: project))
    }

    /// POSTs `method` on the Code Assist service with the bearer token. Returns the response for any status.
    static func post(_ method: String, body: Data, accessToken: String, environment: ProviderEnvironment) async throws -> HTTPResponse {
        let endpoint = try endpointURL(codeAssistBase + method)
        let request = HTTPRequest(
            method: "POST",
            url: endpoint,
            headers: [
                "Accept": "application/json",
                "Authorization": "Bearer " + accessToken,
                "Content-Type": "application/json",
                "User-Agent": environment.userAgent,
            ],
            body: body
        )
        return try await environment.http.send(request)
    }

    /// The JSON object of a 200 response. Every other status is mapped by `failure(for:now:)`.
    static func payload(of response: HTTPResponse, now: Date) throws -> JSONValue {
        guard response.status == 200 else {
            throw failure(for: response, now: now)
        }
        guard let json = try? JSONValue.parse(response.body), json.objectValue != nil else {
            throw ProviderError.invalidResponse(GeminiCLIMessage.unreadable)
        }
        return json
    }

    /// The error that the status rules give a response which is not a usable 200.
    /// A 401 is a rejected sign-in; callers renew the token before they get here when they still can.
    static func failure(for response: HTTPResponse, now: Date) -> ProviderError {
        switch response.status {
        case 401:
            return .needsAuthentication(GeminiCLIMessage.signInExpired)
        case 403:
            return .unavailable(GeminiCLIMessage.noLicense)
        case 429, 503:
            if let retryAfter = response.retryAfter(relativeTo: now) {
                return .rateLimited(retryAfter: retryAfter)
            }
            if response.status == 429 {
                return .rateLimited(retryAfter: nil)
            }
            return .network(GeminiCLIMessage.temporarilyUnavailable)
        case 500...599:
            return .network(GeminiCLIMessage.temporarilyUnavailable)
        default:
            return .invalidResponse(GeminiCLIMessage.unexpectedStatus(response.status))
        }
    }

    /// The URL for `string`. Throws `invalidResponse` when the string is not a valid URL.
    static func endpointURL(_ string: String) throws -> URL {
        guard let url = URL(string: string) else {
            throw ProviderError.invalidResponse(GeminiCLIMessage.unreadable)
        }
        return url
    }

    private struct QuotaBody: Encodable {
        let project: String
    }
}
