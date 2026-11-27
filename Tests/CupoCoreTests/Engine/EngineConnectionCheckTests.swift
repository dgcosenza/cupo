import Foundation
import Testing
@testable import CupoCore

/// The editor’s connection check: what it reports for each kind of outcome, and that it changes no state.
@MainActor
@Suite struct EngineConnectionCheckTests {
    private func makeHarness() -> (EngineHarness, AgentAccount) {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        return (EngineHarness(storage: InMemoryAppStorage(accounts: [account])), account)
    }

    @Test func aCancelledCheckIsReportedAsANetworkFailureInPlainWords() async {
        let (harness, account) = makeHarness()
        await harness.script.queue([.cancelled], for: account.id)

        let result = await harness.model.testConnection(for: account)

        guard case .failure(let error) = result else {
            Issue.record("A cancelled check returned a reading.")
            return
        }
        #expect(error == .network("The check was cancelled."))
        #expect(harness.model.snapshot(for: account.id) == nil)
        #expect(harness.model.isRefreshing(account.id) == false)
    }

    @Test func anUnexpectedErrorIsStillReportedAsUnexpected() async {
        let (harness, account) = makeHarness()
        await harness.script.queue([.foreignError], for: account.id)

        let result = await harness.model.testConnection(for: account)

        guard case .failure(let error) = result else {
            Issue.record("A foreign error returned a reading.")
            return
        }
        #expect(error == .invalidResponse("Unexpected error."))
    }
}
