import Foundation
import CupoCore

/// Reads what OpenCode, the command-line agent, recorded on this Mac: the tokens and cost of its sessions, the models it
/// used, the allowance and credit of the OpenRouter key it runs with, the rate-limit failures of its free models, and the
/// daily or weekly token budgets the user sets. OpenCode has no windows of its own.
public struct OpenCodeProvider: UsageProvider {
    /// The agent kind this provider reads.
    public let kind: ProviderKind = .openCode

    /// The calendar that decides where a day and a week begin.
    private let calendar: Calendar

    /// Creates the provider. The calendar defines "today" and "this week"; tests pin it, and the app uses the current one.
    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Found when OpenCode's database exists in its default place. Offline: it reads no table and runs no tool.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        guard environment.files.fileExists(at: OpenCodePaths.defaultDatabase(in: environment)) else {
            return .notFound(OpenCodeMessages.notInstalled)
        }
        return .found(OpenCodeMessages.detected)
    }

    /// Reads the account's usage from its database and, when a key is saved, from OpenRouter; throws only `ProviderError` and `CancellationError`.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        try await OpenCodeFetch.reading(for: account, calendar: calendar, in: environment)
    }
}
