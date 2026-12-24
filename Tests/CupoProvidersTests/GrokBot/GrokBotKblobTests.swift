import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Keyed `.kblob` cache entries (Grok Bot 1.15.0+) and coexistence with legacy `<base32>.blob` files.
@Suite struct GrokBotKblobTests {
    private let unreadable = ProviderError.invalidResponse("Grok Bot’s usage cache could not be read.")
    private let noReading = ProviderError.unavailable("Grok Bot has not recorded a usage reading yet. Open Grok Bot once.")

    // MARK: Header and payload parsing

    @Test func kblobHeaderDecodesStandardLFAndCRLFKeys() {
        let lf = Data(GrokBotFixtures.kblobContents(key: GrokBotFixtures.userKey, payload: "{}", lineEnding: "\n").utf8)
        let crlf = Data(GrokBotFixtures.kblobContents(key: GrokBotFixtures.userKey, payload: "{}", lineEnding: "\r\n").utf8)
        #expect(GrokBotCacheFiles.key(fromKblobHeader: lf) == GrokBotFixtures.userKey)
        #expect(GrokBotCacheFiles.key(fromKblobHeader: crlf) == GrokBotFixtures.userKey)
    }

    @Test func kblobHeaderDecodesJSONEscapes() {
        let header = Data("\"sand.client.slice.account.grok%7Cuser_test123\\u002eweekly-usage.cache\"\n{}".utf8)
        #expect(GrokBotCacheFiles.key(fromKblobHeader: header) == GrokBotFixtures.userKey)
    }

    @Test func kblobHeaderIgnoresEmptyMissingNewlineMalformedNonStringAndInvalidUTF8() {
        let invalidCases: [Data] = [
            Data(),
            Data("\"\(GrokBotFixtures.userKey)\"".utf8),
            Data("not-a-json-string.weekly-usage.cache\n{}".utf8),
            Data("{\"key\":\"\(GrokBotFixtures.userKey)\"}\n{}".utf8),
            Data("12345\n{}".utf8),
            Data("null\n{}".utf8),
            Data("[\"\(GrokBotFixtures.userKey)\"]\n{}".utf8),
            Data("\"unterminated.weekly-usage.cache\n{}".utf8),
            Data("\"\(GrokBotFixtures.userKey)\" trailing\n{}".utf8),
            Data([0x22, 0xC3, 0x28]) + Data(".weekly-usage.cache\"\n{}".utf8),
        ]
        for sample in invalidCases {
            #expect(GrokBotCacheFiles.key(fromKblobHeader: sample) == nil)
        }
    }

    @Test func kblobPayloadExtractsBytesAfterFirstNewlineOnly() {
        let lf = Data("\"k\"\n{\"a\":1}\n{\"b\":2}".utf8)
        #expect(GrokBotCacheFiles.kblobPayload(from: lf) == Data("{\"a\":1}\n{\"b\":2}".utf8))

        let crlf = Data("\"k\"\r\n{\"a\":1}".utf8)
        #expect(GrokBotCacheFiles.kblobPayload(from: crlf) == Data("{\"a\":1}".utf8))

        let emptyBody = Data("\"k\"\n".utf8)
        #expect(GrokBotCacheFiles.kblobPayload(from: emptyBody) == Data())

        let missingNewline = Data("\"k\"".utf8)
        #expect(GrokBotCacheFiles.kblobPayload(from: missingNewline) == nil)

        // Verify slice with non-zero startIndex works identically.
        let prefixed = Data([0xFF, 0xFE]) + lf
        let slice = prefixed.dropFirst(2)
        #expect(GrokBotCacheFiles.key(fromKblobHeader: slice) == "k")
        #expect(GrokBotCacheFiles.kblobPayload(from: slice) == Data("{\"a\":1}\n{\"b\":2}".utf8))
    }

    // MARK: End-to-end provider fetch

    @Test func readsKblobFromDefaultFolderWithoutAnySideEffect() async throws {
        let parts = TestEnvironment.make()
        let v3Payload = #"""
        {"schemaVersion":3,"value":{"kind":"present","selectedTeamId":null,"reading":{"usage":{"percentUsed":12.5,"nextResetMs":1792025372304,"isSandTrial":false,"hasNonZeroIncludedLimit":true,"isTeamSeat":false,"onDemand":null,"grokPlanLabel":"Grok Bot Plan"},"readAtMs":1791733722808},"expiresAtMs":1791820122809}}
        """#
        GrokBotFixtures.storeKblob(parts.files, named: "abcd1234efgh5678.kblob", contents: v3Payload)

        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading.source == .localCache)
        #expect(reading.planName == "Grok Bot Plan")
        #expect(reading.dataAsOf == GrokBotFixtures.readAt)
        #expect(reading.windows.first?.usedFraction == 0.125)
        #expect(reading.windows.first?.resetsAt == GrokBotFixtures.resetAt)
        GrokBotFixtures.expectNoSideEffects(parts)
    }

    @Test func readsKblobWithCRLFLineEnding() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeKblob(
            parts.files,
            named: "crlf_fixture.kblob",
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":27.5,"nextResetMs":1792025372304,"grokPlanLabel":"Grok Bot Plan"}"#),
            lineEnding: "\r\n"
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0.275)
        #expect(reading.planName == "Grok Bot Plan")
    }

    @Test func coexistenceNewerKblobBeatsOlderBlob() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":15,"nextResetMs":1792025372304,"grokPlanLabel":"Legacy Plan"}"#),
            modified: Date(timeIntervalSince1970: 1_791_000_000)
        )
        GrokBotFixtures.storeKblob(
            parts.files,
            named: "newest_hash.kblob",
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":64,"nextResetMs":1792025372304,"grokPlanLabel":"Grok Bot Plan"}"#),
            modified: Date(timeIntervalSince1970: 1_791_800_000)
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0.64)
        #expect(reading.planName == "Grok Bot Plan")
    }

    @Test func coexistenceNewerBlobBeatsOlderKblob() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeKblob(
            parts.files,
            named: "older_hash.kblob",
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":11,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_791_000_000)
        )
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":82,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_791_900_000)
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0.82)
    }

    @Test func equalModificationDatesAreSettledByKeyThenFileNameAcrossFormats() async throws {
        let same = Date(timeIntervalSince1970: 1_791_500_000)

        // 1. Different keys: ascending key wins regardless of format.
        let byKey = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            byKey.files,
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":44,"nextResetMs":1792025372304}"#),
            modified: same
        )
        GrokBotFixtures.storeKblob(
            byKey.files,
            named: "zzz_later_name.kblob",
            key: GrokBotFixtures.otherUserKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":33,"nextResetMs":1792025372304}"#),
            modified: same
        )
        let readingByKey = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: byKey.environment)
        #expect(readingByKey.windows.first?.usedFraction == 0.33)

        // 2. Identical date and identical key across `.blob` and `.kblob`: ascending file name breaks tie deterministically.
        let byFileName = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            byFileName.files,
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":55,"nextResetMs":1792025372304}"#),
            modified: same
        )
        // "0000_first.kblob" sorts strictly before the Base32-encoded `.blob` name ("onqw4z...").
        GrokBotFixtures.storeKblob(
            byFileName.files,
            named: "0000_first.kblob",
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":77,"nextResetMs":1792025372304}"#),
            modified: same
        )
        let readingByName = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: byFileName.environment)
        #expect(readingByName.windows.first?.usedFraction == 0.77)
    }

    @Test func malformedTruncatedAndNonUsageKblobsAreIgnoredSafelyWithoutFailingScan() async throws {
        let parts = TestEnvironment.make()
        let newest = Date(timeIntervalSince1970: 1_791_999_000)
        let older = Date(timeIntervalSince1970: 1_791_000_000)

        // Valid older weekly-usage `.kblob` that must survive every broken sibling.
        GrokBotFixtures.storeKblob(
            parts.files,
            named: "valid_weekly.kblob",
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":38,"nextResetMs":1792025372304}"#),
            modified: older
        )
        // Non-usage `.kblob` (newer).
        GrokBotFixtures.storeKblob(
            parts.files,
            named: "non_usage.kblob",
            key: "sand.client.slice.account.grok%7Cuser_test123.transcript.cache",
            contents: #"{"messages":[]}"#,
            modified: newest
        )
        // Empty `.kblob`.
        GrokBotFixtures.storeRawFile(parts.files, named: "empty.kblob", data: Data(), modified: newest)
        // Missing newline `.kblob`.
        GrokBotFixtures.storeFile(
            parts.files,
            named: "missing_newline.kblob",
            contents: "\"\(GrokBotFixtures.userKey)\"",
            modified: newest
        )
        // Malformed JSON header `.kblob`.
        GrokBotFixtures.storeFile(
            parts.files,
            named: "malformed_key.kblob",
            contents: "unquoted.weekly-usage.cache\n{}",
            modified: newest
        )
        // Non-string JSON header `.kblob`.
        GrokBotFixtures.storeFile(
            parts.files,
            named: "object_key.kblob",
            contents: "{\"key\":\"\(GrokBotFixtures.userKey)\"}\n{}",
            modified: newest
        )
        // Invalid UTF-8 bytes in header line `.kblob`.
        GrokBotFixtures.storeRawFile(
            parts.files,
            named: "invalid_utf8.kblob",
            data: Data([0x22, 0xC3, 0x28]) + Data(".weekly-usage.cache\"\n{}".utf8),
            modified: newest
        )
        // Oversized single line (> maxKblobHeaderBytes) with no newline.
        GrokBotFixtures.storeFile(
            parts.files,
            named: "oversized_line.kblob",
            contents: "\"" + String(repeating: "a", count: GrokBotCacheFiles.maxKblobHeaderBytes + 512) + "\"",
            modified: newest
        )
        // Dangling symlink `.kblob`.
        let deadLink = URL(fileURLWithPath: GrokBotFixtures.folderPath + "/dangling.kblob")
        parts.files.setSymlink(deadLink, to: URL(fileURLWithPath: "/Users/tester/missing-target.kblob"))

        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0.38)
    }

    @Test func largeTranscriptKblobsOnlyReadBoundedHeaderAndNeverLoadFullBody() async throws {
        let parts = TestEnvironment.make()
        let hugeTranscriptBody = #"{"transcript":""# + String(repeating: "x", count: 160_000) + #""}"#
        GrokBotFixtures.storeKblob(
            parts.files,
            named: "huge_transcript.kblob",
            key: "sand.client.slice.account.grok%7Cuser_test123.conversation-transcript.cache",
            contents: hugeTranscriptBody,
            modified: Date(timeIntervalSince1970: 1_791_900_000)
        )
        GrokBotFixtures.storeKblob(
            parts.files,
            named: "weekly_usage.kblob",
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":21,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_791_500_000)
        )

        let tracker = KblobReadTrackingFiles(base: parts.files)
        let clock = parts.clock
        let environment = ProviderEnvironment(
            http: parts.http,
            files: tracker,
            keychain: parts.keychain,
            processes: parts.processes,
            homeDirectory: TestEnvironment.home,
            now: { clock.now }
        )

        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: environment)
        #expect(reading.windows.first?.usedFraction == 0.21)
        #expect(!tracker.fullReads.contains("huge_transcript.kblob"))
        #expect(tracker.fullReads == ["weekly_usage.kblob"])
        #expect(tracker.boundedReadMaxLengths["huge_transcript.kblob"] == GrokBotCacheFiles.maxKblobHeaderBytes)
    }

    @Test func kblobWithAbsentKindIsNoReadingYet() async {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeKblob(parts.files, contents: #"{"schemaVersion":3,"value":{"kind":"absent"}}"#)
        let error = await GrokBotFixtures.thrownError {
            try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
        }
        #expect((error as? ProviderError) == noReading)
    }

    @Test func kblobWithMalformedOrEmptyPayloadIsUnreadable() async {
        for badPayload in ["", #"{"value":{"kind":"present""#] {
            let parts = TestEnvironment.make()
            GrokBotFixtures.storeKblob(parts.files, contents: badPayload)
            let error = await GrokBotFixtures.thrownError {
                try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: parts.environment)
            }
            #expect((error as? ProviderError) == unreadable)
        }
    }
}

/// Wraps `InMemoryFileAccess` to record which files had full `contents(of:)` reads versus bounded `read(from:offset:maxLength:)`.
private final class KblobReadTrackingFiles: FileAccess, @unchecked Sendable {
    private let base: InMemoryFileAccess
    private let lock = NSLock()
    private var _fullReads: [String] = []
    private var _boundedReadMaxLengths: [String: Int] = [:]

    init(base: InMemoryFileAccess) {
        self.base = base
    }

    var fullReads: [String] {
        lock.withLock { _fullReads }
    }

    var boundedReadMaxLengths: [String: Int] {
        lock.withLock { _boundedReadMaxLengths }
    }

    func contents(of url: URL) throws -> Data {
        lock.withLock { _fullReads.append(url.lastPathComponent) }
        return try base.contents(of: url)
    }

    func fileExists(at url: URL) -> Bool {
        base.fileExists(at: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        try base.contentsOfDirectory(at: url)
    }

    func modificationDate(of url: URL) -> Date? {
        base.modificationDate(of: url)
    }

    func resolvingSymlinks(in url: URL) -> URL {
        base.resolvingSymlinks(in: url)
    }

    func read(from url: URL, offset: UInt64, maxLength: Int) throws -> Data {
        lock.withLock { _boundedReadMaxLengths[url.lastPathComponent] = maxLength }
        let data = try base.contents(of: url)
        guard maxLength > 0, offset < UInt64(data.count) else { return Data() }
        let start = Int(offset)
        let end = min(data.count, start + maxLength)
        return data.subdata(in: start..<end)
    }
}
