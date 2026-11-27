import Foundation
import Testing
@testable import CupoCore

@Suite struct FileAppStorageConcurrencyTests {
    @Test func concurrentAppendsFromSeveralTasksLoseNothing() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let now = PersistenceFixtures.now
            let taskCount = 8
            let appendsPerTask = 25

            try await withThrowingTaskGroup(of: Void.self) { group in
                for task in 0..<taskCount {
                    group.addTask {
                        for index in 0..<appendsPerTask {
                            let offset = Double(task * appendsPerTask + index + 1)
                            let point = HistoryPoint(windowID: "five_hour",
                                                     timestamp: now.addingTimeInterval(-offset),
                                                     usedFraction: 0.5)
                            try storage.appendHistory([point], accountID: account)
                        }
                    }
                }
                try await group.waitForAll()
            }

            let stored = try storage.loadHistory(accountID: account)
            let expected = Set((1...(taskCount * appendsPerTask)).map { now.addingTimeInterval(-Double($0)) })
            #expect(stored.count == taskCount * appendsPerTask)
            #expect(Set(stored.map(\.timestamp)) == expected)
        }
    }

    @Test func concurrentWritesAndReadsNeverSeeAPartialDocument() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let intervals = AppSettings.allowedRefreshIntervals

            try await withThrowingTaskGroup(of: Void.self) { group in
                for index in 0..<8 {
                    group.addTask {
                        var settings = AppSettings()
                        settings.refreshIntervalSeconds = intervals[index % intervals.count]
                        try storage.saveSettings(settings)
                    }
                    group.addTask {
                        _ = try storage.loadSettings()
                    }
                }
                try await group.waitForAll()
            }

            // A read that caught a half-written file would have moved it aside as corrupt.
            let folder = PersistenceFixtures.dataFolder(in: root)
            let quarantined = try PersistenceFixtures.quarantined(named: "settings.json", in: folder)
            #expect(quarantined.isEmpty)
            let final = try storage.loadSettings()
            #expect(intervals.contains(final.refreshIntervalSeconds))
        }
    }
}
