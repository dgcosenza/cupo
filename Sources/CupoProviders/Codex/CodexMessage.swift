import Foundation

/// Every sentence the Codex provider shows to the user. The English wording is part of the specification in
/// `docs/PROVIDERS.md`; each sentence is built with `String(localized:)` so a translation can replace it.
enum CodexMessage {
    static var notSignedIn: String {
        String(localized: "Codex is not signed in on this Mac.")
    }

    static var apiKeyOnly: String {
        String(localized: "Codex is signed in with an API key. Usage windows exist only for ChatGPT plans.")
    }

    static var signedOut: String {
        String(localized: "Codex is signed out. Run `codex login`.")
    }

    static var noLimits: String {
        String(localized: "This ChatGPT plan reports no Codex limits.")
    }

    static var unreadable: String {
        String(localized: "Codex sent a response Cupo could not read.")
    }

    static var temporarilyUnavailable: String {
        String(localized: "Codex is temporarily unavailable.")
    }

    static func unexpectedStatus(_ status: Int) -> String {
        String(localized: "Codex answered with an unexpected status (HTTP \(status)).")
    }

    static var sessionExpired: String {
        String(localized: "Codex’s session has expired. Run `codex` to renew it.")
    }

    static var bridgeRejected: String {
        String(localized: "Codex could not report its limits. Run `codex login`.")
    }

    static var bridgeSilent: String {
        String(localized: "Codex did not answer in time.")
    }

    static var detected: String {
        String(localized: "Signed in — credentials found in ~/.codex.")
    }
}
