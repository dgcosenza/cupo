import Foundation

/// The sentences Cupo shows for Antigravity. Each is built with `String(localized:)`, so a translation is found by the sentence itself.
enum AntigravityMessages {
    /// Failure: the `agy` executable is neither configured nor found, or it cannot be started.
    static let notInstalled = String(localized: "The Antigravity CLI (agy) was not found on this Mac.")
    /// Failure: the CLI reports that Antigravity is signed out.
    static let signedOut = String(localized: "Antigravity is signed out. Open Antigravity or run `agy` to sign in.")
    /// Failure: the CLI answered with something that is not the expected `/usage` document.
    static let unreadable = String(localized: "The Antigravity CLI returned an answer Cupo could not read.")
    /// Failure: the answer holds no bucket that Cupo can show as a window.
    static let noQuota = String(localized: "Antigravity reported no quota for this account.")
    /// Failure: the CLI did not answer in time. This is the common transport sentence of `PROVIDERS.md`, filled in for Antigravity.
    static let temporarilyUnavailable = String(localized: "Antigravity is temporarily unavailable.")
    /// Detection summary: the executable was found on this Mac. It was not launched, so sign-in is not checked.
    static let detected = String(localized: "The Antigravity CLI (agy) is installed on this Mac.")
}
