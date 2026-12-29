import Foundation
import CupoCore

/// Reads the OpenRouter API key from the macOS keychain, the same way other sign-ins are read: read only, never written.
/// A missing key is reported as not installed, so the agent needs setup.
enum OpenRouterKey {
    /// The default keychain service that holds the OpenRouter API key.
    static let defaultService = "Cupo OpenRouter API key"

    /// The key for `account`, read from the keychain, the `OPENROUTER_API_KEY` environment variable,
    /// or the OpenCode key sources as a fallback. Throws `ProviderError` for every failure; a cancelled task is rethrown unchanged.
    static func read(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> String {
        let service = account.setting(ProviderSettingKey.keychainService) ?? defaultService
        if let secret = try await environment.keychain.genericPassword(service: service, account: nil),
           let key = String(data: secret, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty {
            return key
        }
        if let key = environment.environmentVariable(OpenCodeKeySource.envName) {
            return key
        }
        if let key = OpenCodeKeySource.openRouterKey(for: account, in: environment) {
            return key
        }
        throw ProviderError.notInstalled(OpenRouterMessage.needsKey)
    }

    /// Offline check: a keychain item, `OPENROUTER_API_KEY`, or an OpenCode key source holds a non-empty key.
    static func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        // A keychain that cannot answer counts as not found; `try?` maps its error to a negative check.
        let present: Bool
        if let presence = environment.keychain as? any KeychainPresenceChecking {
            present = (try? await presence.hasGenericPassword(service: defaultService, account: nil)) ?? false
        } else {
            present = (try? await environment.keychain.genericPassword(service: defaultService, account: nil)) != nil
        }
        if present {
            return .found(OpenRouterMessage.detected)
        }
        if environment.environmentVariable(OpenCodeKeySource.envName) != nil {
            return .found(OpenRouterMessage.detected)
        }
        let probeAccount = AgentAccount(name: "", provider: .openRouter)
        if OpenCodeKeySource.openRouterKey(for: probeAccount, in: environment) != nil {
            return .found(OpenRouterMessage.detected)
        }
        return .notFound(OpenRouterMessage.notInstalled)
    }
}
