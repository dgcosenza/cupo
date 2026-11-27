import Foundation

/// A strict RFC 8259 parser that builds a `JSONValue`.
///
/// `JSONSerialization` is not used because it accepts input that is not JSON, such as trailing commas.
/// The grammar decides the type of every value, so `true` is never read as a number and `1` is never read
/// as a boolean. Nesting deeper than `maximumDepth` is rejected, which bounds the recursion.
struct JSONParser {
    /// Deeper nesting than any provider sends. Keeps the recursion well inside a secondary thread’s stack.
    static let maximumDepth = 128

    private static var malformed: ProviderError {
        .invalidResponse(String(localized: "The response is not valid JSON."))
    }

    private let bytes: [UInt8]
    private var index = 0
    private var depth = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Parses one complete document: a single value, surrounded only by whitespace.
    mutating func parseDocument() throws -> JSONValue {
        skipWhitespace()
        let value = try parseValue()
        skipWhitespace()
        guard index == bytes.count else { throw Self.malformed }
        return value
    }

    private var current: UInt8? {
        index < bytes.count ? bytes[index] : nil
    }

    private mutating func parseValue() throws -> JSONValue {
        guard let byte = current else { throw Self.malformed }
        switch byte {
        case UInt8(ascii: "{"):
            return try parseObject()
        case UInt8(ascii: "["):
            return try parseArray()
        case UInt8(ascii: "\""):
            return .string(try parseString())
        case UInt8(ascii: "t"):
            try expectLiteral("true")
            return .bool(true)
        case UInt8(ascii: "f"):
            try expectLiteral("false")
            return .bool(false)
        case UInt8(ascii: "n"):
            try expectLiteral("null")
            return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"):
            return try parseNumber()
        default:
            throw Self.malformed
        }
    }

    private mutating func parseObject() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        index += 1
        var members: [String: JSONValue] = [:]
        skipWhitespace()
        if current == UInt8(ascii: "}") {
            index += 1
            return .object(members)
        }
        while true {
            guard current == UInt8(ascii: "\"") else { throw Self.malformed }
            let key = try parseString()
            skipWhitespace()
            guard current == UInt8(ascii: ":") else { throw Self.malformed }
            index += 1
            skipWhitespace()
            members[key] = try parseValue()
            skipWhitespace()
            switch current {
            case UInt8(ascii: ","):
                index += 1
                skipWhitespace()
            case UInt8(ascii: "}"):
                index += 1
                return .object(members)
            default:
                throw Self.malformed
            }
        }
    }

    private mutating func parseArray() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        index += 1
        var items: [JSONValue] = []
        skipWhitespace()
        if current == UInt8(ascii: "]") {
            index += 1
            return .array(items)
        }
        while true {
            items.append(try parseValue())
            skipWhitespace()
            switch current {
            case UInt8(ascii: ","):
                index += 1
                skipWhitespace()
            case UInt8(ascii: "]"):
                index += 1
                return .array(items)
            default:
                throw Self.malformed
            }
        }
    }

    private mutating func enterContainer() throws {
        depth += 1
        guard depth <= Self.maximumDepth else {
            throw ProviderError.invalidResponse(String(localized: "The response is nested too deeply."))
        }
    }

    /// Reads a string whose opening quote is the current byte. Control characters must be escaped.
    private mutating func parseString() throws -> String {
        index += 1
        var buffer: [UInt8] = []
        while true {
            guard let byte = current else { throw Self.malformed }
            index += 1
            switch byte {
            case UInt8(ascii: "\""):
                return String(decoding: buffer, as: UTF8.self)
            case UInt8(ascii: "\\"):
                try appendEscape(to: &buffer)
            case 0x00...0x1F:
                throw Self.malformed
            default:
                buffer.append(byte)
            }
        }
    }

    /// Appends the character of one escape sequence. The backslash has already been consumed.
    private mutating func appendEscape(to buffer: inout [UInt8]) throws {
        guard let escape = current else { throw Self.malformed }
        index += 1
        let simple: UInt8
        switch escape {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"):
            simple = escape
        case UInt8(ascii: "b"):
            simple = 0x08
        case UInt8(ascii: "f"):
            simple = 0x0C
        case UInt8(ascii: "n"):
            simple = 0x0A
        case UInt8(ascii: "r"):
            simple = 0x0D
        case UInt8(ascii: "t"):
            simple = 0x09
        case UInt8(ascii: "u"):
            try appendUnicodeEscape(to: &buffer)
            return
        default:
            throw Self.malformed
        }
        buffer.append(simple)
    }

    /// Appends the scalar of a `\uXXXX` escape. A surrogate pair is combined; a lone surrogate becomes U+FFFD.
    private mutating func appendUnicodeEscape(to buffer: inout [UInt8]) throws {
        var value = try parseHexQuad()
        if (0xD800...0xDBFF).contains(value) {
            var combined = false
            if bytes.count - index >= 6, bytes[index] == UInt8(ascii: "\\"), bytes[index + 1] == UInt8(ascii: "u") {
                let resume = index
                index += 2
                let low = try parseHexQuad()
                if (0xDC00...0xDFFF).contains(low) {
                    value = 0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00)
                    combined = true
                } else {
                    index = resume
                }
            }
            if !combined {
                value = 0xFFFD
            }
        } else if (0xDC00...0xDFFF).contains(value) {
            value = 0xFFFD
        }
        let scalar = Unicode.Scalar(value) ?? "\u{FFFD}"
        buffer.append(contentsOf: String(Character(scalar)).utf8)
    }

    /// Reads exactly four hexadecimal digits.
    private mutating func parseHexQuad() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let byte = current, let digit = Self.hexValue(of: byte) else { throw Self.malformed }
            value = value * 16 + digit
            index += 1
        }
        return value
    }

    private static func hexValue(of byte: UInt8) -> UInt32? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            return UInt32(byte - UInt8(ascii: "0"))
        case UInt8(ascii: "a")...UInt8(ascii: "f"):
            return UInt32(byte - UInt8(ascii: "a")) + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"):
            return UInt32(byte - UInt8(ascii: "A")) + 10
        default:
            return nil
        }
    }

    /// Reads `-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?` and converts the text with `Double`.
    private mutating func parseNumber() throws -> JSONValue {
        let start = index
        if current == UInt8(ascii: "-") {
            index += 1
        }
        guard let first = current, Self.isDigit(first) else { throw Self.malformed }
        if first == UInt8(ascii: "0") {
            index += 1
        } else {
            skipDigits()
        }
        if current == UInt8(ascii: ".") {
            index += 1
            guard let digit = current, Self.isDigit(digit) else { throw Self.malformed }
            skipDigits()
        }
        if current == UInt8(ascii: "e") || current == UInt8(ascii: "E") {
            index += 1
            if current == UInt8(ascii: "+") || current == UInt8(ascii: "-") {
                index += 1
            }
            guard let digit = current, Self.isDigit(digit) else { throw Self.malformed }
            skipDigits()
        }
        guard let value = Double(String(decoding: bytes[start..<index], as: UTF8.self)) else {
            throw Self.malformed
        }
        return .number(value)
    }

    private mutating func expectLiteral(_ literal: String) throws {
        for byte in literal.utf8 {
            guard current == byte else { throw Self.malformed }
            index += 1
        }
    }

    private mutating func skipDigits() {
        while let byte = current, Self.isDigit(byte) {
            index += 1
        }
    }

    private mutating func skipWhitespace() {
        while let byte = current, byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D {
            index += 1
        }
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }
}
