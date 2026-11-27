import Foundation
import Testing
@testable import CupoCore

@Suite struct OverviewSummaryTests {
    /// Sunday 11 October 2026, 15:00 in Buenos Aires.
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    private func account(_ suffix: String, _ name: String, _ provider: ProviderKind,
                         enabled: Bool = true) -> AgentAccount {
        PresentationFixture.account("00000000-0000-4000-8000-0000000000\(suffix)", name, provider, enabled: enabled)
    }

    private func snapshot(_ account: AgentAccount, _ windows: [QuotaWindow],
                          status: SnapshotStatus = .ok) -> UsageSnapshot {
        PresentationFixture.snapshot(for: account, at: now, windows: windows, status: status)
    }

    private func window(_ id: String, _ title: String, used: Double, resetIn: TimeInterval?,
                        kind: WindowKind = .fiveHour, disabled: Bool = false) -> QuotaWindow {
        PresentationFixture.window(id: id, kind: kind, title: title, used: used,
                                   resetsAt: resetIn.map { now.addingTimeInterval($0) }, disabled: disabled)
    }

    @Test func countsEnabledAccountsAndFlagsThoseNeedingAttention() {
        let claude = account("A1", "Claude Code", .claudeCode)
        let codex = account("A2", "Codex", .codex)
        let grok = account("A3", "Grok Build", .grokBuild)
        let gemini = account("A4", "Gemini CLI", .geminiCLI)
        let custom = account("A5", "Custom Agent", .manual, enabled: false)
        let summary = OverviewSummary.make(
            accounts: [claude, codex, grok, gemini, custom],
            snapshots: [
                claude.id: snapshot(claude, [window("five_hour", "5-hour window", used: 0.42, resetIn: 7_800)]),
                codex.id: snapshot(codex, [window("five_hour", "5-hour window", used: 0.88, resetIn: 5_700)]),
                grok.id: snapshot(grok, [window("weekly", "Weekly", used: 0.2, resetIn: 100_000, kind: .weekly)],
                                  status: .failed("The provider did not answer.")),
                custom.id: snapshot(custom, [window("five_hour", "5-hour window", used: 1, resetIn: 60)]),
            ],
            now: now
        )
        // Four accounts are enabled. Codex is at warning; Grok Build’s last attempt failed. Gemini CLI has no
        // snapshot yet, so it has no status to report. The disabled custom agent is ignored entirely.
        #expect(summary.trackedCount == 4)
        #expect(summary.attentionCount == 2)
    }

    @Test func attentionItemsNameTheAccountAndTheReason() {
        let claude = account("A1", "Claude Code", .claudeCode)
        let codex = account("A2", "Codex", .codex)
        let grok = account("A3", "Grok Build", .grokBuild)
        let summary = OverviewSummary.make(
            accounts: [claude, codex, grok],
            snapshots: [
                claude.id: snapshot(claude, [window("five_hour", "5-hour window", used: 0.91, resetIn: 7_800)]),
                codex.id: snapshot(codex, [window("weekly", "Weekly", used: 0.2, resetIn: 100_000, kind: .weekly)],
                                      status: .needsAuthentication("Sign in to OpenCode")),
                grok.id: snapshot(grok, [window("weekly", "Weekly", used: 0.4, resetIn: 100_000, kind: .weekly)]),
            ],
            now: now
        )
        #expect(summary.attentionCount == 2)
        #expect(summary.attentionItems == [
            OverviewSummary.AttentionItem(accountID: claude.id, accountName: "Claude Code", windowTitle: "5-hour window",
                                          reason: "91% used"),
            OverviewSummary.AttentionItem(accountID: codex.id, accountName: "Codex", windowTitle: nil,
                                          reason: "Needs sign-in"),
        ])
    }

    @Test func twoAgentsWithTheSameNameHaveDistinctAttentionItems() {
        let first = account("A1", "Codex", .codex)
        let second = account("A2", "Codex", .codex)
        let summary = OverviewSummary.make(
            accounts: [first, second],
            snapshots: [
                first.id: snapshot(first, [window("five_hour", "5-hour window", used: 0.95, resetIn: 60)]),
                second.id: snapshot(second, [window("five_hour", "5-hour window", used: 0.95, resetIn: 60)]),
            ],
            now: now
        )
        #expect(summary.attentionItems.count == 2)
        #expect(summary.attentionItems[0].id != summary.attentionItems[1].id)
    }

    @Test func nextResetIsTheSoonestResetOfAWindowInUseAcrossEnabledAccounts() {
        let claude = account("A1", "Claude Code", .claudeCode)
        let codex = account("A2", "Codex", .codex)
        let custom = account("A5", "Custom Agent", .manual, enabled: false)
        let summary = OverviewSummary.make(
            accounts: [claude, codex, custom],
            snapshots: [
                claude.id: snapshot(claude, [window("five_hour", "5-hour window", used: 0.42, resetIn: 7_800)]),
                codex.id: snapshot(codex, [window("five_hour", "5-hour window", used: 0.88, resetIn: 5_700)]),
                custom.id: snapshot(custom, [window("five_hour", "5-hour window", used: 0.9, resetIn: 60)]),
            ],
            now: now
        )
        #expect(summary.nextReset == OverviewSummary.UpcomingReset(
            accountName: "Codex", windowTitle: "5-hour window", date: now.addingTimeInterval(5_700)
        ))
    }

    @Test func aWindowAtEightyPercentNeedsAttentionAndSeventyNinePercentDoesNot() {
        let calm = account("B1", "Calm", .claudeCode)
        let busy = account("B2", "Busy", .codex)
        let below = OverviewSummary.make(
            accounts: [calm, busy],
            snapshots: [
                calm.id: snapshot(calm, [window("five_hour", "5-hour window", used: 0.79, resetIn: 900)]),
                busy.id: snapshot(busy, [window("five_hour", "5-hour window", used: 0.80, resetIn: 900)]),
            ],
            now: now
        )
        #expect(below.attentionCount == 1)
    }

    @Test func aResetThatHasPassedDoesNotNeedAttention() {
        let claude = account("C1", "Claude Code", .claudeCode)
        let summary = OverviewSummary.make(
            accounts: [claude],
            snapshots: [claude.id: snapshot(claude, [window("five_hour", "5-hour window", used: 0.95, resetIn: -60)])],
            now: now
        )
        // The reset passed, so the window reads as unused, and there is no upcoming reset to report.
        #expect(summary.attentionCount == 0)
        #expect(summary.nextReset == nil)
        #expect(summary.trackedCount == 1)
    }

    @Test func windowsWithoutUsageOrWithoutAResetAreNotUpcoming() {
        let claude = account("D1", "Claude Code", .claudeCode)
        let summary = OverviewSummary.make(
            accounts: [claude],
            snapshots: [claude.id: snapshot(claude, [
                window("unused", "5-hour window", used: 0, resetIn: 100),
                window("no-reset", "Weekly", used: 0.4, resetIn: nil, kind: .weekly),
            ])],
            now: now
        )
        #expect(summary.nextReset == nil)
    }

    @Test func noEnabledAccountsGivesAnEmptyOverview() {
        let custom = account("E1", "Custom Agent", .manual, enabled: false)
        let summary = OverviewSummary.make(
            accounts: [custom],
            snapshots: [custom.id: snapshot(custom, [window("five_hour", "5-hour window", used: 1, resetIn: 60)])],
            now: now
        )
        #expect(summary == OverviewSummary(trackedCount: 0, attentionCount: 0, attentionItems: [], nextReset: nil))
    }
}
