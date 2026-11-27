import Foundation
import CupoCore

/// One allowance of a Copilot plan, as its entry in `quota_snapshots` describes it. Every figure is read tolerantly: a
/// figure that is not a number counts as missing, and a field this build does not know is ignored.
struct GitHubCopilotAllowance: Equatable {
    /// The key of the entry, such as `chat`. It is also the id of the window that shows the allowance.
    let key: String
    /// `true` when the plan does not limit this allowance.
    let unlimited: Bool
    /// `false` only when the entry says the plan has no quota for it. An entry without the flag counts as having quota.
    let hasQuota: Bool
    /// The allowance of the period, when the answer gives a number.
    let entitlement: Double?
    /// The amount left in the period, when the answer gives a number.
    let remaining: Double?
    /// The percentage left, when the answer gives a number.
    let percentRemaining: Double?

    /// The allowances whose windows come first, in this order. The other allowances follow, sorted by key.
    static let knownOrder = ["premium_interactions", "chat", "completions"]

    /// Reads the entry `entry` of `quota_snapshots`, stored under `key`.
    init(key: String, entry: JSONValue) {
        self.key = key
        unlimited = entry["unlimited"].boolValue == true
        hasQuota = entry["has_quota"].boolValue != false
        entitlement = GitHubCopilotAllowance.figure(entry["entitlement"])
        remaining = GitHubCopilotAllowance.figure(entry["remaining"])
        percentRemaining = GitHubCopilotAllowance.figure(entry["percent_remaining"])
    }

    /// `true` when the allowance limits something: the plan does not make it unlimited, it has quota, and its entitlement
    /// is above zero. Only such an allowance becomes a window.
    var limits: Bool {
        !unlimited && hasQuota && (entitlement ?? 0) > 0
    }

    /// The share of the allowance that is used: from the percentage left when the answer gives one, otherwise from the
    /// remaining amount and the entitlement. `nil` when neither is known. `QuotaWindow` clamps the result to `0...1`.
    var usedFraction: Double? {
        if let percentRemaining {
            return 1 - percentRemaining / 100
        }
        guard let remaining, let entitlement, entitlement > 0 else {
            return nil
        }
        return 1 - remaining / entitlement
    }

    /// The note that says how much is left, such as "125 of 200 left". `nil` when the answer gives no remaining amount.
    /// The amount is kept between zero and the entitlement, both are rounded to whole numbers, and neither is grouped.
    var note: String? {
        guard let remaining, let entitlement, entitlement > 0 else {
            return nil
        }
        let left = min(max(remaining, 0), entitlement).rounded()
        let total = entitlement.rounded()
        guard let leftCount = Int(exactly: left), let totalCount = Int(exactly: total) else {
            return nil
        }
        return String(localized: "\(String(leftCount)) of \(String(totalCount)) left")
    }

    /// The window title: the name of a known allowance, or the key in title case for an allowance this build does not know.
    var title: String {
        switch key {
        case "premium_interactions": return String(localized: "Premium requests")
        case "chat": return String(localized: "Chat messages")
        case "completions": return String(localized: "Completions")
        default: return GitHubCopilotAllowance.titleFromKey(key)
        }
    }

    /// The key in title case, with `_`, `-` and spaces as word breaks: `code_review` becomes `Code Review`. A key without
    /// a letter has no name to show, so it is titled "Unnamed allowance".
    static func titleFromKey(_ key: String) -> String {
        guard key.contains(where: \.isLetter) else {
            return String(localized: "Unnamed allowance")
        }
        return key.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " })
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
    }

    /// A figure as a finite number, read from a JSON number or from text. Anything else is missing.
    static func figure(_ value: JSONValue) -> Double? {
        guard let number = value.doubleValue, number.isFinite else {
            return nil
        }
        return number
    }

    /// The monthly window that shows `allowance`, renewing with `reset`. `nil` when the allowance limits nothing, and also
    /// when the answer gives no usage figure for it: a provider reports a window only with a current reading, never as zero.
    static func window(for allowance: GitHubCopilotAllowance, reset: GitHubCopilotReset) -> QuotaWindow? {
        guard allowance.limits, let used = allowance.usedFraction else {
            return nil
        }
        return QuotaWindow(
            id: allowance.key,
            kind: .monthly,
            title: allowance.title,
            usedFraction: used,
            resetsAt: reset.resetsAt,
            duration: reset.duration,
            note: allowance.note
        )
    }
}
