import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The fetch flow: where the cache is looked for, which entry is read, and which failure each case becomes.
@Suite struct GrokBotFetchTests {
    @Test func readsTheFixtureFromTheDefaultFolderWithoutAnySideEffect() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files)
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading == GrokBotFixtures.expectedReading)
        GrokBotFixtures.expectNoSideEffects(parts)
    }

    @Test func missingFolderIsNotInstalled() async {
        let parts = TestEnvironment.make()
        let error = await providerError(parts)
        #expect(error == .notInstalled("Grok Bot has not stored any data on this Mac."))
        GrokBotFixtures.expectNoSideEffects(parts)
    }

    @Test func folderWithoutAWeeklyUsageEntryIsNoReadingYet() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeFile(parts.files, named: "README.txt", contents: "not a cache entry")
        GrokBotFixtures.storeCache(parts.files, key: "sand.client.slice.account.grok%7Cuser_test123.daily-usage.cache")
        let error = await providerError(parts)
        #expect(error == .unavailable("Grok Bot has not recorded a usage reading yet. Open Grok Bot once."))
        GrokBotFixtures.expectNoSideEffects(parts)
    }

    @Test func cacheWhoseKindIsNotPresentIsNoReadingYet() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files, contents: #"{"schemaVersion":2,"value":{"kind":"absent"}}"#)
        let error = await providerError(parts)
        #expect(error == .unavailable("Grok Bot has not recorded a usage reading yet. Open Grok Bot once."))
    }

    @Test func malformedCacheIsUnreadable() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files, contents: #"{"value":{"kind":"present""#)
        let error = await providerError(parts)
        #expect(error == .invalidResponse("Grok Bot’s usage cache could not be read."))
        GrokBotFixtures.expectNoSideEffects(parts)
    }

    @Test func cacheWithoutUsagePercentageIsUnreadable() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files, contents: GrokBotFixtures.document(usage: #"{"nextResetMs":1792025372304}"#))
        let error = await providerError(parts)
        #expect(error == .invalidResponse("Grok Bot’s usage cache could not be read."))
    }

    @Test func folderThatIsAFileIsUnreadable() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: GrokBotFixtures.folderPath), "not a folder")
        let error = await providerError(parts)
        #expect(error == .invalidResponse("Grok Bot’s usage cache could not be read."))
    }

    @Test func entryThatCannotBeReadIsUnreadable() async {
        let parts = TestEnvironment.make()
        let link = URL(fileURLWithPath: GrokBotFixtures.folderPath + "/" + GrokBotFixtures.blobFileName(forKey: GrokBotFixtures.userKey))
        parts.files.setSymlink(link, to: URL(fileURLWithPath: "/Users/tester/missing-target.blob"))
        let error = await providerError(parts)
        #expect(error == .invalidResponse("Grok Bot’s usage cache could not be read."))
    }

    @Test func supportPathOverrideIsReadInsteadOfTheDefaultFolder() async throws {
        let parts = TestEnvironment.make()
        let custom = "/Users/tester/Custom Grok Bot"
        GrokBotFixtures.storeCache(
            parts.files,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":20,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_791_000_000),
            support: custom
        )
        // The default folder holds a newer entry; an override must not look there at all.
        GrokBotFixtures.storeCache(parts.files, modified: Date(timeIntervalSince1970: 1_791_700_000))
        let reading = try await GrokBotProvider().fetchUsage(
            for: GrokBotFixtures.account(settings: [ProviderSettingKey.supportPath: custom]),
            in: parts.environment
        )
        #expect(reading.windows.first?.usedFraction == 0.2)
    }

    @Test func tildeInTheSupportPathIsExpandedAgainstTheHome() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":35,"nextResetMs":1792025372304}"#),
            support: "/Users/tester/Library/Custom Grok"
        )
        let reading = try await GrokBotProvider().fetchUsage(
            for: GrokBotFixtures.account(settings: [ProviderSettingKey.supportPath: "~/Library/Custom Grok"]),
            in: parts.environment
        )
        #expect(reading.windows.first?.usedFraction == 0.35)
    }

    @Test func surroundingWhitespaceIsIgnoredInTheSupportPath() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":40,"nextResetMs":1792025372304}"#),
            support: "/Users/tester/Custom Grok Bot"
        )
        let reading = try await GrokBotProvider().fetchUsage(
            for: GrokBotFixtures.account(settings: [ProviderSettingKey.supportPath: "  /Users/tester/Custom Grok Bot \n"]),
            in: parts.environment
        )
        #expect(reading.windows.first?.usedFraction == 0.4)
    }

    @Test func blankSupportPathMeansTheDefaultFolder() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files)
        let reading = try await GrokBotProvider().fetchUsage(
            for: GrokBotFixtures.account(settings: [ProviderSettingKey.supportPath: "   "]),
            in: parts.environment
        )
        #expect(reading == GrokBotFixtures.expectedReading)
    }

    @Test func missingOverrideFolderIsNotInstalledEvenWhenTheDefaultFolderHasData() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(parts.files)
        let error = await providerError(parts, settings: [ProviderSettingKey.supportPath: "/Users/tester/Nowhere"])
        #expect(error == .notInstalled("Grok Bot has not stored any data on this Mac."))
    }

    @Test func theNewestWeeklyUsageEntryIsRead() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":20,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_791_000_000)
        )
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.otherUserKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":90,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_791_700_000)
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0.9)
    }

    @Test func entriesThatAreNotWeeklyUsageCachesAreIgnoredEvenWhenNewest() async throws {
        let parts = TestEnvironment.make()
        let newest = Date(timeIntervalSince1970: 1_791_900_000)
        let weekly = Date(timeIntervalSince1970: 1_791_000_000)
        GrokBotFixtures.storeCache(
            parts.files,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":30,"nextResetMs":1792025372304}"#),
            modified: weekly
        )
        GrokBotFixtures.storeCache(
            parts.files,
            key: "sand.client.slice.account.grok%7Cuser_test123.daily-usage.cache",
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":5,"nextResetMs":1792025372304}"#),
            modified: newest
        )
        GrokBotFixtures.storeFile(
            parts.files,
            named: GrokBotBase32Encoder.encode(Data(GrokBotFixtures.userKey.utf8)),
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":6,"nextResetMs":1792025372304}"#),
            modified: newest
        )
        GrokBotFixtures.storeFile(
            parts.files,
            named: "not-base32.blob",
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":7,"nextResetMs":1792025372304}"#),
            modified: newest
        )
        let invalidUTF8Key = Data([0xC3, 0x28]) + Data(".weekly-usage.cache".utf8)
        GrokBotFixtures.storeFile(
            parts.files,
            named: GrokBotBase32Encoder.encode(invalidUTF8Key) + ".blob",
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":8,"nextResetMs":1792025372304}"#),
            modified: newest
        )
        GrokBotFixtures.storeFile(
            parts.files,
            named: GrokBotFixtures.blobFileName(forKey: GrokBotFixtures.userKey) + ".json",
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":9,"nextResetMs":1792025372304}"#),
            modified: newest
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0.3)
    }

    @Test func equalModificationDatesAreSettledByKey() async throws {
        let parts = TestEnvironment.make()
        let same = Date(timeIntervalSince1970: 1_791_500_000)
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":44,"nextResetMs":1792025372304}"#),
            modified: same
        )
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.otherUserKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":33,"nextResetMs":1792025372304}"#),
            modified: same
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        // The key that sorts first wins, so the outcome does not depend on the order of the folder listing.
        #expect(reading.windows.first?.usedFraction == 0.33)
    }

    @Test func pastResetIsReportedAsWrittenAndNeverProjected() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":60,"nextResetMs":1791000000000}"#)
        )
        let first = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        parts.clock.advance(by: 365 * 86_400)
        let later = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(first == later)
        let window = try #require(first.windows.first)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_791_000_000))
        #expect(window.usedFraction == 0.6)
        #expect(window.note == nil)
    }

    /// The `ProviderError` that fetching for `settings` throws. `nil` when the call returns a reading or throws a different error type.
    private func providerError(_ parts: TestParts, settings: [String: String] = [:]) async -> ProviderError? {
        let error = await GrokBotFixtures.thrownError {
            try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(settings: settings), in: parts.environment)
        }
        return error as? ProviderError
    }
}
