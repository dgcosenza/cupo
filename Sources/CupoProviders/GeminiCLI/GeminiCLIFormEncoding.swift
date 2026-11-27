import Foundation

/// `application/x-www-form-urlencoded` bodies for the token endpoint.
enum GeminiCLIFormEncoding {
    /// `name=value` pairs joined with `&`, with every value percent-encoded.
    static func body(_ fields: [(name: String, value: String)]) -> String {
        fields.map { "\($0.name)=\(encode($0.value))" }.joined(separator: "&")
    }

    /// Percent-encodes every byte outside the unreserved set: ASCII letters and digits, `-`, `.`, `_` and `~`.
    static func encode(_ value: String) -> String {
        var encoded = ""
        for byte in value.utf8 {
            if isUnreserved(byte) {
                encoded.append(Character(Unicode.Scalar(byte)))
            } else {
                encoded.append("%")
                encoded.append(hexDigit(byte >> 4))
                encoded.append(hexDigit(byte & 0x0F))
            }
        }
        return encoded
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
            return true
        default:
            return false
        }
    }

    /// The upper-case hexadecimal digit for a value from 0 to 15.
    private static func hexDigit(_ nibble: UInt8) -> Character {
        let scalar = nibble < 10 ? UInt8(ascii: "0") + nibble : UInt8(ascii: "A") + nibble - 10
        return Character(Unicode.Scalar(scalar))
    }
}
