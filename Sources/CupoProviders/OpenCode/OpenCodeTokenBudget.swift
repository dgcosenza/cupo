import Foundation

/// Reads a token budget the user typed: a number with an optional `k`, `M` or `B` suffix, such as `250k`, `5M` or `1.5m`.
enum OpenCodeTokenBudget {
    /// What a budget setting means: no budget (unset, or zero), a positive number of tokens, or text that is not a number.
    enum Reading: Equatable {
        case noBudget
        case tokens(Int)
        case unreadable
    }

    /// The largest count a budget may name. It keeps every later sum far from the limits of `Int`.
    static let maximumTokens = 9e15

    /// Reads a setting. A missing or blank setting and a zero budget both mean that no budget is set.
    static func reading(_ setting: String?) -> Reading {
        guard let setting else { return .noBudget }
        guard let count = parse(setting) else { return .unreadable }
        return count > 0 ? .tokens(count) : .noBudget
    }

    /// The number of tokens that `text` names, rounded to a whole token, or `nil` when it names none. Spaces, commas and
    /// underscores are ignored, and the suffix letter is read in either case. A sign is not part of the form.
    static func parse(_ text: String) -> Int? {
        var body = text.filter { !$0.isWhitespace && $0 != "," && $0 != "_" }
        var factor = 1.0
        if let last = body.last, let scale = suffixFactors[String(last).lowercased()] {
            factor = scale
            body.removeLast()
        }
        guard isDecimal(body), let number = Double(body) else { return nil }
        let tokens = (number * factor).rounded()
        guard tokens.isFinite, tokens <= maximumTokens else { return nil }
        return Int(tokens)
    }

    private static let suffixFactors: [String: Double] = ["k": 1e3, "m": 1e6, "b": 1e9]

    /// `true` for digits with at most one period, with at least one digit and no period at the end.
    private static func isDecimal(_ text: String) -> Bool {
        var digits = 0
        var periods = 0
        for character in text {
            switch character {
            case "0"..."9":
                digits += 1
            case ".":
                periods += 1
            default:
                return false
            }
        }
        return digits > 0 && periods <= 1 && !text.hasSuffix(".")
    }
}
