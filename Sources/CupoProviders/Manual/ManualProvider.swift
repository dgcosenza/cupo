import Foundation
import CupoCore

/// Reports the windows of a custom agent that the user enters by hand.
///
/// Nothing is requested, read or launched: the reading is computed from the account’s own windows at the
/// environment’s current time.
public struct ManualProvider: UsageProvider {
    /// The agent kind this provider reads: `manual`.
    public let kind: ProviderKind = .manual

    /// Creates the provider. It holds no state, so one instance can serve every account.
    public init() {}

    /// Always reports "not found", because a custom agent is added by hand and never detected on this Mac.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        .notFound(String(localized: "Custom agents are added by hand."))
    }

    /// The account’s windows at the current time. Throws `ProviderError.unavailable` when no window was added.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        try ManualUsageMapper.reading(for: account, now: environment.now())
    }
}
