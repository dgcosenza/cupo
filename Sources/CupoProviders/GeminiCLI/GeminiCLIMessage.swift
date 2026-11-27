import Foundation

/// The sentences Cupo shows for the Gemini CLI. Each is a complete English sentence built with `String(localized:)`.
enum GeminiCLIMessage {
    static var notSignedIn: String {
        String(localized: "Gemini CLI is not signed in with a Google account on this Mac.")
    }

    static var detected: String {
        String(localized: "Signed in with a Google account — credentials found in ~/.gemini.")
    }

    static var otherSignIn: String {
        String(localized: "Gemini CLI is set up for API-key or Vertex AI access, which has no account quota to show.")
    }

    static var sessionExpired: String {
        String(localized: "Gemini CLI’s session has expired. Run `gemini` once to renew it.")
    }

    static var signInExpired: String {
        String(localized: "Gemini CLI’s Google sign-in has expired. Run `gemini` and sign in again.")
    }

    static var noPlan: String {
        String(localized: "This Google account has no active Gemini CLI plan. Run `gemini` to finish setting it up.")
    }

    static var noProject: String {
        String(localized: "Gemini CLI has no project for this account. Run `gemini` to finish setting it up.")
    }

    static var noLicense: String {
        String(localized: "Google reports no Gemini CLI license for this account.")
    }

    static var noQuota: String {
        String(localized: "Gemini CLI reported no quota for this account.")
    }

    static var unreadable: String {
        String(localized: "Gemini CLI sent a response Cupo could not read.")
    }

    static var temporarilyUnavailable: String {
        String(localized: "Gemini CLI is temporarily unavailable.")
    }

    static func unexpectedStatus(_ code: Int) -> String {
        String(localized: "Gemini CLI answered with an unexpected status (HTTP \(code)).")
    }
}
