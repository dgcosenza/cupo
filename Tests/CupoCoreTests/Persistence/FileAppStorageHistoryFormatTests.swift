import Foundation
import Testing
@testable import CupoCore

/// The line format of the usage history, its migration from the earlier format, its compaction, the token ledger file
/// and the folder lock after the data folder was recreated.
@Suite struct FileAppStorageHistoryFormatTests {
    private let now = PersistenceFixtures.now
    private let account = PersistenceFixtures.accountA

    /// `count` samples of one window, one second apart, ending at `end`, oldest first.
    private func samples(_ count: Int, ending end: Date, windowID: String = "five_hour") -> [HistoryPoint] {
        (0..<count).map { index in
            HistoryPoint(windowID: windowID, timestamp: end.addingTimeInterval(Double(index - count + 1)), usedFraction: 0.5)
        }
    }

    /// The number of non-empty lines in the file at `url`.
    private func lineCount(of url: URL) throws -> Int {
        try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")).count
    }

    /// The bytes the earlier version wrote for `points`: one pretty-printed JSON array, with sorted keys and dates as seconds
    /// since 1970. The encoder is spelled out here, not taken from the implementation, so the migration is tested against
    /// the old format itself.
    private func legacyBytes(_ points: [HistoryPoint]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try encoder.encode(points)
    }

    @Test func eachSampleIsOneJSONObjectOnItsOwnLine() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let points = PersistenceFixtures.history()
            try storage.appendHistory(points, accountID: account)

            let text = try String(contentsOf: file, encoding: .utf8)
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            #expect(lines.count == points.count)
            for line in lines {
                let value = try JSONValue.parse(Data(line.utf8))
                #expect(value.objectValue != nil)
            }
        }
    }

    @Test func appendingAddsLinesAndLeavesTheEarlierBytesUntouched() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let all = PersistenceFixtures.history()
            try storage.appendHistory([all[0]], accountID: account)
            let first = try Data(contentsOf: file)

            try storage.appendHistory(Array(all.dropFirst()), accountID: account)
            let second = try Data(contentsOf: file)
            let lines = try lineCount(of: file)

            #expect(second.starts(with: first))
            #expect(lines == all.count)
        }
    }

    @Test func theLineFileIsOwnerOnly() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            try storage.appendHistory(PersistenceFixtures.history(), accountID: account)
            try storage.appendHistory(PersistenceFixtures.history(), accountID: account)
            let mode = try PersistenceFixtures.mode(of: file)
            #expect(mode == 0o600)
        }
    }

    @Test func appendingToAnExistingHistoryFileRestoresOwnerOnlyAccess() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            try PersistenceFixtures.plant(Data(), at: file)
            try PersistenceFixtures.setMode(0o644, of: file)

            try storage.appendHistory([samples(1, ending: now)[0]], accountID: account)

            #expect(try PersistenceFixtures.mode(of: file) == 0o600)
        }
    }

    @Test func aLegacyFileIsMigratedWhenTheHistoryIsAppendedTo() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let legacy = PersistenceFixtures.legacyHistoryFile(for: account, in: root)
            let old = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-3_600), usedFraction: 0.2)
            try PersistenceFixtures.plant(try legacyBytes([old]), at: legacy)

            let fresh = HistoryPoint(windowID: "weekly", timestamp: now, usedFraction: 0.3)
            try storage.appendHistory([fresh], accountID: account)
            let loaded = try storage.loadHistory(accountID: account)

            #expect(!FileManager.default.fileExists(atPath: legacy.path))
            #expect(loaded == [old, fresh])
        }
    }

    @Test func aLegacyFileIsMigratedWhenTheHistoryIsLoaded() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let legacy = PersistenceFixtures.legacyHistoryFile(for: account, in: root)
            let points = [
                HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-600), usedFraction: 0.2),
                HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-300), usedFraction: 0.4),
            ]
            try PersistenceFixtures.plant(try legacyBytes(points), at: legacy)

            let loaded = try storage.loadHistory(accountID: account)
            let line = PersistenceFixtures.historyFile(for: account, in: root)
            let lines = try lineCount(of: line)

            #expect(loaded == points)
            #expect(!FileManager.default.fileExists(atPath: legacy.path))
            #expect(lines == points.count)
        }
    }

    @Test func aLegacyFileLeftByAnInterruptedMigrationDoesNotDuplicateItsSamples() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let point = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-600), usedFraction: 0.2)
            let legacy = PersistenceFixtures.legacyHistoryFile(for: account, in: root)
            try PersistenceFixtures.plant(try legacyBytes([point]), at: legacy)
            let line = PersistenceFixtures.historyFile(for: account, in: root)
            try PersistenceFixtures.plant(try HistoryLog.encode([point]), at: line)

            let loaded = try storage.loadHistory(accountID: account)

            #expect(loaded == [point])
            #expect(!FileManager.default.fileExists(atPath: legacy.path))
        }
    }

    @Test func deletingHistoryRemovesTheEarlierFormatToo() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let legacy = PersistenceFixtures.legacyHistoryFile(for: account, in: root)
            try PersistenceFixtures.plant(try legacyBytes([]), at: legacy)
            try storage.appendHistory(PersistenceFixtures.history(), accountID: account)

            try storage.deleteHistory(accountID: account)

            let line = PersistenceFixtures.historyFile(for: account, in: root)
            #expect(!FileManager.default.fileExists(atPath: legacy.path))
            #expect(!FileManager.default.fileExists(atPath: line.path))
        }
    }

    @Test func theFileIsCompactedWhenMoreThan500LinesHaveBeenAppended() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let cap = FileAppStorage.maxHistoryPointsPerAccount

            // Appending the cap at once grows the file by more than 500 lines, so it is compacted at once.
            try storage.appendHistory(samples(cap, ending: now), accountID: account)
            let afterCap = try lineCount(of: file)
            #expect(afterCap == cap)

            // Exactly 500 more lines do not yet trigger a compaction, so the file holds the cap plus 500.
            let more = (1...500).map { step in
                HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(Double(step)), usedFraction: 0.6)
            }
            try storage.appendHistory(more, accountID: account)
            let beforeCompaction = try lineCount(of: file)
            #expect(beforeCompaction == cap + 500)

            // One more line makes the growth 501, and the file is compacted back to the cap, keeping the newest samples.
            let extra = HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(501), usedFraction: 0.7)
            try storage.appendHistory([extra], accountID: account)
            let afterCompaction = try lineCount(of: file)
            #expect(afterCompaction == cap)
            let stored = try storage.loadHistory(accountID: account)
            #expect(stored.count == cap)
            #expect(stored.last == extra)
            #expect(stored.first?.timestamp == now.addingTimeInterval(-5_498))
        }
    }

    @Test func aCompactionDropsSamplesThatHaveAgedOutOfTheRetentionPeriod() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let early = FileAppStorage(directory: folder, now: { now })
            let old = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-40 * 86_400), usedFraction: 0.3)
            try early.appendHistory([old], accountID: account)
            let before = try lineCount(of: file)
            #expect(before == 1)

            // Ten days later the sample is 50 days old. An append only appends; loading the file compacts it, which drops the sample.
            let laterNow = now.addingTimeInterval(10 * 86_400)
            let later = FileAppStorage(directory: folder, now: { laterNow })
            let fresh = HistoryPoint(windowID: "weekly", timestamp: laterNow, usedFraction: 0.4)
            try later.appendHistory([fresh], accountID: account)
            let appended = try lineCount(of: file)
            let loaded = try later.loadHistory(accountID: account)
            let after = try lineCount(of: file)

            #expect(appended == 2)
            #expect(after == 1)
            #expect(loaded == [fresh])
        }
    }

    @Test func anOrdinaryAppendLeavesTheEarlierContentOfTheFileAsItWas() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            // The earlier sample is 40 days old at its append, so a compaction ten days later would drop it.
            let early = FileAppStorage(directory: folder, now: { now })
            let old = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-40 * 86_400), usedFraction: 0.3)
            try early.appendHistory([old], accountID: account)
            let before = try Data(contentsOf: file)

            let laterNow = now.addingTimeInterval(10 * 86_400)
            let later = FileAppStorage(directory: folder, now: { laterNow })
            let fresh = HistoryPoint(windowID: "weekly", timestamp: laterNow, usedFraction: 0.4)
            try later.appendHistory([fresh], accountID: account)
            let after = try Data(contentsOf: file)

            let lines = try lineCount(of: file)
            #expect(after.starts(with: before))
            #expect(lines == 2)
        }
    }

    @Test func anAppendOfSamplesOlderThanTheRetentionPeriodWritesNoFile() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let stale = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-46 * 86_400), usedFraction: 0.1)
            try storage.appendHistory([stale], accountID: account)
            let exists = FileManager.default.fileExists(atPath: PersistenceFixtures.historyFile(for: account, in: root).path)
            #expect(!exists)
        }
    }

    @Test func anUndecodableLineIsLeftOutReportedOnceAndKeptInACopy() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let good1 = #"{"windowID":"weekly","timestamp":1791734000,"usedFraction":0.4}"#
            let good2 = #"{"windowID":"weekly","timestamp":1791734060,"usedFraction":0.5}"#
            let original = Data("\(good1)\nnot a sample\n\n\(good2)\n".utf8)
            try PersistenceFixtures.plant(original, at: file)

            let loaded = try storage.loadHistory(accountID: account)
            #expect(loaded.map(\.usedFraction) == [0.4, 0.5])
            #expect(storage.consumeLoadNotices() == [
                "1 usage sample of an agent could not be read and was left out. A copy of the original file was kept in Cupo’s data folder.",
            ])
            let folder = file.deletingLastPathComponent()
            let copies = try PersistenceFixtures.quarantined(named: file.lastPathComponent, in: folder)
            #expect(copies.count == 1)
            let copy = try #require(copies.first)
            #expect(try Data(contentsOf: copy) == original)
            let lines = try lineCount(of: file)
            #expect(lines == 2)

            // A second load reports nothing new and keeps no second copy.
            _ = try storage.loadHistory(accountID: account)
            #expect(storage.consumeLoadNotices().isEmpty)
            let afterSecondLoad = try PersistenceFixtures.quarantined(named: file.lastPathComponent, in: folder)
            #expect(afterSecondLoad.count == 1)
        }
    }

    @Test func aTornLastLineIsNotJoinedToTheNextAppend() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("torn.jsonl")
            try PersistenceFixtures.plant(Data("complete\npartial".utf8), at: file)
            let store = JSONDocumentStore(clock: { now }, mayChangeFiles: true)

            try store.appendBytes(Data("next\n".utf8), to: file)

            let bytes = try Data(contentsOf: file)
            #expect(bytes == Data("complete\npartial\nnext\n".utf8))
        }
    }

    @Test func aTokenLedgerIsReadBackAndStoredOwnerOnly() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let missing = try storage.loadTokenLedger()
            #expect(missing == nil)

            let data = Data("{\"version\":1,\"files\":{}}".utf8)
            try storage.saveTokenLedger(data)

            let loaded = try storage.loadTokenLedger()
            #expect(loaded == data)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("token-ledger.json")
            let mode = try PersistenceFixtures.mode(of: file)
            #expect(mode == 0o600)
        }
    }

    @Test func aTokenLedgerIsNeverWrittenIntoAnotherToolsFolder() async throws {
        try await PersistenceFixtures.withFolder { home in
            let claudeHome = home.appendingPathComponent(".claude", isDirectory: true)
            try FileManager.default.createDirectory(at: claudeHome, withIntermediateDirectories: true)
            let storage = FileAppStorage(directory: claudeHome, now: { now }, homeDirectory: home)

            #expect(throws: PersistenceError.self) { try storage.saveTokenLedger(Data("{}".utf8)) }
            let ledger = claudeHome.appendingPathComponent("token-ledger.json")
            #expect(!FileManager.default.fileExists(atPath: ledger.path))
            let loaded = try storage.loadTokenLedger()
            #expect(loaded == nil)
        }
    }

    @Test func theDataFolderIsReportedAsTheStorageFolder() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            #expect(storage.dataFolderURL() == PersistenceFixtures.dataFolder(in: root))
        }
    }

    @Test func aFolderThatIsCreatedAgainIsLockedBeforeTheCopyWritesToIt() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let first = PersistenceFixtures.storage(in: root)
            #expect(first.claimDataFolder())
            try first.saveSettings(AppSettings())

            try FileManager.default.removeItem(at: folder)
            try first.saveSettings(PersistenceFixtures.customizedSettings())

            let second = PersistenceFixtures.storage(in: root)
            #expect(!second.claimDataFolder())
        }
    }

    @Test func aCopyThatFindsTheFolderClaimedByAnotherCopyWritesNothingUntilThatCopyQuits() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let accountsFile = folder.appendingPathComponent("accounts.json")
            let first = PersistenceFixtures.storage(in: root)
            #expect(first.claimDataFolder())
            try first.saveSettings(AppSettings())

            try FileManager.default.removeItem(at: folder)
            var second: FileAppStorage? = PersistenceFixtures.storage(in: root)
            #expect(second?.claimDataFolder() == true)

            #expect(throws: PersistenceError.self) { try first.saveAccounts(PersistenceFixtures.accounts()) }
            #expect(!FileManager.default.fileExists(atPath: accountsFile.path))

            second = nil
            try first.saveAccounts(PersistenceFixtures.accounts())
            let loaded = try first.loadAccounts()
            #expect(loaded == PersistenceFixtures.accounts())
        }
    }

    @Test func aCopyThatFindsTheFolderClaimedByAnotherCopyDoesNotMigrateHistoryInIt() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let first = PersistenceFixtures.storage(in: root)
            #expect(first.claimDataFolder())

            try FileManager.default.removeItem(at: folder)
            let second = PersistenceFixtures.storage(in: root)
            #expect(second.claimDataFolder())
            // The folder now belongs to the second copy, which has an earlier-format history file of an account.
            let legacy = PersistenceFixtures.legacyHistoryFile(for: account, in: root)
            let old = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-3_600), usedFraction: 0.2)
            try PersistenceFixtures.plant(try legacyBytes([old]), at: legacy)

            // Reading the history would migrate that file, a write only the holder of the folder may make.
            _ = try first.loadHistory(accountID: account)

            #expect(FileManager.default.fileExists(atPath: legacy.path))
            #expect(!FileManager.default.fileExists(atPath: PersistenceFixtures.historyFile(for: account, in: root).path))
        }
    }

    @Test func aCopyThatFindsTheFolderClaimedByAnotherCopyDoesNotDeleteHistoryInIt() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let first = PersistenceFixtures.storage(in: root)
            #expect(first.claimDataFolder())

            try FileManager.default.removeItem(at: folder)
            let second = PersistenceFixtures.storage(in: root)
            #expect(second.claimDataFolder())
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let kept = HistoryPoint(windowID: "weekly", timestamp: now, usedFraction: 0.3)
            try PersistenceFixtures.plant(try HistoryLog.encode([kept]), at: file)

            #expect(throws: PersistenceError.self) { try first.deleteHistory(accountID: account) }
            #expect(FileManager.default.fileExists(atPath: file.path))
        }
    }
}
