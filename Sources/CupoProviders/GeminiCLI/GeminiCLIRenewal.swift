import Foundation
import CupoCore

/// Renews the Gemini CLI’s access token in memory. The renewed token is returned to the caller and nowhere else.
enum GeminiCLIRenewal {
    private static let tokenEndpoint = "https://oauth2.googleapis.com/token"

    /// A fresh access token, from the CLI’s refresh token and its public OAuth client.
    /// Throws `needsAuthentication` when the refresh token or the client is missing or Google answers 400, 401 or 403;
    /// every other status maps as `GeminiCLIRequests.failure(for:)` maps it.
    static func renewedAccessToken(refreshToken: String?, cliPath: String?, environment: ProviderEnvironment) async throws -> String {
        guard let refreshToken else {
            throw ProviderError.needsAuthentication(GeminiCLIMessage.sessionExpired)
        }
        guard let client = GeminiCLIClientDiscovery.oauthClient(cliPath: cliPath, environment: environment) else {
            throw ProviderError.needsAuthentication(GeminiCLIMessage.sessionExpired)
        }
        let body = GeminiCLIFormEncoding.body([
            (name: "grant_type", value: "refresh_token"),
            (name: "client_id", value: client.id),
            (name: "client_secret", value: client.secret),
            (name: "refresh_token", value: refreshToken),
        ])
        let url = try GeminiCLIRequests.endpointURL(tokenEndpoint)
        let request = HTTPRequest(
            method: "POST",
            url: url,
            headers: [
                "Accept": "application/json",
                "Content-Type": "application/x-www-form-urlencoded",
                "User-Agent": environment.userAgent,
            ],
            body: Data(body.utf8)
        )
        let response = try await environment.http.send(request)
        // Google answers 400 when the refresh token is no longer valid, and 403 when it refuses the sign-in. Both mean the
        // sign-in has expired. A 403 is not a missing license here, so it is not left to `failure(for:)`, which would say so.
        // A 401 is mapped the same way by `failure(for:)`.
        if response.status == 400 || response.status == 403 {
            throw ProviderError.needsAuthentication(GeminiCLIMessage.signInExpired)
        }
        guard response.status == 200 else {
            throw GeminiCLIRequests.failure(for: response, now: environment.now())
        }
        guard let json = try? JSONValue.parse(response.body),
              let token = GeminiCLISession.nonBlankUntrimmed(json["access_token"].stringValue) else {
            throw ProviderError.invalidResponse(GeminiCLIMessage.unreadable)
        }
        return token
    }
}
