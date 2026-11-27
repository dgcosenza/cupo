import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The test encoder and `Base32.decode` must agree, because the provider decodes the names that Grok Bot writes.
@Suite struct GrokBotBase32RoundTripTests {
    @Test func encoderFollowsTheRFCVectorsInLowerCaseWithoutPadding() {
        let vectors: [(plain: String, encoded: String)] = [
            ("", ""),
            ("f", "my"),
            ("fo", "mzxq"),
            ("foo", "mzxw6"),
            ("foob", "mzxw6yq"),
            ("fooba", "mzxw6ytb"),
            ("foobar", "mzxw6ytboi"),
        ]
        for vector in vectors {
            #expect(GrokBotBase32Encoder.encode(Data(vector.plain.utf8)) == vector.encoded)
        }
    }

    @Test func fileNameOfTheTestKeyDecodesBackToTheKey() {
        let name = GrokBotFixtures.blobFileName(forKey: GrokBotFixtures.userKey)
        #expect(name.hasSuffix(".blob"))
        #expect(name == name.lowercased())
        let encoded = String(name.dropLast(".blob".count))
        #expect(!encoded.contains("="))
        #expect(Base32.decode(encoded) == Data(GrokBotFixtures.userKey.utf8))
    }

    @Test func keyRoundTripsThroughTheFileNameDecoder() {
        let name = GrokBotFixtures.blobFileName(forKey: GrokBotFixtures.userKey)
        #expect(GrokBotCacheFiles.key(fromFileName: name) == GrokBotFixtures.userKey)
    }

    @Test func everyLengthRoundTripsThroughBase32Decode() {
        for length in 0...40 {
            let bytes = Data((0..<length).map { UInt8(truncatingIfNeeded: $0 &* 37 &+ 11) })
            #expect(Base32.decode(GrokBotBase32Encoder.encode(bytes)) == bytes)
        }
    }

    @Test func decodeAcceptsUpperCaseAndPadding() {
        #expect(Base32.decode("MZXW6YTBOI") == Data("foobar".utf8))
        #expect(Base32.decode("mzxw6ytboi======") == Data("foobar".utf8))
    }
}
