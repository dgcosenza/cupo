import Foundation
import Testing
@testable import CupoCore

@Suite struct MenuBarSummaryTests {
    /// Sunday 11 October 2026, 15:00 in Buenos Aires.
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    private let claudeID = "00000000-0000-4000-8000-0000000000A1"
    private let codexID = "00000000-0000-4000-8000-0000000000A2"
    private let grokID = "00000000-0000-4000-8000-0000000000A3"
    private let customID = "00000000-0000-4000-8000-0000000000A4"

    /// Three enabled agents and one disabled custom agent, each with a current reading.
    /// Claude Code: 5-hour 42%, weekly 61%. Codex: 5-hour 88%, weekly 35%.
    /// Grok Build: weekly 100%. Custom Agent (disabled): 5-hour 99%.
    private func scenario() -> (accounts: [AgentAccount], snapshots: [UUID: UsageSnapshot]) {
        let claude = PresentationFixture.account(claudeID, "Claude Code", .claudeCode, sortIndex: 0)
        let codex = PresentationFixture.account(codexID, "Codex", .codex, sortIndex: 1)
        let grok = PresentationFixture.account(grokID, "Grok Build", .grokBuild, sortIndex: 2)
        let custom = PresentationFixture.account(customID, "Custom Agent", .manual, enabled: false, sortIndex: 3)
        let snapshots = [
            PresentationFixture.snapshot(for: claude, at: now, windows: [
                PresentationFixture.window(id: "five_hour", used: 0.42, resetsAt: now.addingTimeInterval(7_800)),
                PresentationFixture.window(id: "weekly", kind: .weekly, title: "Weekly", used: 0.61,
                                           resetsAt: now.addingTimeInterval(273_600), duration: 604_800),
            ]),
            PresentationFixture.snapshot(for: codex, at: now, windows: [
                PresentationFixture.window(id: "five_hour", used: 0.88, resetsAt: now.addingTimeInterval(5_700)),
                PresentationFixture.window(id: "weekly", kind: .weekly, title: "Weekly", used: 0.35,
                                           resetsAt: now.addingTimeInterval(352_800), duration: 604_800),
            ]),
            PresentationFixture.snapshot(for: grok, at: now, windows: [
                PresentationFixture.window(id: "weekly", kind: .weekly, title: "Weekly", used: 1,
                                           resetsAt: now.addingTimeInterval(97_200), duration: 604_800),
            ]),
            PresentationFixture.snapshot(for: custom, at: now, windows: [
                PresentationFixture.window(id: "five_hour", used: 0.99, resetsAt: now.addingTimeInterval(1_000)),
            ]),
        ]
        var byID: [UUID: UsageSnapshot] = [:]
        for snapshot in snapshots {
            byID[snapshot.accountID] = snapshot
        }
        return ([claude, codex, grok, custom], byID)
    }

    private func settings(
        _ style: MenuBarStyle,
        mode: UsageDisplayMode = .remaining,
        pinned: String? = nil
    ) -> AppSettings {
        var settings = AppSettings()
        settings.menuBarStyle = style
        settings.displayMode = mode
        settings.menuBarAccountID = pinned.flatMap { UUID(uuidString: $0) }
        return settings
    }

    private func summary(_ style: MenuBarStyle, mode: UsageDisplayMode = .remaining, pinned: String? = nil)
        -> MenuBarSummary {
        let world = scenario()
        return MenuBarSummary.make(accounts: world.accounts, snapshots: world.snapshots,
                                   settings: settings(style, mode: mode, pinned: pinned), now: now)
    }

    @Test func mostConstrainedShowsTheHighestUsageAcrossEnabledAgents() {
        // Grok Build’s weekly window is exhausted. The disabled Custom Agent is never considered.
        let result = summary(.mostConstrained)
        #expect(result.usedFraction == 1)
        #expect(result.text == "0%")
        #expect(result.severity == .exhausted)
        #expect(result.accountName == "Grok Build")
        #expect(result.windowTitle == "Weekly")
    }

    @Test func disabledAccountsNeverCountEvenWhenTheyAreMostUsed() {
        let world = scenario()
        let claude = world.accounts[0]
        let custom = world.accounts[3]
        let result = MenuBarSummary.make(
            accounts: [claude, custom],
            snapshots: world.snapshots,
            settings: settings(.mostConstrained),
            now: now
        )
        // Claude Code’s weekly window (61%) is the only enabled candidate; the custom agent (99%) is disabled.
        #expect(result.usedFraction == 0.61)
        #expect(result.accountName == "Claude Code")
    }

    @Test func usedModeShowsTheUsedPercentage() {
        #expect(summary(.mostConstrained, mode: .used).text == "100%")
    }

    @Test func iconOnlyDrawsTheGaugeWithoutText() {
        let result = summary(.iconOnly)
        #expect(result.text == nil)
        #expect(result.usedFraction == 1)
        #expect(result.severity == .exhausted)
        #expect(result.accountName == "Grok Build")
    }

    @Test func pinnedAccountShowsItsMostConstrainedWindow() {
        // Claude Code’s weekly window (61% used) is more constrained than its 5-hour window (42%).
        let result = summary(.pinnedAccount, pinned: claudeID)
        #expect(result.usedFraction == 0.61)
        #expect(result.text == "39%")
        #expect(result.severity == .elevated)
        #expect(result.accountName == "Claude Code")
        #expect(result.windowTitle == "Weekly")
    }

    @Test func pinnedAccountIgnoresTheOtherAgents() {
        // Codex’s 5-hour window: 88% used, so 12% left and the warning severity.
        let result = summary(.pinnedAccount, pinned: codexID)
        #expect(result.text == "12%")
        #expect(result.usedFraction == 0.88)
        #expect(result.severity == .warning)
        #expect(result.accountName == "Codex")
        #expect(result.windowTitle == "5-hour window")
    }

    @Test func aPinnedAccountThatNoLongerExistsFallsBackToMostConstrained() {
        let fallback = summary(.pinnedAccount, pinned: "00000000-0000-4000-8000-0000000000FF")
        #expect(fallback == summary(.mostConstrained))
    }

    @Test func aPinnedDisabledAccountFallsBackToMostConstrained() {
        #expect(summary(.pinnedAccount, pinned: customID) == summary(.mostConstrained))
    }

    @Test func aPinnedAccountWithoutDataShowsAnEmptyGaugeInsteadOfFallingBack() {
        let world = scenario()
        let silent = PresentationFixture.account("00000000-0000-4000-8000-0000000000B1", "Gemini CLI", .geminiCLI,
                                                 sortIndex: 4)
        let result = MenuBarSummary.make(
            accounts: world.accounts + [silent],
            snapshots: world.snapshots,
            settings: settings(.pinnedAccount, pinned: silent.id.uuidString),
            now: now
        )
        #expect(result.usedFraction == nil)
        #expect(result.text == nil)
        #expect(result.accountName == nil)
    }

    @Test func withoutAnyAccountTheGaugeIsEmpty() {
        let result = MenuBarSummary.make(accounts: [], snapshots: [:], settings: settings(.mostConstrained), now: now)
        #expect(result == MenuBarSummary(usedFraction: nil, text: nil, severity: .normal, accountName: nil,
                                         windowTitle: nil))
    }

    @Test func aResetThatHasPassedLeavesNoReadingToShowInTheMenuBar() {
        // Once the reset has passed the reading is outdated, so the window does not count and the gauge shows no data.
        let account = PresentationFixture.account(claudeID, "Claude Code", .claudeCode)
        let snapshot = PresentationFixture.snapshot(for: account, at: now, windows: [
            PresentationFixture.window(used: 0.9, resetsAt: now.addingTimeInterval(-60)),
        ])
        let result = MenuBarSummary.make(accounts: [account], snapshots: [account.id: snapshot],
                                         settings: settings(.mostConstrained), now: now)
        #expect(result == MenuBarSummary(usedFraction: nil, text: nil, severity: .normal, accountName: nil, windowTitle: nil))
    }

    @Test func disabledWindowsAreSkipped() {
        let account = PresentationFixture.account(codexID, "Codex", .codex)
        let snapshot = PresentationFixture.snapshot(for: account, at: now, windows: [
            PresentationFixture.window(id: "weekly", kind: .weekly, title: "Weekly", used: 1,
                                       resetsAt: now.addingTimeInterval(1_000), disabled: true),
            PresentationFixture.window(id: "five_hour", used: 0.3, resetsAt: now.addingTimeInterval(1_000)),
        ])
        let result = MenuBarSummary.make(accounts: [account], snapshots: [account.id: snapshot],
                                         settings: settings(.mostConstrained), now: now)
        #expect(result.usedFraction == 0.3)
        #expect(result.windowTitle == "5-hour window")
    }

    @Test func aUsageOutsideTheScaleIsDrawnClamped() {
        // QuotaWindow clamps usage when it is created, but the property is writable, and the gauge stays on its scale.
        let account = PresentationFixture.account(claudeID, "Claude Code", .claudeCode)
        var window = PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(1_000))
        window.usedFraction = 1.4
        let snapshot = PresentationFixture.snapshot(for: account, at: now, windows: [window])
        let result = MenuBarSummary.make(accounts: [account], snapshots: [account.id: snapshot],
                                         settings: settings(.mostConstrained), now: now)
        #expect(result.usedFraction == 1)
        #expect(result.text == "0%")
        #expect(result.severity == .exhausted)
    }

    @Test func aTieInUsageAcrossAccountsGoesToTheWindowThatResetsSooner() {
        let late = PresentationFixture.account(claudeID, "Late", .claudeCode, sortIndex: 0)
        let soon = PresentationFixture.account(codexID, "Soon", .codex, sortIndex: 1)
        let snapshots: [UUID: UsageSnapshot] = [
            late.id: PresentationFixture.snapshot(for: late, at: now, windows: [
                PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(500)),
            ]),
            soon.id: PresentationFixture.snapshot(for: soon, at: now, windows: [
                PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(50)),
            ]),
        ]
        for accounts in [[late, soon], [soon, late]] {
            let result = MenuBarSummary.make(accounts: accounts, snapshots: snapshots,
                                             settings: settings(.mostConstrained), now: now)
            #expect(result.accountName == "Soon")
        }
    }

    @Test func aFullTieAcrossAccountsGoesToTheAccountGivenFirst() {
        let first = PresentationFixture.account(claudeID, "First", .claudeCode, sortIndex: 0)
        let second = PresentationFixture.account(codexID, "Second", .codex, sortIndex: 1)
        let snapshots: [UUID: UsageSnapshot] = [
            first.id: PresentationFixture.snapshot(for: first, at: now, windows: [
                PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(500)),
            ]),
            second.id: PresentationFixture.snapshot(for: second, at: now, windows: [
                PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(500)),
            ]),
        ]
        let result = MenuBarSummary.make(accounts: [first, second], snapshots: snapshots,
                                         settings: settings(.mostConstrained), now: now)
        #expect(result.accountName == "First")
    }
}
