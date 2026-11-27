import Foundation
import CupoCore

/// Reads the DeepSeek API key from the macOS keychain, read only.
enum DeepSeekKey {
    static let defaultService = "DeepSeek"

    static func read(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> String {
        let service = account.setting(ProviderSettingKey.keychainService) ?? defaultService
        if let secret = try await environment.keychain.genericPassword(service: service, account: nil),
           let key = String(data: secret, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty {
            return key
        }
        throw ProviderError.notInstalled(DeepSeekMessage.needsKey)
    }

    static func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        do {
            let present: Bool
            if let presence = environment.keychain as? any KeychainPresenceChecking {
                present = (try? await presence.hasGenericPassword(service: defaultService, account: nil)) ?? false
            } else {
                present = (try? await environment.keychain.genericPassword(service: defaultService, account: nil)) != nil
            }
            if present {
                return .found(DeepSeekMessage.detected)
            }
        } catch {
        }
        return .notFound(DeepSeekMessage.notInstalled)
    }
}
