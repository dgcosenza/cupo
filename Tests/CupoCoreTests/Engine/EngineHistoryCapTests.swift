import Foundation
import Testing
@testable import CupoCore

/// While storage refuses writes, the in-memory history still follows the retention and cap rules (F12).
@MainActor
@Suite struct EngineHistoryCapTests {
    private let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)

    @Test func inMemoryHistoryKeepsTheCapWhileStorageRefusesWrites() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: [account]))
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        storage.setFailingSaves(true)
        let start = harness.clock.now
        let points = (0..<(FileAppStorage.maxHistoryPointsPerAccount + 10)).map { index in
            HistoryPoint(windowID: "five_hour", timestamp: start.addingTimeInterval(Double(index)), usedFraction: 0.5)
        }

        harness.model.appendHistory(points, for: account.id)

        let kept = harness.model.history(for: account.id, windowID: "five_hour")
        #expect(kept.count == FileAppStorage.maxHistoryPointsPerAccount)
        #expect(kept.first?.timestamp == start.addingTimeInterval(10))
        #expect(harness.model.lastStorageError == "Cupo could not save the usage history.")
    }

    @Test func samplesPastTheRetentionAreDroppedInMemoryWhileStorageRefusesWrites() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: [account]))
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        storage.setFailingSaves(true)
        let start = harness.clock.now
        let stale = HistoryPoint(windowID: "five_hour", timestamp: start.addingTimeInterval(-46 * 24 * 3600), usedFraction: 0.2)
        let fresh = HistoryPoint(windowID: "five_hour", timestamp: start, usedFraction: 0.3)

        harness.model.appendHistory([stale, fresh], for: account.id)

        #expect(harness.model.history(for: account.id, windowID: "five_hour").map(\.usedFraction) == [0.3])
    }

    @Test func samplesThatCouldNotBeSavedAreWrittenWithTheNextAppend() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: [account]))
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let start = harness.clock.now
        let first = HistoryPoint(windowID: "five_hour", timestamp: start, usedFraction: 0.2)
        let second = HistoryPoint(windowID: "five_hour", timestamp: start.addingTimeInterval(60), usedFraction: 0.4)

        storage.setFailingSaves(true)
        harness.model.appendHistory([first], for: account.id)
        #expect(try storage.loadHistory(accountID: account.id).isEmpty)

        storage.setFailingSaves(false)
        harness.model.appendHistory([second], for: account.id)

        #expect(try storage.loadHistory(accountID: account.id).map(\.timestamp) == [first.timestamp, second.timestamp])
        #expect(harness.model.lastStorageError == nil)
    }
}
