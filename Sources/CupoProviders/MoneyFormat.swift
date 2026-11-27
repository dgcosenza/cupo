import Foundation

/// Shared money formatting for the API-key providers. Amounts render with two decimals and the sign before the
/// currency symbol, so a negative value reads `-$5.00` rather than `$-5.00`.
enum MoneyFormat {
    /// Formats a USD amount, for example `$5.00` or `-$5.00`.
    static func dollars(_ amount: Double) -> String {
        money(amount, symbol: "$")
    }

    /// Formats an amount in the currency named by `currency`, using the symbol that currency maps to.
    static func money(_ amount: Double, currency: String) -> String {
        money(amount, symbol: symbol(for: currency))
    }

    /// Formats a plain decimal amount with no currency symbol, for example `5.00` or `-5.00`.
    static func amount(_ value: Double) -> String {
        money(value, symbol: nil)
    }

    /// The symbol for a currency code. Unknown codes render as the code followed by a space.
    static func symbol(for currency: String) -> String {
        switch currency.uppercased() {
        case "USD": return "$"
        case "CNY": return "¥"
        case "EUR": return "€"
        case "GBP": return "£"
        case "JPY": return "¥"
        default: return currency.uppercased() + " "
        }
    }

    private static func money(_ amount: Double, symbol: String?) -> String {
        let value = amount.isFinite ? amount : 0
        let formatted = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), abs(value))
        let sign = value < 0 && formatted != "0.00" ? "-" : ""
        if let symbol {
            return sign + symbol + formatted
        }
        return sign + formatted
    }
}
