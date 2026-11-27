import Foundation
import CupoCore

/// Every sentence the DeepSeek provider shows to the user.
enum DeepSeekMessage {
    static var detected: String {
        String(localized: "A DeepSeek API key was found in the keychain.")
    }
    static var notInstalled: String {
        String(localized: "No DeepSeek API key was found in the keychain.")
    }
    static var needsKey: String {
        String(localized: "DeepSeek needs an API key. Save one in the keychain to use this agent.")
    }
    static var rejected: String {
        String(localized: "DeepSeek rejected this API key. Check the key and try again.")
    }
    static var unavailableBalance: String {
        String(localized: "DeepSeek balance is currently unavailable.")
    }
    static var temporarilyUnavailable: String {
        String(localized: "DeepSeek is temporarily unavailable.")
    }
    static var unreadable: String {
        String(localized: "DeepSeek sent a response Cupo could not read.")
    }
    static func unexpectedStatus(_ status: Int) -> String {
        String(localized: "DeepSeek answered with an unexpected status (HTTP \(status)).")
    }
}
