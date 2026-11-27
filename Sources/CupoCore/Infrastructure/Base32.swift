import Foundation

/// RFC 4648 base32 decoding.
public enum Base32 {
    /// Decodes RFC 4648 base32. Case-insensitive, padding optional; `nil` on an invalid character,
    /// on padding that does not match the length, or on a length that cannot end on a whole byte.
    public static func decode(_ string: String) -> Data? {
        var symbols = Array(string.utf8)
        var padding = 0
        while symbols.last == UInt8(ascii: "=") {
            symbols.removeLast()
            padding += 1
        }
        let remainder = symbols.count % 8
        guard remainder != 1, remainder != 3, remainder != 6 else { return nil }
        // Padding, when present, must complete the final eight-symbol group and nothing more.
        guard padding == 0 || padding == (8 - remainder) % 8 else { return nil }

        var output = Data()
        output.reserveCapacity(symbols.count * 5 / 8)
        var buffer: UInt64 = 0
        var bitCount = 0
        for symbol in symbols {
            guard let value = value(of: symbol) else { return nil }
            buffer = (buffer << 5) | value
            bitCount += 5
            if bitCount >= 8 {
                bitCount -= 8
                output.append(UInt8((buffer >> UInt64(bitCount)) & 0xFF))
                buffer &= (1 << UInt64(bitCount)) - 1
            }
        }
        return output
    }

    /// The 5-bit value of an RFC 4648 symbol (`A`–`Z` are 0–25, `2`–`7` are 26–31), or `nil`.
    private static func value(of symbol: UInt8) -> UInt64? {
        switch symbol {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"):
            return UInt64(symbol - UInt8(ascii: "A"))
        case UInt8(ascii: "a")...UInt8(ascii: "z"):
            return UInt64(symbol - UInt8(ascii: "a"))
        case UInt8(ascii: "2")...UInt8(ascii: "7"):
            return UInt64(symbol - UInt8(ascii: "2")) + 26
        default:
            return nil
        }
    }
}
