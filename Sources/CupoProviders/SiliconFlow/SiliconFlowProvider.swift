import Foundation
import CupoCore

/// SiliconFlow balance and account status, read from its documented API with a key kept in the macOS keychain.
/// This provider is experimental: the endpoint and mapping may change until confirmed against a real account.
public struct SiliconFlowProvider: UsageProvider {
    /// The agent kind this provider reads.
    public let kind: ProviderKind = .siliconFlow

    /// Creates the provider. It holds no state, so one instance serves every account.
    public init() {}

    /// Found when the keychain holds a SiliconFlow API key. Offline and cheap: it checks presence and never makes a request.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        if await SiliconFlowKey.exists(service: SiliconFlowMessage.defaultKeychainService, in: environment) {
            return .found(SiliconFlowMessage.detected)
        }
        return .notFound(SiliconFlowMessage.needsSetup)
    }

    /// Reads the account’s balance and status. Throws `ProviderError` for every failure; a cancelled task is rethrown unchanged.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        do {
            guard let key = try await SiliconFlowKey.read(for: account, in: environment) else {
                throw ProviderError.notInstalled(SiliconFlowMessage.needsSetup)
            }
            let response = try await SiliconFlowRequest.send(key: key, in: environment)
            return try SiliconFlowRequest.reading(for: response)
        } catch let error as ProviderError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ProviderError.invalidResponse(SiliconFlowMessage.unreadable)
        }
    }
}
