import Foundation
import CupoCore

/// Maps the body of `GET https://chatgpt.com/backend-api/wham/usage` (HTTP 200) to a `ProviderReading`.
enum CodexUsageMapper {
    /// - Parameter now: The instant that `reset_after_seconds` counts from when a window gives no `reset_at`.
    static func reading(fromUsageBody body: Data, now: Date) throws -> ProviderReading {
        let document = try CodexMappingSupport.parseObject(body)
        let rateLimit = document["rate_limit"]
        let windows = CodexWindowClassifier.windows(
            primary: report(rateLimit["primary_window"], now: now),
            secondary: report(rateLimit["secondary_window"], now: now),
            now: now
        )
        guard !windows.isEmpty else {
            throw ProviderError.unavailable(CodexMessage.noLimits)
        }
        return ProviderReading(
            windows: windows,
            planName: CodexMappingSupport.planName(document["plan_type"]),
            accountLabel: CodexMappingSupport.nonEmptyText(document["email"]),
            facts: facts(from: document),
            source: .liveAPI
        )
    }

    /// A window object with a numeric `used_percent`. `reset_at` (Unix seconds) wins over `now + reset_after_seconds`.
    private static func report(_ window: JSONValue, now: Date) -> CodexWindowReport? {
        guard let usedPercent = window["used_percent"].doubleValue else { return nil }
        let resetsAt = CodexMappingSupport.resetDate(window["reset_at"])
            ?? window["reset_after_seconds"].doubleValue.map { now.addingTimeInterval($0) }
        return CodexWindowReport(
            usedPercent: usedPercent,
            lengthSeconds: CodexMappingSupport.positiveNumber(window["limit_window_seconds"]),
            resetsAt: resetsAt
        )
    }

    /// Reset credits first, then credits. A missing or empty field simply yields no fact.
    private static func facts(from document: JSONValue) -> [UsageFact] {
        var facts: [UsageFact] = []
        if let resets = CodexMappingSupport.resetsAvailableFact(document["rate_limit_reset_credits"]["available_count"]) {
            facts.append(resets)
        }
        let credits = document["credits"]
        if credits["unlimited"].boolValue == true {
            facts.append(UsageFact(label: String(localized: "Credits"), value: String(localized: "Unlimited")))
        } else if credits["has_credits"].boolValue == true, let balance = balanceText(credits["balance"]) {
            facts.append(UsageFact(label: String(localized: "Credits"), value: balance))
        }
        return facts
    }

    /// The balance as text. The service sends it as a string; a JSON number is accepted too.
    private static func balanceText(_ balance: JSONValue) -> String? {
        if let text = CodexMappingSupport.nonEmptyText(balance) {
            return text
        }
        if case .number(let number) = balance, number.isFinite {
            return CodexMappingSupport.formatted(number)
        }
        return nil
    }
}
