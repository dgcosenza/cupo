import Foundation
import CupoCore

/// The facts of OpenCode's reading, in display order: the usage of each period, the models of the week, the OpenRouter
/// plan or failure and credit, the newest rate-limit failure, and the budget texts that cannot be read.
enum OpenCodeFacts {
    /// The usage of the last five hours, of today and of this week.
    static func usage(_ totals: OpenCodeTotals) -> [UsageFact] {
        [
            UsageFact(label: OpenCodeMessages.lastFiveHours, value: usageValue(totals.fiveHours)),
            UsageFact(label: OpenCodeMessages.today, value: usageValue(totals.today)),
            UsageFact(label: OpenCodeMessages.thisWeek, value: usageValue(totals.week)),
        ]
    }

    /// The value of one period: its tokens, and its cost when the cost is above zero.
    static func usageValue(_ span: OpenCodeSpan) -> String {
        let tokens = TokenFormatter.string(span.tokens)
        guard span.cost > 0 else {
            return OpenCodeMessages.tokenTotal(tokens)
        }
        return OpenCodeMessages.tokenTotalWithCost(tokens, OpenCodeFormat.dollars(span.cost))
    }

    /// The fact of the models used this week, nothing when the database holds no model figures. Up to `modelLimit` names
    /// are shown and the rest are counted.
    static func models(_ models: [OpenCodeModelUse]) -> [UsageFact] {
        guard !models.isEmpty else { return [] }
        let shown = models.prefix(modelLimit).map(modelName)
        let value = shown.count < models.count
            ? OpenCodeMessages.modelsAndMore(shown.joined(separator: ", "), OpenCodeFormat.count(Double(models.count - shown.count)))
            : shown.joined(separator: ", ")
        return [UsageFact(label: OpenCodeMessages.modelsLabel, value: value)]
    }

    /// The most model names the fact shows; the rest are counted.
    static let modelLimit = 3

    /// The name of one model: its identifier, or its provider and identifier when the provider is not OpenCode itself.
    static func modelName(_ model: OpenCodeModelUse) -> String {
        guard let provider = model.providerID, provider != "opencode" else { return model.modelID }
        return "\(provider)/\(model.modelID)"
    }

    /// The fact of the OpenRouter key: its plan when the key answered, otherwise the rejection or the failure. Nothing without a key.
    static func openRouter(_ answer: OpenRouterAnswer?) -> [UsageFact] {
        switch answer {
        case .allowance(let allowance, _)?:
            guard let isFree = allowance.isFreeTier else { return [] }
            let plan = isFree ? OpenCodeMessages.freeTier : OpenCodeMessages.paid
            return [UsageFact(label: OpenCodeMessages.openRouterPlanLabel, value: plan)]
        case .rejected?:
            return [UsageFact(label: OpenCodeMessages.openRouterLabel, value: OpenCodeMessages.keyRejected)]
        case .unreachable?:
            return [UsageFact(label: OpenCodeMessages.openRouterLabel, value: OpenCodeMessages.keyUnreachable)]
        case nil:
            return []
        }
    }

    /// The fact of the OpenRouter account's credit, nothing when the credits request did not answer. An account with no
    /// credit loaded shows the amount left alone, and an account with credit shows it of the credit loaded.
    static func credits(_ answer: OpenRouterAnswer?) -> [UsageFact] {
        guard let answer, case .allowance(_, credits: let credits) = answer, let credits else { return [] }
        let left = OpenCodeFormat.dollars(credits.remainingUSD)
        let value = credits.totalCreditsUSD > 0
            ? OpenCodeMessages.dollarsLeft(left, of: OpenCodeFormat.dollars(credits.totalCreditsUSD))
            : OpenCodeMessages.creditLeft(left)
        return [UsageFact(label: OpenCodeMessages.openRouterCreditLabel, value: value)]
    }

    /// The fact of the newest rate-limit failure, nothing when there is none within the last day. OpenCode reports no
    /// quota for its free models, so this is the only trace of a limit that the windows cannot show.
    static func rateLimit(_ limit: OpenCodeRateLimit?, now: Date) -> [UsageFact] {
        guard let limit else { return [] }
        let age = now.timeIntervalSince(limit.date)
        guard age >= 1, age <= OpenCodeLog.factWindow else { return [] }
        let ago = CountdownFormatter.string(from: limit.date, to: now)
        let value = limit.modelID.map { OpenCodeMessages.rateLimitHitWithModel(ago, $0) }
            ?? OpenCodeMessages.rateLimitHit(ago)
        return [UsageFact(label: OpenCodeMessages.rateLimitLabel, value: value)]
    }

    /// One fact for each daily or weekly budget text that cannot be read as a number of tokens.
    static func unreadableBudgets(daily: OpenCodeTokenBudget.Reading, weekly: OpenCodeTokenBudget.Reading) -> [UsageFact] {
        var facts: [UsageFact] = []
        if daily == .unreadable {
            facts.append(UsageFact(label: OpenCodeMessages.dailyBudgetTitle, value: OpenCodeMessages.budgetUnreadable))
        }
        if weekly == .unreadable {
            facts.append(UsageFact(label: OpenCodeMessages.weeklyBudgetTitle, value: OpenCodeMessages.budgetUnreadable))
        }
        return facts
    }
}
