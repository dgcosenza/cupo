import Foundation
import CupoCore

/// The non-secret part of a Claude Code sign-in: when the session ends and which plan it names. The access token is
/// not a property of this value, so nothing that describes the session can carry it.
struct ClaudeCodeSession: Sendable {
    /// Sessions that end within this many seconds are renewed before use, as the official CLI does.
    static let renewalMargin: TimeInterval = 60

    /// When the session ends, from `expiresAt`. `nil` when the sign-in does not say.
    let expiresAt: Date?
    let subscriptionType: String?
    let rateLimitTier: String?

    /// `true` when the session ends within the renewal margin after `now`, or ended before it.
    func isExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now.addingTimeInterval(Self.renewalMargin)
    }
}

/// A sign-in as read from its secret: the access token, which lives only in the local variable that receives it, and
/// the session that describes it.
typealias ClaudeCodeSignIn = (accessToken: String, session: ClaudeCodeSession)

enum ClaudeCodeCredentials {
    /// Reads `claudeAiOauth` from the stored secret. Data that is not JSON, or has no access token, means signed out.
    static func parse(_ data: Data) throws -> ClaudeCodeSignIn {
        let oauth = (try? JSONValue.parse(data))?["claudeAiOauth"] ?? .null
        guard let token = oauth["accessToken"].stringValue, !token.isEmpty else {
            throw ClaudeCodeFailure.signedOut
        }
        // The sign-in stores expiry as Unix milliseconds, not seconds.
        let expiryMilliseconds = oauth["expiresAt"].doubleValue
        let session = ClaudeCodeSession(
            expiresAt: expiryMilliseconds.map { Date(timeIntervalSince1970: $0 / 1_000) },
            subscriptionType: oauth["subscriptionType"].stringValue,
            rateLimitTier: oauth["rateLimitTier"].stringValue
        )
        return (token, session)
    }
}
