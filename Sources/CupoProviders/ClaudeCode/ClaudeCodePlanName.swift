import Foundation

/// The plan name shown for a Claude sign-in, from its `subscriptionType` and `rateLimitTier`.
enum ClaudeCodePlanName {
    /// `nil` when the sign-in names no subscription. Unknown subscriptions are shown with their first letter capitalized.
    static func make(subscriptionType: String?, rateLimitTier: String?) -> String? {
        guard let subscription = ClaudeCodeText.nonBlank(subscriptionType) else {
            return nil
        }
        switch subscription.lowercased() {
        case "pro": return "Pro"
        case "max": return maxPlanName(rateLimitTier: rateLimitTier)
        case "team": return "Team"
        case "enterprise": return "Enterprise"
        case "free": return "Free"
        default: return ClaudeCodeText.capitalizingFirst(subscription)
        }
    }

    /// Max plans carry their multiplier in the rate-limit tier, for example `default_claude_max_5x`.
    private static func maxPlanName(rateLimitTier: String?) -> String {
        let tier = (ClaudeCodeText.nonBlank(rateLimitTier) ?? "").lowercased()
        if tier.contains("20x") {
            return "Max 20×"
        }
        if tier.contains("5x") {
            return "Max 5×"
        }
        return "Max"
    }
}
