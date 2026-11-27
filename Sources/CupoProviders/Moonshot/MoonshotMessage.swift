import Foundation

/// Every sentence the Moonshot provider shows to the user. Each is built with `String(localized:)`, so a translation
/// can replace it. None of them interpolates a response body, a header or the key.
enum MoonshotMessage {
    /// The default macOS keychain service that holds the Moonshot API key.
    static let defaultKeychainService = "Cupo Moonshot API key"

    /// The detection sentence when a key is present in the keychain.
    static var detected: String {
        String(localized: "A Moonshot API key was found in the macOS keychain.")
    }

    /// The sentence for a missing or empty API key. The user needs to store a key in the keychain before Cupo can read the balance.
    static var needsSetup: String {
        String(localized: "Moonshot is not set up. Add a Moonshot API key to the macOS keychain.")
    }

    /// The sentence for a rejected key or sign-in (HTTP 401).
    static var needsSignIn: String {
        String(localized: "Moonshot rejected the API key. Check the key in the macOS keychain.")
    }

    /// The sentence for an account or endpoint that is not available (HTTP 403).
    static var unavailable: String {
        String(localized: "Moonshot balance is not available for this account.")
    }

    /// The sentence for a server error or outage.
    static var temporarilyUnavailable: String {
        String(localized: "Moonshot is temporarily unavailable.")
    }

    /// The sentence for an answer that is not the balance document Cupo reads.
    static var unreadable: String {
        String(localized: "Moonshot sent a response Cupo could not read.")
    }

    /// The sentence for a status code the provider does not expect.
    static func unexpectedStatus(_ status: Int) -> String {
        String(localized: "Moonshot answered with an unexpected status (HTTP \(status)).")
    }
}
