import Foundation
import CupoCore

/// Reads the 5-hour and weekly usage windows of the Claude Code sign-in on this Mac.
public struct ClaudeCodeProvider: UsageProvider {
    public let kind: ProviderKind = .claudeCode

    /// Creates the provider. It holds no state, so one instance can serve every account.
    public init() {}

    /// Offline check: the keychain holds the Claude Code sign-in, or `~/.claude/.credentials.json` exists.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        await ClaudeCodeCredentialStore.detect(in: environment)
    }

    /// Fetches the account’s usage windows. Throws `ProviderError`, or `CancellationError` when the task is cancelled.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        do {
            return try await ClaudeCodeFetch.run(account: account, in: environment)
        } catch let error as ProviderError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // The capabilities are documented to throw only ProviderError, so anything else is a broken transport.
            throw ClaudeCodeFailure.connectionFailed
        }
    }
}
