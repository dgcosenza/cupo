#if DEBUG
import Foundation

/// The rule that reads a clock time for its AM or PM marker. The 12-hour clock writes the marker and the 24-hour clock does
/// not. The markers are the ones the locale writes, so an English and a Spanish 12-hour clock both count.
enum SelfTestClock {
    /// The AM and PM markers that `locale` writes, such as "AM" and "PM" in English for the United States.
    static func markers(for locale: Locale) -> [String] {
        let formatter = DateFormatter()
        formatter.locale = locale
        return [formatter.amSymbol, formatter.pmSymbol].compactMap { $0 }.filter { !$0.isEmpty }
    }

    /// `true` when `text` contains one of `markers` as a word of its own. A letter-run that merely contains the marker's
    /// letters, such as a word ending in "am", does not count.
    static func hasMarker(_ text: String, markers: [String]) -> Bool {
        markers.contains { marker in
            let pattern = "(?<!\\p{L})" + NSRegularExpression.escapedPattern(for: marker) + "(?!\\p{L})"
            guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return false
            }
            return expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }
}
#endif
