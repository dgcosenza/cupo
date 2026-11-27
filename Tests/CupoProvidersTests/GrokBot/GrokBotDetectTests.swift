import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Detection: an offline check of the default cache folder, with no request, no process and no keychain read.
@Suite struct GrokBotDetectTests {
    @Test func foundWhenTheCacheFolderOfTheDefaultDataFolderExists() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files)
        let result = await GrokBotProvider().detect(in: parts.environment)
        #expect(result == DetectionResult.found("Grok Bot’s usage cache folder is present on this Mac."))
        GrokBotFixtures.expectNoSideEffects(parts)
    }

    @Test func notFoundWithoutTheCacheFolder() async {
        let parts = TestEnvironment.make()
        let result = await GrokBotProvider().detect(in: parts.environment)
        #expect(result == DetectionResult.notFound("Grok Bot has not stored any data on this Mac."))
        GrokBotFixtures.expectNoSideEffects(parts)
    }

    @Test func detectionLooksOnlyAtTheDefaultDataFolderBecauseItHasNoAccount() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files, support: "/Users/tester/Custom Grok Bot")
        let result = await GrokBotProvider().detect(in: parts.environment)
        #expect(result.isDetected == false)
    }

    @Test func foundWhenTheFolderHoldsAnyEntry() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeFile(parts.files, named: "unrelated.txt", contents: "x")
        let result = await GrokBotProvider().detect(in: parts.environment)
        #expect(result.isDetected == true)
    }
}
