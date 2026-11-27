import Foundation

/// The sentences, labels and titles Cupo shows for OpenCode. Each is built with `String(localized:)`, so a translation is
/// found by the sentence itself. Counts are passed in as text, so the locale never adds a grouping separator to them.
enum OpenCodeMessages {
    /// Failure, and the detection summary when it is missing: OpenCode's database does not exist.
    static let notInstalled = String(localized: "OpenCode has not stored any sessions on this Mac.")
    /// Detection summary: OpenCode's database exists in its default place.
    static let detected = String(localized: "OpenCode’s database was found on this Mac.")
    /// Failure: the database query could not run, or its answer is not the expected JSON.
    static let databaseUnreadable = String(localized: "OpenCode’s database could not be read.")
    /// Fact: OpenRouter refused the saved key.
    static let keyRejected = String(localized: "The saved key was rejected.")
    /// Fact: the OpenRouter key request failed, or its answer could not be read.
    static let keyUnreachable = String(localized: "Not reachable right now.")
    /// Fact value: a budget setting that is not a number of tokens.
    static let budgetUnreadable = String(localized: "Could not be read as a number of tokens.")

    /// Fact label: the OpenRouter key, when it could not be checked.
    static let openRouterLabel = String(localized: "OpenRouter")
    /// Fact label: the plan of the OpenRouter key.
    static let openRouterPlanLabel = String(localized: "OpenRouter plan")
    /// Fact value: the key belongs to OpenRouter's free tier.
    static let freeTier = String(localized: "Free tier")
    /// Fact value: the key belongs to a paid OpenRouter plan.
    static let paid = String(localized: "Paid")
    /// Fact label: the credit of the OpenRouter account.
    static let openRouterCreditLabel = String(localized: "OpenRouter credit")

    /// Fact label: the models used this week.
    static let modelsLabel = String(localized: "Models this week")
    /// Fact label: the newest rate-limit failure of OpenCode's free models.
    static let rateLimitLabel = String(localized: "Free-model limit")

    /// Fact label: the usage of the last five hours.
    static let lastFiveHours = String(localized: "Last 5 hours")
    /// Fact label: the usage since local midnight.
    static let today = String(localized: "Today")
    /// Fact label: the usage since the start of the week.
    static let thisWeek = String(localized: "This week")

    /// Window title: the daily requests of OpenRouter's free models.
    static let freeRequestsTitle = String(localized: "OpenRouter free requests")
    /// Window title: the spending limit of the OpenRouter key.
    static let openRouterBudgetTitle = String(localized: "OpenRouter budget")
    /// Window title and fact label: the daily token budget the user sets.
    static let dailyBudgetTitle = String(localized: "Daily token budget")
    /// Window title and fact label: the weekly token budget the user sets.
    static let weeklyBudgetTitle = String(localized: "Weekly token budget")

    /// Window note: the free requests left today, for example "38 of 50 requests left today".
    static func freeRequestsLeft(_ left: String, of limit: String) -> String {
        String(localized: "\(left) of \(limit) requests left today")
    }

    /// Window note: the dollars left of a spending limit, for example "$13.75 of $20.00 left".
    static func dollarsLeft(_ left: String, of limit: String) -> String {
        String(localized: "\(left) of \(limit) left")
    }

    /// Fact value: a token count alone, for example "4.3M tokens".
    static func tokenTotal(_ tokens: String) -> String {
        String(localized: "\(tokens) tokens")
    }

    /// Fact value: a token count and a cost, for example "4.3M tokens · $1.37".
    static func tokenTotalWithCost(_ tokens: String, _ cost: String) -> String {
        String(localized: "\(tokens) tokens · \(cost)")
    }

    /// Fact value: the credit left when the account has no credit loaded, for example "$0.00 left".
    static func creditLeft(_ amount: String) -> String {
        String(localized: "\(amount) left")
    }

    /// Fact value: the models of the week with a count of the ones not shown, for example "a, b, c and 2 more".
    static func modelsAndMore(_ names: String, _ more: String) -> String {
        String(localized: "\(names) and \(more) more")
    }

    /// Fact value: when the free models last failed on a rate limit, for example "Hit 4h 05m ago".
    static func rateLimitHit(_ ago: String) -> String {
        String(localized: "Hit \(ago) ago")
    }

    /// Fact value: when and where the free models last failed on a rate limit, for example "Hit 4h 05m ago · mimo-v2.6-flash-free".
    static func rateLimitHitWithModel(_ ago: String, _ model: String) -> String {
        String(localized: "Hit \(ago) ago · \(model)")
    }
}
