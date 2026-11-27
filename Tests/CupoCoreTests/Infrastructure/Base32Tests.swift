import Foundation
import Testing
@testable import CupoCore

@Suite struct Base32Tests {
    private func bytes(_ text: String) -> Data {
        Data(text.utf8)
    }

    @Test func decodesTheRfc4648Vectors() {
        #expect(Base32.decode("") == Data())
        #expect(Base32.decode("MY======") == bytes("f"))
        #expect(Base32.decode("MZXQ====") == bytes("fo"))
        #expect(Base32.decode("MZXW6===") == bytes("foo"))
        #expect(Base32.decode("MZXW6YQ=") == bytes("foob"))
        #expect(Base32.decode("MZXW6YTB") == bytes("fooba"))
        #expect(Base32.decode("MZXW6YTBOI======") == bytes("foobar"))
    }

    @Test func paddingIsOptional() {
        #expect(Base32.decode("MY") == bytes("f"))
        #expect(Base32.decode("MZXQ") == bytes("fo"))
        #expect(Base32.decode("MZXW6") == bytes("foo"))
        #expect(Base32.decode("MZXW6YQ") == bytes("foob"))
        #expect(Base32.decode("MZXW6YTBOI") == bytes("foobar"))
    }

    @Test func decodingIsCaseInsensitive() {
        #expect(Base32.decode("mzxw6ytboi======") == bytes("foobar"))
        #expect(Base32.decode("MzXw6yTbOi") == bytes("foobar"))
    }

    @Test(arguments: ["MZXW6YT1", "MZXW6YT0", "MZXW6YT8", "MZXW6YT9", "MZ-XW", "MZXW 6", "M!", "MZXW6YTB\n", "héllo"])
    func invalidCharacterReturnsNil(text: String) {
        #expect(Base32.decode(text) == nil)
    }

    @Test(arguments: ["MY=", "MY==========", "=MZXW6", "MZ=XW6==", "MZXW6YQ==", "MZXW6YTBOI="])
    func paddingThatDoesNotMatchTheLengthReturnsNil(text: String) {
        #expect(Base32.decode(text) == nil)
    }

    /// Padding is optional, but when present it must complete the final eight-symbol group exactly.
    @Test func paddingMustCompleteTheFinalEightSymbolGroupExactly() {
        #expect(Base32.decode("MZ" + String(repeating: "=", count: 14)) == nil)
        #expect(Base32.decode(String(repeating: "=", count: 8)) == nil)
        #expect(Base32.decode("MZXW6YTB" + String(repeating: "=", count: 8)) == nil)
        #expect(Base32.decode("MZXW6YTBOI" + String(repeating: "=", count: 6)) == bytes("foobar"))
    }

    @Test(arguments: ["M", "MZX", "MZXW6Y", "MZXW6YTBO"])
    func lengthsThatCannotEndOnAWholeByteReturnNil(text: String) {
        #expect(Base32.decode(text) == nil)
    }

    @Test func roundTripsEveryLengthUpToForty() {
        var generator = SplitMix(seed: 0x5EED)
        for length in 0...40 {
            let original = Data((0..<length).map { _ in UInt8(truncatingIfNeeded: generator.next()) })
            let padded = Self.encode(original)
            #expect(Base32.decode(padded) == original, "padded, length \(length)")
            let unpadded = padded.replacingOccurrences(of: "=", with: "")
            #expect(Base32.decode(unpadded) == original, "unpadded, length \(length)")
        }
    }

    /// Test-only RFC 4648 encoder, used to generate round-trip inputs.
    private static func encode(_ data: Data) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var output = ""
        var buffer = 0
        var bits = 0
        for byte in data {
            buffer = (buffer << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                output.append(alphabet[(buffer >> bits) & 31])
            }
            buffer &= (1 << bits) - 1
        }
        if bits > 0 {
            output.append(alphabet[(buffer << (5 - bits)) & 31])
        }
        while output.count % 8 != 0 {
            output.append("=")
        }
        return output
    }
}

/// A fixed-seed generator, so the round-trip inputs are the same on every run.
private struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
