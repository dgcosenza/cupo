import Foundation

/// User-facing messages for Meta Muse Code. Never contains secrets, tokens, or raw response bodies.
enum MuseCodeMessages {
    static var detectedConfig: String {
        String(localized: "Credentials found in ~/.config/muse.")
    }

    static var detectedKeychain: String {
        String(localized: "Signed in — credentials found in the macOS keychain.")
    }

    static var detectedEnvironment: String {
        String(localized: "Muse Code credentials found in environment variables.")
    }

    static var detectedCLI: String {
        String(localized: "The `muse` CLI is installed.")
    }

    static var detectedSessions: String {
        String(localized: "Local Muse Code session logs found.")
    }

    static var notFound: String {
        String(localized: "Muse Code was not found. Install `muse` and run `muse login`, or add it now to track manually.")
    }

    static var idleWindowNote: String {
        String(localized: "No usage in current 5-hour window")
    }

    static var llmKeyGuidance: String {
        String(localized: "Meta's quota endpoint requires a `muse login` device-code session (`dca:` token), not a dashboard `LLM_` inference key. Run `muse login` to sign in.")
    }

    static var sessionExpired: String {
        String(localized: "Your Muse Code session has expired or was rejected. Run `muse login` to sign in again.")
    }

    static var connectionFailed: String {
        String(localized: "Could not reach Meta Muse Code right now.")
    }

    static var temporarilyUnavailable: String {
        String(localized: "Meta Muse Code is temporarily unavailable. Try again shortly.")
    }

    static var unreadableResponse: String {
        String(localized: "Meta Muse Code returned a response Cupo could not read.")
    }

    static func unexpectedStatus(_ status: Int) -> String {
        String(localized: "Meta Muse Code returned an unexpected status (\(status)).")
    }

    static var requestsRemainingLabel: String {
        String(localized: "Requests remaining")
    }

    static var lastFiveHoursLabel: String {
        String(localized: "Last 5 hours")
    }

    static var todayLabel: String {
        String(localized: "Today")
    }

    static var thisWeekLabel: String {
        String(localized: "This week")
    }

    static var reasoningTokensLabel: String {
        String(localized: "Reasoning tokens")
    }

    static var modelsLabel: String {
        String(localized: "Models")
    }

    static func tokenCount(_ formatted: String) -> String {
        String(localized: "\(formatted) tokens")
    }
}
