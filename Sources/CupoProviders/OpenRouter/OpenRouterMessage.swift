import Foundation
import CupoCore

/// Every sentence the OpenRouter provider shows to the user. Each is built with `String(localized:)`. None of them
/// interpolates a response body, a header or the key.
enum OpenRouterMessage {
    /// Detection sentence when an OpenRouter key is found.
    static var detected: String {
        String(localized: "An OpenRouter API key was found in the keychain.")
    }

    /// Detection sentence when no OpenRouter key is found.
    static var notInstalled: String {
        String(localized: "No OpenRouter API key was found in the keychain.")
    }

    /// The sign-in sentence when the key is missing.
    static var needsKey: String {
        String(localized: "OpenRouter needs an API key. Save one in the keychain to use this agent.")
    }

    /// The sentence when OpenRouter rejects the key.
    static var rejected: String {
        String(localized: "OpenRouter rejected this API key. Check the key and try again.")
    }

    /// The sentence when the account has no OpenRouter access.
    static var noAccess: String {
        String(localized: "This OpenRouter account has no usage to report.")
    }

    /// The sentence for a server error or an outage.
    static var temporarilyUnavailable: String {
        String(localized: "OpenRouter is temporarily unavailable.")
    }

    /// The sentence for an answer that Cupo could not read.
    static var unreadable: String {
        String(localized: "OpenRouter sent a response Cupo could not read.")
    }

    /// The sentence for an unexpected status code.
    static func unexpectedStatus(_ status: Int) -> String {
        String(localized: "OpenRouter answered with an unexpected status (HTTP \(status)).")
    }
}
