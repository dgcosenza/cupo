import Foundation
import CupoCore

/// The request flow of the Claude Code reader: load the sign-in, renew it when it has expired, call the usage
/// endpoint and apply the status rules of docs/PROVIDERS.md (P1).
enum ClaudeCodeFetch {
    /// The only endpoint this provider contacts. It is a constant, well-formed literal.
    static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    /// Beta flag the usage endpoint requires for OAuth sign-ins.
    static let betaHeaderValue = "oauth-2025-04-20"

    static func run(account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        // Renewal runs at most once per call: before the request when the session has expired, or after a 401.
        var renewalAttempted = false
        var signIn = try await ClaudeCodeCredentialStore.load(for: account, in: environment)
        if signIn.session.isExpired(at: environment.now()) {
            renewalAttempted = true
            signIn = try await ClaudeCodeRenewal.renew(account: account, in: environment)
        }

        var response = try await send(token: signIn.accessToken, in: environment)
        if response.status == 401 {
            // A rejected token is retried once. Renewal runs here only when this call has not renewed already.
            if !renewalAttempted {
                signIn = try await ClaudeCodeRenewal.renew(account: account, in: environment)
            }
            response = try await send(token: signIn.accessToken, in: environment)
            if response.status == 401 {
                throw ClaudeCodeFailure.sessionRejected
            }
        }
        return try reading(from: response, session: signIn.session, now: environment.now())
    }

    private static func send(token: String, in environment: ProviderEnvironment) async throws -> HTTPResponse {
        try await environment.http.send(HTTPRequest(
            method: "GET",
            url: usageURL,
            headers: [
                "Authorization": "Bearer \(token)",
                "anthropic-beta": betaHeaderValue,
                "User-Agent": environment.userAgent,
                "Accept": "application/json",
            ]
        ))
    }

    private static func reading(from response: HTTPResponse, session: ClaudeCodeSession, now: Date) throws -> ProviderReading {
        switch response.status {
        case 200:
            let plan = ClaudeCodePlanName.make(
                subscriptionType: session.subscriptionType,
                rateLimitTier: session.rateLimitTier
            )
            return try ClaudeCodeUsageMapper.reading(from: response.body, planName: plan)
        case 403:
            throw ClaudeCodeFailure.noUsageAccess
        case 429, 503:
            if let retryAfter = response.retryAfter(relativeTo: now) {
                throw ProviderError.rateLimited(retryAfter: retryAfter)
            }
            if response.status == 429 {
                throw ProviderError.rateLimited(retryAfter: nil)
            }
            throw ClaudeCodeFailure.temporarilyUnavailable
        case 500...599:
            throw ClaudeCodeFailure.temporarilyUnavailable
        default:
            throw ClaudeCodeFailure.unexpectedStatus(response.status)
        }
    }
}
