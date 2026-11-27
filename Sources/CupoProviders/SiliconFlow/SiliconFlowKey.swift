import Foundation
import CupoCore

/// Reads the SiliconFlow API key from the macOS keychain. Cupo stores no secret; it only reads a generic-password item.
enum SiliconFlowKey {
    /// The key for `account`, or `nil` when the keychain item is missing or empty. Throws `ProviderError.needsAuthentication`
    /// when the item exists but cannot be read.
    static func read(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> String? {
        let service = account.setting(ProviderSettingKey.keychainService) ?? SiliconFlowMessage.defaultKeychainService
        guard let data = try await environment.keychain.genericPassword(service: service, account: nil) else {
            return nil
        }
        let key = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    /// `true` when the keychain holds a key for the service. A presence check is preferred so the secret is not read during detection.
    static func exists(service: String, in environment: ProviderEnvironment) async -> Bool {
        if let presence = environment.keychain as? any KeychainPresenceChecking {
            return (try? await presence.hasGenericPassword(service: service, account: nil)) ?? false
        }
        return (try? await environment.keychain.genericPassword(service: service, account: nil)) != nil
    }

    /// `true` when the keychain holds a key for `account`.
    static func exists(for account: AgentAccount, in environment: ProviderEnvironment) async -> Bool {
        let service = account.setting(ProviderSettingKey.keychainService) ?? SiliconFlowMessage.defaultKeychainService
        return await exists(service: service, in: environment)
    }
}
