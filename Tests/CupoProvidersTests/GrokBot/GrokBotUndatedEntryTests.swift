import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// A file system in which one named entry has no readable modification date.
private struct UndatedEntryFiles: FileAccess {
    let inner: InMemoryFileAccess
    let undatedFileName: String

    func contents(of url: URL) throws -> Data {
        try inner.contents(of: url)
    }

    func fileExists(at url: URL) -> Bool {
        inner.fileExists(at: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        try inner.contentsOfDirectory(at: url)
    }

    func modificationDate(of url: URL) -> Date? {
        url.lastPathComponent == undatedFileName ? nil : inner.modificationDate(of: url)
    }

    func resolvingSymlinks(in url: URL) -> URL {
        inner.resolvingSymlinks(in: url)
    }
}

/// Entries whose modification date cannot be read: they rank below every entry that has a date.
@Suite struct GrokBotUndatedEntryTests {
    @Test func undatedEntryLosesToAnyDatedEntry() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.userKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":10,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_791_900_000)
        )
        GrokBotFixtures.storeCache(
            parts.files,
            key: GrokBotFixtures.otherUserKey,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":20,"nextResetMs":1792025372304}"#),
            modified: Date(timeIntervalSince1970: 1_790_000_000)
        )
        let files = UndatedEntryFiles(
            inner: parts.files,
            undatedFileName: GrokBotFixtures.blobFileName(forKey: GrokBotFixtures.userKey)
        )
        let clock = parts.clock
        let environment = ProviderEnvironment(
            http: parts.http,
            files: files,
            keychain: parts.keychain,
            processes: parts.processes,
            homeDirectory: TestEnvironment.home,
            now: { clock.now }
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: environment)
        #expect(reading.windows.first?.usedFraction == 0.2)
    }

    @Test func soleUndatedEntryIsStillRead() async throws {
        let parts = TestEnvironment.make()
        GrokBotFixtures.storeCache(
            parts.files,
            contents: GrokBotFixtures.document(usage: #"{"percentUsed":10,"nextResetMs":1792025372304}"#)
        )
        let files = UndatedEntryFiles(
            inner: parts.files,
            undatedFileName: GrokBotFixtures.blobFileName(forKey: GrokBotFixtures.userKey)
        )
        let clock = parts.clock
        let environment = ProviderEnvironment(
            http: parts.http,
            files: files,
            keychain: parts.keychain,
            processes: parts.processes,
            homeDirectory: TestEnvironment.home,
            now: { clock.now }
        )
        let reading = try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: environment)
        #expect(reading.windows.first?.usedFraction == 0.1)
    }
}
