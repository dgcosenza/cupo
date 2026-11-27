import Foundation
import CupoCore

/// The allowance of an OpenRouter key, as its key endpoint reports it. A figure that is missing or unreadable is `nil`,
/// and the window or fact that needs it is left out.
struct OpenRouterAllowance: Equatable {
    /// The requests that OpenRouter's free models allow each day.
    struct FreeRequests: Equatable {
        /// The requests made today.
        var used: Double?
        /// The requests allowed each day. A window is shown only when it is above zero.
        var limit: Double
        /// The requests still allowed today.
        var remaining: Double?
    }

    /// The spending limit of the key.
    struct Budget: Equatable {
        /// The amount the limit allows, in dollars.
        var limitUSD: Double
        /// The amount spent in the current period, in dollars.
        var spendUSD: Double?
        /// The amount still available, in dollars.
        var remainingUSD: Double?
        /// How often the limit resets: `daily`, `weekly` or `monthly`, or another value.
        var resetInterval: String?
        /// When the current period ends.
        var resetsAt: Date?
    }

    /// The free-model requests, when the answer reports them.
    var freeRequests: FreeRequests?
    /// The spending limit, when the answer reports one.
    var budget: Budget?
    /// `true` for OpenRouter's free tier, `false` for a paid plan, and `nil` when the answer does not say.
    var isFreeTier: Bool?

    /// Reads the `data` object of a key answer. `nil` when the body is not JSON or has no `data` object.
    init?(body: Data) {
        guard let root = try? JSONValue.parse(body), root["data"].objectValue != nil else { return nil }
        let data = root["data"]
        freeRequests = Self.freeRequests(in: data["free_model_daily_requests"])
        budget = Self.budget(in: data["effective_budget"])
        isFreeTier = data["is_free_tier"].boolValue
    }

    /// The free-request figures, or `nil` when the limit is missing or unreadable.
    private static func freeRequests(in value: JSONValue) -> FreeRequests? {
        guard let limit = value["limit"].doubleValue else { return nil }
        return FreeRequests(
            used: value["used"].doubleValue,
            limit: limit,
            remaining: value["remaining"].doubleValue
        )
    }

    /// The spending figures, or `nil` when the limit is missing or unreadable.
    private static func budget(in value: JSONValue) -> Budget? {
        guard let limit = value["limit_usd"].doubleValue else { return nil }
        return Budget(
            limitUSD: limit,
            spendUSD: value["spend_usd"].doubleValue,
            remainingUSD: value["remaining_usd"].doubleValue,
            resetInterval: value["reset_interval"].nonBlankText,
            resetsAt: FlexibleDateParser.date(from: value["resets_at"])
        )
    }
}
