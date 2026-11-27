import Foundation
import CupoCore

/// Reads Antigravity usage from the official CLI’s print-mode `/usage` query. Cupo never reads Antigravity’s sign-in token.
public struct AntigravityProvider: UsageProvider {
    /// The agent kind this provider reads.
    public let kind: ProviderKind = .antigravity

    /// Creates the provider. It holds no state.
    public init() {}

    /// Checks that the `agy` executable can be located. The CLI is not launched.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        if environment.processes.locate(AntigravityCommand.toolName) != nil {
            return .found(AntigravityMessages.detected)
        }
        return .notFound(AntigravityMessages.notInstalled)
    }

    /// Runs `agy -p /usage --output-format json` for the account and maps its quota groups to windows.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let executable = try AntigravityCommand.executable(for: account, in: environment)
        let output = try await AntigravityCommand.run(executable, in: environment)
        let document = try AntigravityOutputParser.usageDocument(from: output)
        return try AntigravityUsageMapper.reading(from: document, now: environment.now())
    }
}
