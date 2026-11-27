import Foundation

/// Reads the timestamps providers send: ISO 8601 text, or Unix time in seconds or milliseconds.
///
/// ISO 8601 is parsed by hand rather than with `ISO8601DateFormatter`, whose
/// fractional-second handling rejects several digit counts providers actually send.
public enum FlexibleDateParser {
    /// ISO 8601 with or without fractional seconds (1–9 digits), with `Z` or a numeric offset.
    /// Returns `nil` for anything else, including a timestamp without an offset.
    public static func parse(_ string: String) -> Date? {
        var reader = DateTextReader(string.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let year = reader.digits(4), reader.consume("-"),
              let month = reader.digits(2), reader.consume("-"),
              let day = reader.digits(2), reader.consumeAny(of: "Tt"),
              let hour = reader.digits(2), reader.consume(":"),
              let minute = reader.digits(2), reader.consume(":"),
              let second = reader.digits(2) else {
            return nil
        }
        var fraction = 0.0
        if reader.consume(".") {
            guard let digits = reader.fractionDigits() else { return nil }
            fraction = Double(digits.value) / pow(10, Double(digits.count))
        }
        guard let offsetSeconds = readOffset(&reader), reader.isAtEnd else { return nil }
        guard (1...12).contains(month), (1...daysIn(month: month, year: year)).contains(day),
              (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else {
            return nil
        }
        let localSeconds = daysFromCivil(year: year, month: month, day: day) * 86_400
            + hour * 3_600 + minute * 60 + second
        return Date(timeIntervalSince1970: Double(localSeconds - offsetSeconds) + fraction)
    }

    /// A string is parsed as ISO 8601. A number is Unix seconds below 100 000 000 000 and Unix milliseconds otherwise.
    public static func date(from value: JSONValue) -> Date? {
        switch value {
        case .string(let text):
            return parse(text)
        case .number(let number):
            guard number.isFinite else { return nil }
            return Date(timeIntervalSince1970: number < 100_000_000_000 ? number : number / 1_000)
        default:
            return nil
        }
    }

    /// Reads `Z`, `±HH:MM`, `±HHMM` or `±HH` and returns the offset in seconds. `nil` when absent or malformed.
    private static func readOffset(_ reader: inout DateTextReader) -> Int? {
        if reader.consumeAny(of: "Zz") { return 0 }
        let sign: Int
        if reader.consumeAny(of: "+") {
            sign = 1
        } else if reader.consumeAny(of: "-") {
            sign = -1
        } else {
            return nil
        }
        guard let hours = reader.digits(2) else { return nil }
        var minutes = 0
        if !reader.isAtEnd {
            _ = reader.consume(":")
            guard let parsed = reader.digits(2) else { return nil }
            minutes = parsed
        }
        guard (0...23).contains(hours), (0...59).contains(minutes) else { return nil }
        return sign * (hours * 3_600 + minutes * 60)
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    /// Days since 1970-01-01 in the proleptic Gregorian calendar (Howard Hinnant’s civil-date algorithm).
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shiftedMonth = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }
}

/// A forward-only reader over ASCII bytes. Every method leaves the position unchanged when it fails.
private struct DateTextReader {
    private let bytes: [UInt8]
    private var position = 0

    init(_ text: String) {
        bytes = Array(text.utf8)
    }

    var isAtEnd: Bool { position == bytes.count }

    /// Reads exactly `count` ASCII digits.
    mutating func digits(_ count: Int) -> Int? {
        guard position + count <= bytes.count else { return nil }
        var value = 0
        for offset in 0..<count {
            let byte = bytes[position + offset]
            guard isDigit(byte) else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        position += count
        return value
    }

    /// Reads a run of 1–9 digits and returns its value and digit count. `nil` for zero or more than nine digits.
    mutating func fractionDigits() -> (value: Int, count: Int)? {
        var value = 0
        var count = 0
        while position < bytes.count, isDigit(bytes[position]) {
            guard count < 9 else { return nil }
            value = value * 10 + Int(bytes[position] - UInt8(ascii: "0"))
            count += 1
            position += 1
        }
        return count > 0 ? (value, count) : nil
    }

    mutating func consume(_ character: Character) -> Bool {
        consumeAny(of: String(character))
    }

    /// Consumes the next byte when it is one of the characters in `set`.
    mutating func consumeAny(of set: String) -> Bool {
        guard position < bytes.count, set.utf8.contains(bytes[position]) else { return false }
        position += 1
        return true
    }

    private func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }
}
