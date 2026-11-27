import Foundation
import Testing
@testable import CupoCore

@Suite struct FileAppStorageHistoryTests {
    @Test func pointsOlderThanTheRetentionPeriodAreDropped() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let now = PersistenceFixtures.now
            let stale = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-46 * 86_400), usedFraction: 0.1)
            let recent = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-86_400), usedFraction: 0.2)
            try storage.appendHistory([stale, recent], accountID: PersistenceFixtures.accountA)
            let loaded = try storage.loadHistory(accountID: PersistenceFixtures.accountA)
            #expect(loaded == [recent])
        }
    }

    @Test func retentionFollowsTheInjectedClockAsTimePasses() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let now = PersistenceFixtures.now
            let account = PersistenceFixtures.accountA

            let early = FileAppStorage(directory: folder, now: { now })
            let older = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-40 * 86_400), usedFraction: 0.3)
            try early.appendHistory([older], accountID: account)
            let storedEarly = try early.loadHistory(accountID: account)
            #expect(storedEarly == [older])

            // Ten days later the old point is past the 45-day retention, so the next append drops it.
            let laterNow = now.addingTimeInterval(10 * 86_400)
            let later = FileAppStorage(directory: folder, now: { laterNow })
            let fresh = HistoryPoint(windowID: "weekly", timestamp: laterNow, usedFraction: 0.4)
            try later.appendHistory([fresh], accountID: account)
            let storedLater = try later.loadHistory(accountID: account)
            #expect(storedLater == [fresh])
        }
    }

    @Test func aPointExactlyAtTheRetentionBoundaryIsKeptAndOneSecondOlderIsDropped() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let now = PersistenceFixtures.now
            let boundary = HistoryPoint(windowID: "weekly",
                                        timestamp: now.addingTimeInterval(-FileAppStorage.historyRetention),
                                        usedFraction: 0.3)
            let justPast = HistoryPoint(windowID: "weekly",
                                        timestamp: now.addingTimeInterval(-FileAppStorage.historyRetention - 1),
                                        usedFraction: 0.3)
            try storage.appendHistory([justPast, boundary], accountID: PersistenceFixtures.accountA)
            let loaded = try storage.loadHistory(accountID: PersistenceFixtures.accountA)
            #expect(loaded == [boundary])
        }
    }

    @Test func historyIsCappedAtTheNewestPointsAndTheOldestAreDroppedFirst() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let now = PersistenceFixtures.now
            let account = PersistenceFixtures.accountA
            let cap = FileAppStorage.maxHistoryPointsPerAccount

            let existing = (0..<cap).map { index in
                HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-Double(cap - index)),
                             usedFraction: 0.5)
            }
            try storage.appendHistory(existing, accountID: account)
            let newer = (1...10).map { step in
                HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(Double(step)), usedFraction: 0.6)
            }
            try storage.appendHistory(newer, accountID: account)

            let stored = try storage.loadHistory(accountID: account)
            #expect(stored.count == cap)
            #expect(stored.first?.timestamp == now.addingTimeInterval(-Double(cap - 10)))
            #expect(stored.last?.timestamp == now.addingTimeInterval(10))
        }
    }

    @Test func pointsAppendedOutOfOrderAreReturnedOldestFirst() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let now = PersistenceFixtures.now
            let account = PersistenceFixtures.accountA
            let late = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-10), usedFraction: 0.2)
            let early = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-500), usedFraction: 0.1)
            try storage.appendHistory([late], accountID: account)
            try storage.appendHistory([early], accountID: account)
            let loaded = try storage.loadHistory(accountID: account)
            #expect(loaded == [early, late])
        }
    }

    @Test func eachAccountKeepsItsOwnHistory() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let now = PersistenceFixtures.now
            let pointA = HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-60), usedFraction: 0.1)
            let pointB1 = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-120), usedFraction: 0.2)
            let pointB2 = HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-30), usedFraction: 0.3)
            try storage.appendHistory([pointA], accountID: PersistenceFixtures.accountA)
            try storage.appendHistory([pointB1, pointB2], accountID: PersistenceFixtures.accountB)

            let loadedA = try storage.loadHistory(accountID: PersistenceFixtures.accountA)
            #expect(loadedA == [pointA])
            let loadedB = try storage.loadHistory(accountID: PersistenceFixtures.accountB)
            #expect(loadedB == [pointB1, pointB2])

            try storage.deleteHistory(accountID: PersistenceFixtures.accountB)
            let afterDeleteB = try storage.loadHistory(accountID: PersistenceFixtures.accountB)
            #expect(afterDeleteB.isEmpty)
            let afterDeleteA = try storage.loadHistory(accountID: PersistenceFixtures.accountA)
            #expect(afterDeleteA == [pointA])
        }
    }

    @Test func deletingHistoryForAnAccountWithoutAnyIsNotAnError() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.deleteHistory(accountID: PersistenceFixtures.accountC)
            let loaded = try storage.loadHistory(accountID: PersistenceFixtures.accountC)
            #expect(loaded.isEmpty)
        }
    }

    @Test func anEmptyAppendChangesNothingOnDisk() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.appendHistory([], accountID: PersistenceFixtures.accountA)
            #expect(!FileManager.default.fileExists(atPath: PersistenceFixtures.dataFolder(in: root).path))
        }
    }

    @Test func aHandEditedUnsortedHistoryFileIsReturnedSorted() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let lines = """
            {"windowID": "five_hour", "timestamp": 1791734000, "usedFraction": 0.5}
            {"windowID": "five_hour", "timestamp": 1791733000, "usedFraction": 0.4}

            """
            try PersistenceFixtures.plant(Data(lines.utf8), at: PersistenceFixtures.historyFile(for: account, in: root))

            let loaded = try storage.loadHistory(accountID: account)
            let timestamps = loaded.map(\.timestamp)
            #expect(timestamps == [Date(timeIntervalSince1970: 1_791_733_000), Date(timeIntervalSince1970: 1_791_734_000)])
        }
    }

    @Test func aHistoryFileInTheEarlierFormatIsMigratedOnLoadAndRemoved() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let json = #"""
            [
              {"windowID": "five_hour", "timestamp": 1791734000, "usedFraction": 0.5},
              {"windowID": "five_hour", "timestamp": 1791733000, "usedFraction": 0.4}
            ]
            """#
            let legacy = PersistenceFixtures.legacyHistoryFile(for: account, in: root)
            try PersistenceFixtures.plant(Data(json.utf8), at: legacy)

            let loaded = try storage.loadHistory(accountID: account)

            let timestamps = loaded.map(\.timestamp)
            #expect(timestamps == [Date(timeIntervalSince1970: 1_791_733_000), Date(timeIntervalSince1970: 1_791_734_000)])
            #expect(!FileManager.default.fileExists(atPath: legacy.path))
            let lineFile = try Data(contentsOf: PersistenceFixtures.historyFile(for: account, in: root))
            #expect(HistoryLog.decode(lineFile).value == loaded)
        }
    }

    @Test func appendingToACorruptHistoryFileKeepsItsUnreadableBytesInACopy() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let garbage = Data("not history".utf8)
            try PersistenceFixtures.plant(garbage, at: file)

            let point = HistoryPoint(windowID: "weekly", timestamp: PersistenceFixtures.now, usedFraction: 0.7)
            try storage.appendHistory([point], accountID: account)
            let loaded = try storage.loadHistory(accountID: account)
            #expect(loaded == [point])
            let quarantined = try PersistenceFixtures.quarantined(named: file.lastPathComponent,
                                                                  in: file.deletingLastPathComponent())
            #expect(quarantined.count == 1)
            let copy = try #require(quarantined.first)
            let bytes = try Data(contentsOf: copy)
            // An append only adds lines, so the unreadable line is still in the file when the load compacts it. The copy holds
            // the file as it was then: the unreadable bytes first, unchanged, followed by the sample appended after them.
            #expect(bytes.starts(with: garbage))
        }
    }

    @Test func exactlyTheCapIsKeptWithoutDroppingAnyPoint() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let now = PersistenceFixtures.now
            let account = PersistenceFixtures.accountA
            let cap = FileAppStorage.maxHistoryPointsPerAccount
            let points = (0..<cap).map { index in
                HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-Double(cap - index)),
                             usedFraction: 0.5)
            }
            try storage.appendHistory(points, accountID: account)
            let stored = try storage.loadHistory(accountID: account)
            #expect(stored.count == cap)
            #expect(stored == points)
        }
    }

    @Test func anUnreachableHistoryFileThrowsInsteadOfReadingAsEmpty() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            try PersistenceFixtures.plant(Data("[]".utf8), at: file)
            let historyFolder = file.deletingLastPathComponent()
            try PersistenceFixtures.setMode(0, of: historyFolder)
            defer { try? PersistenceFixtures.setMode(0o700, of: historyFolder) }

            #expect(throws: PersistenceError.self) { try storage.loadHistory(accountID: account) }
            try PersistenceFixtures.setMode(0o700, of: historyFolder)
            #expect(FileManager.default.fileExists(atPath: file.path))
        }
    }

    @Test func deletingHistoryKeepsACopyOfAnUndecodableLineBeforeRemovingTheFile() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let garbage = Data("not history".utf8)
            try PersistenceFixtures.plant(garbage, at: file)

            try storage.deleteHistory(accountID: account)
            #expect(!FileManager.default.fileExists(atPath: file.path))
            let quarantined = try PersistenceFixtures.quarantined(named: file.lastPathComponent,
                                                                  in: file.deletingLastPathComponent())
            #expect(quarantined.count == 1)
            let copy = try #require(quarantined.first)
            let bytes = try Data(contentsOf: copy)
            #expect(bytes == garbage)
        }
    }

    @Test func deletingHistoryThatCannotBeReachedThrowsAndKeepsTheFile() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            try storage.appendHistory(PersistenceFixtures.history(), accountID: account)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let historyFolder = file.deletingLastPathComponent()
            let before = try Data(contentsOf: file)
            try PersistenceFixtures.setMode(0, of: historyFolder)
            defer { try? PersistenceFixtures.setMode(0o700, of: historyFolder) }

            #expect(throws: PersistenceError.self) { try storage.deleteHistory(accountID: account) }
            try PersistenceFixtures.setMode(0o700, of: historyFolder)
            let after = try Data(contentsOf: file)
            #expect(after == before)
        }
    }

    @Test func deletingHistoryFromAReadOnlyFolderThrowsWithAMessageAboutDeleting() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            try storage.appendHistory(PersistenceFixtures.history(), accountID: account)
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let historyFolder = file.deletingLastPathComponent()
            try PersistenceFixtures.setMode(0o500, of: historyFolder)
            defer { try? PersistenceFixtures.setMode(0o700, of: historyFolder) }

            do {
                try storage.deleteHistory(accountID: account)
                Issue.record("Deleting a file in a read-only folder should throw.")
            } catch {
                #expect(error is PersistenceError)
                #expect(error.localizedDescription.contains("delete"))
            }
            try PersistenceFixtures.setMode(0o700, of: historyFolder)
            #expect(FileManager.default.fileExists(atPath: file.path))
        }
    }

    @Test func storageLimitsMatchTheSpecification() {
        #expect(FileAppStorage.historyRetention == 45 * 24 * 60 * 60)
        #expect(FileAppStorage.maxHistoryPointsPerAccount == 6000)
    }
}

@Suite struct HistoryMergeTests {
    @Test func equalTimestampsKeepTheirArrivalOrder() {
        let instant = Date(timeIntervalSince1970: 1_000)
        let first = HistoryPoint(windowID: "a", timestamp: instant, usedFraction: 0.1)
        let second = HistoryPoint(windowID: "b", timestamp: instant, usedFraction: 0.2)
        let earlier = HistoryPoint(windowID: "c", timestamp: Date(timeIntervalSince1970: 500), usedFraction: 0.3)
        #expect(HistoryMerge.sorted([first, second, earlier]) == [earlier, first, second])
    }

    @Test func mergeDropsStalePointsAndKeepsOnlyTheNewestWithinTheCap() {
        let now = Date(timeIntervalSince1970: 10_000)
        let stale = HistoryPoint(windowID: "w", timestamp: now.addingTimeInterval(-100), usedFraction: 0.1)
        let kept = HistoryPoint(windowID: "w", timestamp: now.addingTimeInterval(-50), usedFraction: 0.2)
        let added = HistoryPoint(windowID: "w", timestamp: now, usedFraction: 0.3)

        let merged = HistoryMerge.merged(stored: [stale, kept], appending: [added], now: now,
                                         retention: 60, cap: 2)
        #expect(merged == [kept, added])

        let capped = HistoryMerge.merged(stored: [kept], appending: [added], now: now,
                                         retention: 600, cap: 1)
        #expect(capped == [added])
    }
}
