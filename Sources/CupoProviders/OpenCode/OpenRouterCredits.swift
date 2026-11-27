import Foundation
import CupoCore

/// The credit of an OpenRouter account, as its credits endpoint reports it.
struct OpenRouterCredits: Equatable {
    /// The credit bought for the account, in dollars.
    var totalCreditsUSD: Double
    /// The credit spent from the account, in dollars.
    var totalUsageUSD: Double

    /// The credit left, in dollars, never below zero.
    var remainingUSD: Double { max(0, totalCreditsUSD - totalUsageUSD) }

    /// Reads the body of a credits answer. `nil` when the body is not JSON or its `data` object lacks either figure.
    init?(body: Data) {
        guard let root = try? JSONValue.parse(body) else { return nil }
        let data = root["data"]
        guard let total = data["total_credits"].doubleValue, let usage = data["total_usage"].doubleValue else { return nil }
        totalCreditsUSD = total
        totalUsageUSD = usage
    }
}
