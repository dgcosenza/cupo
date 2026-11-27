import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// Which directory entries count as Grok Bot cache entries, decided from the file name alone.
@Suite struct GrokBotCacheFileNameTests {
    @Test func blobNameSpellsItsKey() {
        let name = GrokBotFixtures.blobFileName(forKey: GrokBotFixtures.userKey)
        #expect(GrokBotCacheFiles.key(fromFileName: name) == GrokBotFixtures.userKey)
    }

    @Test func upperCaseBlobNameSpellsTheSameKey() {
        let encoded = GrokBotBase32Encoder.encode(Data(GrokBotFixtures.userKey.utf8)).uppercased()
        #expect(GrokBotCacheFiles.key(fromFileName: encoded + ".blob") == GrokBotFixtures.userKey)
    }

    @Test func nameWithoutTheBlobSuffixIsIgnored() {
        let encoded = GrokBotBase32Encoder.encode(Data(GrokBotFixtures.userKey.utf8))
        #expect(GrokBotCacheFiles.key(fromFileName: encoded) == nil)
        #expect(GrokBotCacheFiles.key(fromFileName: encoded + ".json") == nil)
        #expect(GrokBotCacheFiles.key(fromFileName: encoded + ".blob.bak") == nil)
    }

    @Test func nameThatIsNotBase32IsIgnored() {
        #expect(GrokBotCacheFiles.key(fromFileName: "not-base32.blob") == nil)
        // Three symbols cannot end on a whole byte.
        #expect(GrokBotCacheFiles.key(fromFileName: "abc.blob") == nil)
        // "1" is not a Base32 symbol.
        #expect(GrokBotCacheFiles.key(fromFileName: "mzxw6ytbo1.blob") == nil)
    }

    @Test func nameThatDecodesToInvalidUTF8IsIgnored() {
        let bytes = Data([0xC3, 0x28]) + Data(".weekly-usage.cache".utf8)
        #expect(GrokBotCacheFiles.key(fromFileName: GrokBotBase32Encoder.encode(bytes) + ".blob") == nil)
    }
}
