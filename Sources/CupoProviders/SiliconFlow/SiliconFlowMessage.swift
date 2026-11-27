import Foundation

/// Every sentence the SiliconFlow provider shows to the user. Each is built with `String(localized:)`, so a translation
/// can replace it. None of them interpolates a response body, a header or the key.
enum SiliconFlowMessage {
    /// The default macOS keychain service that holds the SiliconFlow API key.
    static let defaultKeychainService = "Cupo SiliconFlow API key"

    /// The detection sentence when a key is present in the keychain.
    static var detected: String {
        String(localized: "A SiliconFlow API key was found in the macOS keychain.")
    }

    /// The sentence for a missing or empty API key.
    static var needsSetup: String {
        String(localized: "SiliconFlow is not set up. Add a SiliconFlow API key to the macOS keychain.")
    }

    /// The sentence for a rejected key or sign-in (HTTP 401).
    static var needsSignIn: String {
        String(localized: "SiliconFlow rejected the API key. Check the key in the macOS keychain.")
    }

    /// The sentence for an account or endpoint that is not available (HTTP 403).
    static var unavailable: String {
        String(localized: "SiliconFlow account information is not available for this account.")
    }

    /// The sentence for a server error or outage.
    static var temporarilyUnavailable: String {
        String(localized: "SiliconFlow is temporarily unavailable.")
    }

    /// The sentence for an answer that is not the account document Cupo reads.
    static var unreadable: String {
        String(localized: "SiliconFlow sent a response Cupo could not read.")
    }

    /// The sentence for a status code the provider does not expect.
    static func unexpectedStatus(_ status: Int) -> String {
        String(localized: "SiliconFlow answered with an unexpected status (HTTP \(status)).")
    }
}
