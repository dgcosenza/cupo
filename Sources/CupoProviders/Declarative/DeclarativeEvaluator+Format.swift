import Foundation
import CupoCore

extension DeclarativeEvaluator {
    static func renderText(_ value: FactValue) -> String? {
        switch value {
        case .text(let text):
            return text
        case .bool(let b):
            return b ? "true" : "false"
        case .number(let number):
            guard number.isFinite else { return nil }
            return trimTrailingZeros(numberString(number, maxFractionDigits: 340, grouping: false))
        }
    }

    static func renderNumber(_ value: FactValue) -> String? {
        guard case .number(let number) = value, number.isFinite else { return nil }
        return formatGrouped(number, minFractionDigits: 0, maxFractionDigits: 2)
    }

    static func renderCompact(_ value: FactValue) -> String? {
        guard case .number(let number) = value else { return nil }
        return compact(number)
    }

    static func renderPercent(_ value: FactValue) -> String? {
        guard case .number(let number) = value, number.isFinite,
              let rounded = Int(exactly: number.rounded()) else { return nil }
        return "\(rounded)%"
    }

    static func renderYesNo(_ value: FactValue) -> String? {
        guard case .bool(let b) = value else { return nil }
        return b ? "Yes" : "No"
    }

    static func renderCurrency(_ value: FactValue, currency: String?) -> String? {
        guard case .number(let number) = value, number.isFinite else { return nil }
        guard let currency, !currency.isEmpty else {
            return formatGrouped(number, minFractionDigits: 0, maxFractionDigits: 2)
        }

        let symbol = currencySymbol(currency)
        let absValue = abs(number)
        guard let formatted = formatGrouped(absValue, minFractionDigits: 2, maxFractionDigits: 2) else { return nil }
        let sign = number < 0 ? "-" : ""
        if let symbol {
            return "\(sign)\(symbol)\(formatted)"
        }
        return "\(sign)\(currency) \(formatted)"
    }

    private static func currencySymbol(_ code: String) -> String? {
        switch code {
        case "USD": return "$"
        case "EUR": return "€"
        case "CNY": return "¥"
        case "JPY": return "¥"
        case "GBP": return "£"
        default: return nil
        }
    }

    private static func formatGrouped(_ value: Double, minFractionDigits: Int, maxFractionDigits: Int) -> String? {
        guard value.isFinite else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.minimumFractionDigits = minFractionDigits
        formatter.maximumFractionDigits = maxFractionDigits
        formatter.maximumIntegerDigits = 340
        formatter.roundingMode = .halfEven
        if maxFractionDigits == 2, minFractionDigits == 0 {
            guard let text = formatter.string(from: NSNumber(value: value)) else { return nil }
            return text
        }
        return formatter.string(from: NSNumber(value: value))
    }

    private static func numberString(_ value: Double, maxFractionDigits: Int, grouping: Bool) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = grouping
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maxFractionDigits
        formatter.maximumIntegerDigits = 340
        formatter.roundingMode = .halfEven
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func trimTrailingZeros(_ text: String) -> String {
        guard text.contains(".") else { return text }
        var trimmed = text
        while trimmed.hasSuffix("0") { trimmed.removeLast() }
        if trimmed.hasSuffix(".") { trimmed.removeLast() }
        return trimmed
    }

    /// Schema compact number: three significant digits and a unit letter.
    static func compact(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let negative = value < 0
        let magnitude = abs(value)
        guard magnitude > 0 else { return "0" }
        let units: [(threshold: Double, suffix: String)] = [
            (1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "k"),
        ]
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.roundingMode = .halfEven

        var selectedIndex = units.firstIndex(where: { magnitude >= $0.threshold })
        while true {
            let scaled = selectedIndex.map { magnitude / units[$0].threshold } ?? magnitude
            let exponent = scaled > 0 ? Int(floor(log10(scaled))) : 0
            formatter.maximumFractionDigits = min(340, max(0, 2 - exponent))
            let text = formatter.string(from: NSNumber(value: scaled)) ?? String(scaled)
            guard let rounded = Double(text), rounded >= 1000 else {
                let suffix = selectedIndex.map { units[$0].suffix } ?? ""
                return (negative ? "-" : "") + text + suffix
            }

            if let currentIndex = selectedIndex, currentIndex > 0 {
                selectedIndex = currentIndex - 1
            } else if selectedIndex == nil, let kiloIndex = units.firstIndex(where: { $0.suffix == "k" }) {
                selectedIndex = kiloIndex
            } else {
                let suffix = selectedIndex.map { units[$0].suffix } ?? ""
                return (negative ? "-" : "") + text + suffix
            }
        }
    }
}
