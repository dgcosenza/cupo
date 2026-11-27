import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Overview text")
struct OverviewTextTests {
    static let now = Date(timeIntervalSince1970: 1_791_734_000)

    @Test("Agent counts are singular for one agent and plural otherwise")
    func agentCounts() {
        #expect(OverviewText.agentCount(0) == "0 agents")
        #expect(OverviewText.agentCount(1) == "1 agent")
        #expect(OverviewText.agentCount(6) == "6 agents")
    }

    @Test("The subtitle reports the newest successful refresh, and is absent before any success")
    func updatedSubtitle() {
        #expect(OverviewText.updatedSubtitle(snapshots: [], now: Self.now) == nil)

        let failedOnly = UsageSnapshot(accountID: UUID(), fetchedAt: Self.now, status: .failed("Timed out."), source: .liveAPI)
        #expect(OverviewText.updatedSubtitle(snapshots: [failedOnly], now: Self.now) == nil)

        let older = UsageSnapshot(accountID: UUID(), fetchedAt: Self.now, lastSuccessAt: Self.now.addingTimeInterval(-3600), status: .ok, source: .liveAPI)
        let newer = UsageSnapshot(accountID: UUID(), fetchedAt: Self.now, lastSuccessAt: Self.now.addingTimeInterval(-120), status: .ok, source: .liveAPI)
        #expect(OverviewText.updatedSubtitle(snapshots: [older, newer, failedOnly], now: Self.now) == "Updated 2m ago")
    }

    @Test("The next-reset detail names the agent and the window")
    func nextResetDetail() {
        #expect(OverviewText.nextResetDetail(accountName: "Codex", windowTitle: "5-hour window") == "Codex · 5-hour window")
    }
}
