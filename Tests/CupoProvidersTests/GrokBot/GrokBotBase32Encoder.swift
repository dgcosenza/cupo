import Foundation

/// Encodes bytes as RFC 4648 Base32 in lower case without padding, the way Grok Bot names its cache files.
enum GrokBotBase32Encoder {
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")

    /// The Base32 text of `data`.
    static func encode(_ data: Data) -> String {
        var output = ""
        var buffer = 0
        var bitCount = 0
        for byte in data {
            buffer = (buffer << 8) | Int(byte)
            bitCount += 8
            while bitCount >= 5 {
                bitCount -= 5
                output.append(alphabet[(buffer >> bitCount) & 0x1F])
            }
            // Keep only the bits that have not been written yet.
            buffer &= (1 << bitCount) - 1
        }
        if bitCount > 0 {
            // The last symbol is padded with zero bits on the right, as RFC 4648 requires.
            output.append(alphabet[(buffer << (5 - bitCount)) & 0x1F])
        }
        return output
    }
}
