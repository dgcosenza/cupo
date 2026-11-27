import Foundation
import CupoCore

/// Every failure and note the Claude Code reader produces, with the exact wording of docs/PROVIDERS.md (P1).
/// None of these sentences interpolates a response body, a header or a token.
enum ClaudeCodeFailure {
    static var notSignedIn: ProviderError {
        .notInstalled(String(localized: "Claude Code is not signed in on this Mac."))
    }

    static var signedOut: ProviderError {
        .needsAuthentication(String(localized: "Claude Code is signed out. Open Claude Code to sign in."))
    }

    static var sessionExpired: ProviderError {
        .needsAuthentication(String(localized: "Claude Code’s session has expired. Open Claude Code to renew it."))
    }

    static var sessionRejected: ProviderError {
        .needsAuthentication(String(localized: "Claude Code’s session was rejected. Open Claude Code to sign in again."))
    }

    static var noUsageAccess: ProviderError {
        .unavailable(String(localized: "This Claude sign-in does not include usage access."))
    }

    static var noLimits: ProviderError {
        .unavailable(String(localized: "This Claude account reports no usage limits."))
    }

    static var unreadable: ProviderError {
        .invalidResponse(String(localized: "Claude Code sent a response Cupo could not read."))
    }

    static var temporarilyUnavailable: ProviderError {
        .network(String(localized: "Claude Code is temporarily unavailable."))
    }

    /// Used only when a transport throws something other than `ProviderError`, which its contract forbids.
    static var connectionFailed: ProviderError {
        .network(NetworkMessages.connectionFailed)
    }

    static func unexpectedStatus(_ code: Int) -> ProviderError {
        .invalidResponse(String(localized: "Claude Code answered with an unexpected status (HTTP \(code))."))
    }

    /// The note of a window that has not started: no reset time yet and nothing used.
    static var notStarted: String {
        WindowNotes.notStarted
    }
}
