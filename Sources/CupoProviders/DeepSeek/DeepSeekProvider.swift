import Foundation
import CupoCore

/// Reads the balance of a DeepSeek API account.
public struct DeepSeekProvider: UsageProvider {
    /// The agent kind this provider reads.
    public let kind: ProviderKind = .deepSeek

    /// Creates the provider. It holds no state.
    public init() {}

    /// Found when a DeepSeek API key exists in the keychain. No request is made.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        await DeepSeekKey.detect(in: environment)
    }

    /// Reads the account balance. Throws `ProviderError` for every failure.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let key = try await DeepSeekKey.read(for: account, in: environment)
        let response = try await DeepSeekRequest.send(key: key, in: environment)
        return try DeepSeekRequest.reading(for: response)
    }
}
