import Foundation

/// A tolerant JSON value that keeps booleans, numbers and strings apart.
///
/// Parsing is strict RFC 8259 (see `JSONParser`), so malformed input is rejected rather than guessed at.
/// Numbers are stored as `Double`, which represents every integer up to 2^53 exactly.
public enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    /// Parses UTF-8 JSON. Throws `ProviderError.invalidResponse` when the input is not valid JSON.
    public static func parse(_ data: Data) throws -> JSONValue {
        var parser = JSONParser(bytes: Array(data))
        return try parser.parseDocument()
    }

    /// Parses JSON text. Throws `ProviderError.invalidResponse` when the input is not valid JSON.
    public static func parse(_ text: String) throws -> JSONValue {
        try parse(Data(text.utf8))
    }

    /// The member named `key`, or `.null` when the value is not an object or has no such member.
    public subscript(key: String) -> JSONValue {
        if case .object(let members) = self {
            return members[key] ?? .null
        }
        return .null
    }

    /// The element at `index`, or `.null` when the value is not an array or the index is out of range.
    public subscript(index: Int) -> JSONValue {
        if case .array(let items) = self, items.indices.contains(index) {
            return items[index]
        }
        return .null
    }

    /// `true` only for `.null`.
    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    /// The text of a `.string`; `nil` for every other case.
    public var stringValue: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    /// The text of a `.string` without surrounding white space; `nil` for every other case and for blank text.
    public var nonBlankText: String? {
        guard let trimmed = stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// The finite number of a `.number`, or of a `.string` written in decimal notation; `nil` otherwise.
    /// Decimal notation is an optional sign, digits, an optional fraction and an optional exponent. Hexadecimal,
    /// `inf`, `nan` and white space are rejected, although `Double(String)` would parse some of them.
    public var doubleValue: Double? {
        switch self {
        case .number(let value):
            return value.isFinite ? value : nil
        case .string(let text):
            guard JSONValue.isDecimalNotation(text), let value = Double(text), value.isFinite else {
                return nil
            }
            return value
        default:
            return nil
        }
    }

    /// `true` when `text` is decimal notation: an optional sign, one or more digits, an optional `.` and digits, and an
    /// optional `e` or `E` with an optional sign and digits. Nothing may precede or follow it.
    static func isDecimalNotation(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        var position = 0
        func isAtSign() -> Bool {
            position < bytes.count && (bytes[position] == UInt8(ascii: "+") || bytes[position] == UInt8(ascii: "-"))
        }
        func isAt(_ character: Character) -> Bool {
            position < bytes.count && bytes[position] == character.asciiValue
        }
        func skipDigits() -> Bool {
            let start = position
            while position < bytes.count, bytes[position] >= UInt8(ascii: "0"), bytes[position] <= UInt8(ascii: "9") {
                position += 1
            }
            return position > start
        }

        if isAtSign() {
            position += 1
        }
        guard skipDigits() else { return false }
        if isAt(".") {
            position += 1
            guard skipDigits() else { return false }
        }
        if isAt("e") || isAt("E") {
            position += 1
            if isAtSign() {
                position += 1
            }
            guard skipDigits() else { return false }
        }
        return position == bytes.count
    }

    /// `doubleValue` when it is a whole number that fits in `Int`; `nil` otherwise.
    public var intValue: Int? {
        guard let value = doubleValue, value == value.rounded(.towardZero),
              value >= -9_223_372_036_854_775_808.0, value < 9_223_372_036_854_775_808.0 else {
            return nil
        }
        return Int(value)
    }

    /// The value of a `.bool`; `nil` for every other case, so `1` is never read as `true`.
    public var boolValue: Bool? {
        if case .bool(let flag) = self { return flag }
        return nil
    }

    /// The elements of an `.array`; `nil` otherwise.
    public var arrayValue: [JSONValue]? {
        if case .array(let items) = self { return items }
        return nil
    }

    /// The members of an `.object`; `nil` otherwise.
    public var objectValue: [String: JSONValue]? {
        if case .object(let members) = self { return members }
        return nil
    }

}
