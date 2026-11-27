import Foundation
import Testing
@testable import CupoCore

/// A hand-maintained agent in demo mode answers with the windows of its own record, as the live provider does, so an
/// agent the user adds or updates there reads the way the user left it.
@Suite struct DemoManualAgentTests {
    /// Sunday 11 October 2026, 15:00 in Buenos Aires.
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    private func answer(for account: AgentAccount) async throws -> ProviderReading {
        let provider = try #require(DemoData.registry().provider(for: account.provider))
        return try await provider.fetchUsage(for: account, in: PresentationTestEnvironment.make(now: now))
    }

    @Test func anAgentAddedInDemoModeReadsTheUsageTheUserEntered() async throws {
        // An agent added in demo mode has no catalogue entry of its own, so its reading must come from its windows. The
        // usage is entered now, as the Update Usage sheet records it: a window's first period starts with the agent.
        var added = AccountFactory.makeAccount(kind: .geminiApp, existing: [], now: now)
        added.manualWindows[0].usedPercent = 40
        added.manualWindows[0].usedUpdatedAt = now
        let reading = try await answer(for: added)
        let fiveHour = try #require(reading.windows.first { $0.kind == .fiveHour })
        #expect(fiveHour.usedFraction == 0.4)
        #expect(fiveHour.note == nil)
        #expect(reading.dataAsOf == now)
    }

    @Test func anAgentAddedInDemoModeKeepsItsWindowsUntilUsageIsEntered() async throws {
        let added = AccountFactory.makeAccount(kind: .manual, existing: [], now: now)
        let reading = try await answer(for: added)
        #expect(reading.windows.count == 2)
        #expect(reading.windows.allSatisfy { $0.note == WindowNotes.notEntered && $0.usedFraction == 0 })
        #expect(reading.dataAsOf == nil)
    }

    @Test func anAgentWithoutWindowsSaysThatItNeedsOne() async throws {
        let bare = AgentAccount(name: "Empty", provider: .manual)
        do {
            _ = try await answer(for: bare)
            Issue.record("A hand-maintained agent without windows returned a reading.")
        } catch let error as ProviderError {
            #expect(error == .unavailable("Add at least one window to this agent."))
        }
    }
}
