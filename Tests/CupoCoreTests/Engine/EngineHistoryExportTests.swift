import Foundation
import Testing
@testable import CupoCore

@MainActor
@Suite struct EngineHistoryExportTests {
    private let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)

    private func loadedHarness(history: [HistoryPoint] = []) async throws -> (EngineHarness, EngineFlakyStorage) {
        let inner = InMemoryAppStorage(accounts: [account])
        if !history.isEmpty {
            try inner.appendHistory(history, accountID: account.id)
        }
        let storage = EngineFlakyStorage(inner: inner)
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        return (harness, storage)
    }

    @Test func exportsStoredSamplesAsCSV() async throws {
        let point = HistoryPoint(windowID: "five_hour", timestamp: EngineFixtures.start, usedFraction: 0.5)
        let (harness, _) = try await loadedHarness(history: [point])

        let csv = try await harness.model.usageHistoryCSV()

        #expect(csv.hasPrefix(UsageHistoryExport.header + "\n"))
        #expect(csv.contains("Codex,codex,five_hour,five_hour,50.00,"))
    }

    @Test func reusesTheHistoryCacheWithoutReadingStorageAgain() async throws {
        let point = HistoryPoint(windowID: "five_hour", timestamp: EngineFixtures.start, usedFraction: 0.5)
        let (harness, storage) = try await loadedHarness(history: [point])
        _ = try await harness.model.usageHistoryCSV()

        storage.setFailingLoads(true)
        let csv = try await harness.model.usageHistoryCSV()

        #expect(csv.contains("50.00"))
    }

    @Test func anUnreadableHistoryFailsTheExportInsteadOfLeavingTheAgentOut() async throws {
        let (harness, storage) = try await loadedHarness()
        storage.setFailingLoads(true)

        await #expect(throws: UsageHistoryExportError.unreadableAgents(["Codex"])) {
            try await harness.model.usageHistoryCSV()
        }
    }

    @Test func aNoticeFromALazyHistoryLoadIsShown() async throws {
        let (harness, storage) = try await loadedHarness()
        let notice = "1 usage sample of an agent could not be read and was left out."
        storage.setHistoryLoadNotices([notice])

        _ = harness.model.history(for: account.id, windowID: "five_hour")

        #expect(harness.model.lastStorageError == notice)
    }
}
