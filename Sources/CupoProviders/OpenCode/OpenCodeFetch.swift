import Foundation
import CupoCore

/// The fetch flow: check the database, read its usage, ask OpenRouter about a saved key, read the log, and compose the
/// reading.
enum OpenCodeFetch {
    /// The account's reading. A missing database fails the reading; a failed OpenRouter request and a log that cannot be
    /// read only add or leave out a fact.
    static func reading(for account: AgentAccount, calendar: Calendar, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let database = OpenCodePaths.database(for: account, in: environment)
        guard environment.files.fileExists(at: database) else {
            throw ProviderError.notInstalled(OpenCodeMessages.notInstalled)
        }
        let periods = OpenCodePeriods(now: environment.now(), calendar: calendar)
        let totals = try await OpenCodeDatabase.totals(at: database, periods: periods, in: environment)
        let openRouter = try await openRouterAnswer(for: account, in: environment)
        let rateLimit = OpenCodeLog.newestRateLimit(at: OpenCodePaths.log(for: account, in: environment), in: environment)
        return OpenCodeReading.make(
            totals: totals,
            openRouter: openRouter,
            rateLimit: rateLimit,
            dailyBudget: OpenCodeTokenBudget.reading(account.setting(ProviderSettingKey.dailyTokenBudget)),
            weeklyBudget: OpenCodeTokenBudget.reading(account.setting(ProviderSettingKey.weeklyTokenBudget)),
            periods: periods
        )
    }

    /// The answer of OpenRouter for the saved key, or `nil` when no key is saved. The key is a local value of this call.
    private static func openRouterAnswer(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> OpenRouterAnswer? {
        guard let key = OpenCodeKeySource.openRouterKey(for: account, in: environment) else {
            return nil
        }
        return try await OpenRouterKeyCheck.answer(key: key, in: environment)
    }
}
