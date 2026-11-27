import Foundation
import CupoCore

/// Reads the usage and credit of an OpenRouter API key. The key lives in the macOS keychain and is used for one request.
public struct OpenRouterProvider: UsageProvider {
    /// The agent kind this provider reads.
    public let kind: ProviderKind = .openRouter

    /// Creates the provider. It holds no state.
    public init() {}

    /// Found when an OpenRouter API key exists in the keychain (or an OpenCode key source). No request is made.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        await OpenRouterKey.detect(in: environment)
    }

    /// Reads the key's limit and the account's credit. Throws `ProviderError` for every failure.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let key = try await OpenRouterKey.read(for: account, in: environment)
        let keyResponse = try await OpenRouterRequest.sendKey(key: key, in: environment)
        let creditsResponse = try await OpenRouterRequest.sendCredits(key: key, in: environment)
        return try OpenRouterRequest.reading(keyResponse: keyResponse, creditsResponse: creditsResponse)
    }
}
