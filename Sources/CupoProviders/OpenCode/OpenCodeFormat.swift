import Foundation

/// The number formats of OpenCode's facts and notes. Both always use a period as the decimal separator, whatever the locale.
enum OpenCodeFormat {
    /// Dollars with two decimals, such as `$13.75`. A negative or non-finite amount reads as `$0.00`.
    static func dollars(_ amount: Double) -> String {
        let value = amount.isFinite ? max(0, amount) : 0
        return "$" + String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// A whole count, such as `50`, without a grouping separator. The value is clamped, so a huge figure cannot trap,
    /// and a value that is not a number reads as zero, because `Int` cannot hold it.
    static func count(_ value: Double) -> String {
        let number = value.isNaN ? 0 : value
        return String(Int(min(max(number.rounded(), 0), 1e15)))
    }
}
