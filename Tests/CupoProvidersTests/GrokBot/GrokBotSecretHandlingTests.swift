import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Secrets never reach an error message or a reading, even when a cache entry carries them.
@Suite struct GrokBotSecretHandlingTests {
    /// Every failure, each reading a cache entry that holds the fake token next to the account key.
    @Test func noThrownMessageContainsTheTokenOrTheAccountKey() async {
        let poisoned = [
            #"{"value":{"kind":"absent","accessToken":"FAKE-GROKBOT-SESSION-TOKEN"}}"#,
            #"{"value":{"kind":"present","accessToken":"FAKE-GROKBOT-SESSION-TOKEN""#,
            GrokBotFixtures.document(usage: #"{"nextResetMs":1792025372304,"accessToken":"FAKE-GROKBOT-SESSION-TOKEN"}"#),
        ]
        for contents in poisoned {
            let parts = TestEnvironment.make()
            GrokBotFixtures.storeCache(parts.files, contents: contents)
            let error = await GrokBotFixtures.thrownError {
                try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
            }
            #expect(error != nil)
            for text in GrokBotFixtures.texts(of: error) {
                #expect(!text.contains(GrokBotFixtures.fakeToken))
                #expect(!text.contains("user_test123"))
                #expect(!text.contains("/Users/tester"))
            }
        }
    }

    /// A missing folder names only the app, never the account or the path.
    @Test func missingFolderMessageNamesNoAccountOrPath() async {
        let parts = TestEnvironment.make()
        let error = await GrokBotFixtures.thrownError {
            try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        }
        for text in GrokBotFixtures.texts(of: error) {
            #expect(!text.contains("user_test123"))
            #expect(!text.contains("/Users/tester"))
        }
    }

    /// Unmapped members of the cache, such as a token, never appear in the reading.
    @Test func readingNeverCarriesUnmappedMembers() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":12,"nextResetMs":1792025372304,"grokPlanLabel":"SuperGrok","accessToken":"FAKE-GROKBOT-SESSION-TOKEN"}"#)
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(!String(describing: reading).contains(GrokBotFixtures.fakeToken))
        #expect(reading.planName == "SuperGrok")
    }
}
