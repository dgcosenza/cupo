import Foundation
import CupoCore

/// The facts of a billing document: the share of each Grok product, and whether the billing is shared.
enum GrokBuildProductUsage {
    /// The facts in display order. A fact with nothing to say is omitted.
    static func facts(from config: JSONValue) -> [UsageFact] {
        var facts: [UsageFact] = []
        if let summary = summary(of: config["productUsage"]) {
            facts.append(UsageFact(label: String(localized: "Usage by product"), value: summary))
        }
        if config["isUnifiedBillingUser"].boolValue == true {
            facts.append(UsageFact(
                label: String(localized: "Billing"),
                value: String(localized: "Shared with your other Grok products")
            ))
        }
        return facts
    }

    /// The products with a positive share, highest first, as `Grok Build 98% · Grok Tasks 2%`. `nil` when none qualifies.
    static func summary(of usage: JSONValue) -> String? {
        let shares = (usage.arrayValue ?? []).compactMap(share(of:))
        // Equal shares keep the order the service sent them in, so the text never depends on sort stability.
        let ordered = shares.enumerated().sorted { lhs, rhs in
            if lhs.element.percent != rhs.element.percent {
                return lhs.element.percent > rhs.element.percent
            }
            return lhs.offset < rhs.offset
        }
        guard !ordered.isEmpty else { return nil }
        return ordered
            .map { "\($0.element.name) \(percentText($0.element.percent))" }
            .joined(separator: " · ")
    }

    /// Splits a product identifier at its capital letters: `GrokBuild` becomes `Grok Build`, and `CLIBuild` becomes `CLI Build`.
    static func displayName(_ product: String) -> String {
        let characters = Array(product)
        var result = ""
        for (index, character) in characters.enumerated() {
            if index > 0, character.isUppercase, startsWord(at: index, in: characters) {
                result.append(" ")
            }
            result.append(character)
        }
        return result
    }

    /// The share without decimals. A positive share that rounds to zero reads as `<1%`, so it never looks unused.
    static func percentText(_ percent: Double) -> String {
        let clamped = min(max(percent, 0), 100)
        let rounded = Int(clamped.rounded())
        if rounded == 0 && clamped > 0 {
            return "<1%"
        }
        return "\(rounded)%"
    }

    /// The product’s display name and share. `nil` when the product has no name, no numeric share, or a share of zero or less.
    private static func share(of item: JSONValue) -> Share? {
        guard let product = item["product"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !product.isEmpty,
              let percent = item["usagePercent"].doubleValue,
              percent > 0 else {
            return nil
        }
        // A share cannot exceed the whole, so a larger value is shown as 100%.
        return Share(name: displayName(product), percent: min(percent, 100))
    }

    /// `true` when the capital at `index` starts a word: it follows a lower-case letter or a digit, or it ends a run of capitals before a lower-case letter.
    private static func startsWord(at index: Int, in characters: [Character]) -> Bool {
        let before = characters[index - 1]
        if before.isLowercase || before.isNumber {
            return true
        }
        guard before.isUppercase, index + 1 < characters.count else {
            return false
        }
        return characters[index + 1].isLowercase
    }

    private struct Share {
        var name: String
        var percent: Double
    }
}
