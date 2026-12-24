import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The fixture, the cache layout and the helpers shared by the Grok Bot tests. Every value is made up.
enum GrokBotFixtures {
    /// `docs/fixtures/grokbot-weekly-usage.json`, embedded as it is.
    static let weeklyUsage = #"""
    {"schemaVersion":2,"value":{"kind":"present","selectedTeamId":null,"reading":{"usage":{"percentUsed":100,"nextResetMs":1792025372304,"isSandTrial":false,"hasNonZeroIncludedLimit":true,"isTeamSeat":false,"onDemand":null,"grokPlanLabel":"SuperGrok"},"readAtMs":1791733722808},"expiresAtMs":1791820122809}}
    """#

    /// The data folder the app uses when an account does not override it, as the test home sees it.
    static let defaultSupport = "/Users/tester/Library/Application Support/Grok Bot"
    /// The cache folder inside `defaultSupport`.
    static let folderPath = defaultSupport + "/sand-client-persistence"
    /// The made-up key of one account’s weekly-usage entry.
    static let userKey = "sand.client.slice.account.grok%7Cuser_test123.weekly-usage.cache"
    /// The weekly-usage key of a second account of the same app.
    static let otherUserKey = "sand.client.slice.account.grok%7Cuser_other456.weekly-usage.cache"
    /// A fake secret. It may sit inside a cache file, but it must never reach an error message or a reading.
    static let fakeToken = "FAKE-GROKBOT-SESSION-TOKEN"

    /// `readAtMs` of `weeklyUsage`, as a date.
    static let readAt = Date(timeIntervalSince1970: 1_791_733_722.808)
    /// `nextResetMs` of `weeklyUsage`, as a date.
    static let resetAt = Date(timeIntervalSince1970: 1_792_025_372.304)

    /// The reading that `weeklyUsage` maps to, written out by hand.
    static let expectedReading = ProviderReading(
        windows: [QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 1, resetsAt: resetAt, duration: 604_800)],
        planName: "SuperGrok",
        accountLabel: nil,
        facts: [],
        source: .localCache,
        dataAsOf: readAt
    )

    /// A Grok Bot account carrying the given settings.
    static func account(settings: [String: String] = [:]) -> AgentAccount {
        AgentAccount(name: "Grok Bot", provider: .grokBot, settings: settings)
    }

    /// A cache document shaped like `weeklyUsage`. `usage` is the JSON object of the `usage` member; a `nil` `readAtMs` leaves that member out.
    static func document(usage: String, readAtMs: String? = "1791733722808") -> String {
        let readMember = readAtMs.map { #","readAtMs":\#($0)"# } ?? ""
        return #"{"schemaVersion":2,"value":{"kind":"present","reading":{"usage":\#(usage)\#(readMember)}}}"#
    }

    /// The `<base32>.blob` file name that Grok Bot gives the cache entry of `key`.
    static func blobFileName(forKey key: String) -> String {
        GrokBotBase32Encoder.encode(Data(key.utf8)) + ".blob"
    }

    /// Stores `contents` as the file `fileName` in the cache folder under `support`.
    static func storeFile(
        _ files: InMemoryFileAccess,
        named fileName: String,
        contents: String,
        modified: Date = Date(timeIntervalSince1970: 1_791_733_722),
        support: String = defaultSupport
    ) {
        files.setFile(URL(fileURLWithPath: "\(support)/sand-client-persistence/\(fileName)"), contents, modified: modified)
    }

    /// Stores raw `data` as the file `fileName` in the cache folder under `support`.
    static func storeRawFile(
        _ files: InMemoryFileAccess,
        named fileName: String,
        data: Data,
        modified: Date = Date(timeIntervalSince1970: 1_791_733_722),
        support: String = defaultSupport
    ) {
        files.setFile(URL(fileURLWithPath: "\(support)/sand-client-persistence/\(fileName)"), data: data, modified: modified)
    }

    /// Stores the cache entry of `key` under the legacy `<base32>.blob` name Grok Bot gives it.
    static func storeCache(
        _ files: InMemoryFileAccess,
        key: String = userKey,
        contents: String = weeklyUsage,
        modified: Date = Date(timeIntervalSince1970: 1_791_733_722),
        support: String = defaultSupport
    ) {
        storeFile(files, named: blobFileName(forKey: key), contents: contents, modified: modified, support: support)
    }

    /// Encodes a keyed `.kblob` document (`"<json-key>"<lineEnding><payload>`).
    static func kblobContents(
        key: String = userKey,
        payload: String = weeklyUsage,
        lineEnding: String = "\n"
    ) -> String {
        let escaped = key
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\"\(lineEnding)\(payload)"
    }

    /// Stores a keyed `.kblob` cache entry under `fileName` in the cache folder under `support`.
    static func storeKblob(
        _ files: InMemoryFileAccess,
        named fileName: String = "fixture_hash_01.kblob",
        key: String = userKey,
        contents: String = weeklyUsage,
        lineEnding: String = "\n",
        modified: Date = Date(timeIntervalSince1970: 1_791_733_722),
        support: String = defaultSupport
    ) {
        storeFile(
            files,
            named: fileName,
            contents: kblobContents(key: key, payload: contents, lineEnding: lineEnding),
            modified: modified,
            support: support
        )
    }

    /// Runs `operation` and returns the error it throws, or `nil` when it returns a reading.
    static func thrownError(_ operation: () async throws -> ProviderReading) async -> Error? {
        do {
            _ = try await operation()
            return nil
        } catch {
            return error
        }
    }

    /// Every text an error shows or logs: its description, its localized description and its message.
    static func texts(of error: Error?) -> [String] {
        guard let error else {
            return []
        }
        var texts = [String(describing: error), error.localizedDescription]
        if let providerError = error as? ProviderError {
            texts.append(providerError.message)
        }
        return texts
    }

    /// Asserts that the provider sent no request, started no process and read no keychain item.
    static func expectNoSideEffects(_ parts: TestParts) {
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
    }
}
