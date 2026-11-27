import Foundation
import Testing
@testable import CupoCore

@MainActor
@Suite("Sort agents by name")
struct EngineSortAccountsTests {
    @Test func theAgentsAreReorderedAndRenumbered() async throws {
        let zebra = EngineFixtures.account("Zebra", id: UUID(), sortIndex: 0)
        let alpha = EngineFixtures.account("alpha", id: UUID(), sortIndex: 1,
                                           createdAt: EngineFixtures.start.addingTimeInterval(1))
        let beta = EngineFixtures.account("Beta", id: UUID(), sortIndex: 2,
                                          createdAt: EngineFixtures.start.addingTimeInterval(2))
        let storage = InMemoryAppStorage(accounts: [zebra, alpha, beta], settings: AppSettings())
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        harness.model.sortAccountsByName()

        #expect(harness.model.accounts.map(\.name) == ["alpha", "Beta", "Zebra"])
        #expect(harness.model.accounts.map(\.sortIndex) == [0, 1, 2])
        #expect(try storage.loadAccounts()?.map(\.name) == ["alpha", "Beta", "Zebra"])
    }

    @Test func agentsWithTheSameNameKeepTheirRelativeOrder() async throws {
        let first = EngineFixtures.account("Same", id: UUID(), sortIndex: 0, createdAt: EngineFixtures.start)
        let second = EngineFixtures.account("Same", id: UUID(), sortIndex: 1,
                                            createdAt: EngineFixtures.start.addingTimeInterval(60))
        let storage = InMemoryAppStorage(accounts: [second, first], settings: AppSettings())
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        harness.model.sortAccountsByName()

        #expect(harness.model.accounts.map(\.id) == [first.id, second.id])
    }

    @Test func anAlreadySortedListIsLeftAsItIs() async throws {
        let alpha = EngineFixtures.account("Alpha", id: UUID(), sortIndex: 0)
        let beta = EngineFixtures.account("Beta", id: UUID(), sortIndex: 1)
        let storage = InMemoryAppStorage(accounts: [alpha, beta], settings: AppSettings())
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let before = harness.model.accounts

        harness.model.sortAccountsByName()

        #expect(harness.model.accounts == before)
    }
}
