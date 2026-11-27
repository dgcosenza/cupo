import Foundation
import CupoCore

/// Moonshot AI (Kimi platform) balance, read from its documented API with a key kept in the macOS keychain.
/// This provider is experimental: the endpoint and mapping may change until confirmed against a real account.
public struct MoonshotProvider: UsageProvider {
    /// The agent kind this provider reads.
    public let kind: ProviderKind = .moonshot

    /// Creates the provider. It holds no state, so one instance serves every account.
    public init() {}

    /// Found when the keychain holds a Moonshot API key. Offline and cheap: it checks presence and never makes a request.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        if await MoonshotKey.exists(service: MoonshotMessage.defaultKeychainService, in: environment) {
            return .found(MoonshotMessage.detected)
        }
        return .notFound(MoonshotMessage.needsSetup)
    }

    /// Reads the account’s balance. Throws `ProviderError` for every failure; a cancelled task is rethrown unchanged.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        do {
            guard let key = try await MoonshotKey.read(for: account, in: environment) else {
                throw ProviderError.notInstalled(MoonshotMessage.needsSetup)
            }
            let response = try await MoonshotRequest.send(key: key, in: environment)
            return try MoonshotRequest.reading(for: response)
        } catch let error as ProviderError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ProviderError.invalidResponse(MoonshotMessage.unreadable)
        }
    }
}
