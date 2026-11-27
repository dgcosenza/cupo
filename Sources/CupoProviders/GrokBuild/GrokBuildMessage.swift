import Foundation

/// The sentences Cupo shows for Grok Build. Each is built with `String(localized:)`, so a translation is found by the sentence itself.
enum GrokBuildMessage {
    /// Failure: no `auth.json` exists in the Grok home. Also the detection summary when it is missing.
    static let notSignedIn = String(localized: "Grok Build is not signed in on this Mac.")
    /// Failure: `auth.json` holds no usable sign-in entry.
    static let signedOut = String(localized: "Grok Build is signed out. Run `grok login`.")
    /// Failure: the session has expired and the official CLI did not renew it.
    static let sessionExpired = String(localized: "Grok Build’s session has expired. Run `grok` to renew it.")
    /// Failure: the service rejected the session again after it was renewed.
    static let sessionRejected = String(localized: "Grok Build’s session was rejected. Run `grok login`.")
    /// Failure: the service answered 403 for this account.
    static let noUsage = String(localized: "This Grok account has no Grok Build usage to report.")
    /// Failure: the billing document has no credit usage figure.
    static let noCreditUsage = String(localized: "Grok reported no credit usage for this account.")
    /// Failure: the service answered with a 5xx status.
    static let temporarilyUnavailable = String(localized: "Grok Build is temporarily unavailable.")
    /// Failure: a document that Cupo reads (the billing answer, or the sign-in file) is not JSON, or is not the expected object.
    static let unreadable = String(localized: "Grok Build sent a response Cupo could not read.")
    /// Failure: the transport reported an error that is not a `ProviderError`.
    static let connectionFailed = String(localized: "The connection failed.")
    /// Detection summary: the credentials file exists. The file itself is not read.
    static let detected = String(localized: "Signed in — credentials found in ~/.grok.")

    /// Failure: the service answered with a status that the specification does not name.
    static func unexpectedStatus(_ code: Int) -> String {
        String(localized: "Grok Build answered with an unexpected status (HTTP \(code)).")
    }
}
