import Foundation
import Testing
@testable import CupoCore
@testable import CupoUI

@Suite("Menu bar popover decisions")
struct MenuBarPopoverPresentationTests {
    private let claude = MenuBarFixture.account("Claude Code", .claudeCode, sortIndex: 0)
    private let paused = MenuBarFixture.account("Custom Agent", .manual, enabled: false, sortIndex: 1)
    private let codex = MenuBarFixture.account("Codex", .codex, sortIndex: 2)
    /// The fixture instant, moved back to the minute before it. The footer counts down to the reset’s nearest minute, so these
    /// tests of its countdown use a whole minute; the rounding itself is tested in ResetAgreementTests.
    private let minute = MenuBarFixture.now.addingTimeInterval(-20)

    @Test("Only enabled agents are listed, in the order the user arranged them")
    func listsEnabledAgentsInOrder() {
        let listed = MenuBarPopoverPresentation.listedAccounts([claude, paused, codex])
        #expect(listed.map(\.id) == [claude.id, codex.id])
    }

    @Test("Until the saved agents are read the list is loading, and never claims there are none")
    func loadingBeforeTheAgentsAreRead() {
        #expect(MenuBarPopoverPresentation.emptyState(for: [], hasLoaded: false) == .loading)
        #expect(MenuBarPopoverPresentation.emptyState(for: [codex], hasLoaded: false) == .loading)
    }

    @Test("With no agents at all, once they are read, the list says there are none")
    func noAgents() {
        #expect(MenuBarPopoverPresentation.emptyState(for: [], hasLoaded: true) == .noAccounts)
    }

    @Test("With agents that are all paused the list says so")
    func allPaused() {
        #expect(MenuBarPopoverPresentation.emptyState(for: [paused], hasLoaded: true) == .allPaused)
    }

    @Test("When an agent is enabled the list has something to show, so there is no empty state")
    func noEmptyStateWhenListed() {
        #expect(MenuBarPopoverPresentation.emptyState(for: [paused, codex], hasLoaded: true) == nil)
    }

    @Test("Refresh All has work only when an agent is enabled")
    func refreshAllNeedsAnEnabledAgent() {
        #expect(!MenuBarPopoverPresentation.canRefreshAll([]))
        #expect(!MenuBarPopoverPresentation.canRefreshAll([paused]))
        #expect(MenuBarPopoverPresentation.canRefreshAll([paused, codex]))
    }

    @Test("The next reset names its agent and window, then counts down to it")
    func nextResetLine() {
        let reset = OverviewSummary.UpcomingReset(
            accountName: "Codex",
            windowTitle: "5-hour window",
            date: minute.addingTimeInterval(4_320)
        )
        #expect(MenuBarPopoverPresentation.nextResetLine(reset, now: minute)
            == "Next reset: Codex · 5-hour window in 1h 12m")
    }

    @Test("Once the reset time has come the line says the window is resetting, never 'in now'")
    func nextResetLineAtTheReset() {
        let reset = OverviewSummary.UpcomingReset(
            accountName: "Codex",
            windowTitle: "5-hour window",
            date: minute
        )
        #expect(MenuBarPopoverPresentation.nextResetLine(reset, now: minute)
            == "Resetting now: Codex · 5-hour window")
        #expect(MenuBarPopoverPresentation.nextResetLine(reset, now: minute.addingTimeInterval(5))
            == "Resetting now: Codex · 5-hour window")
    }

    @Test("A reset one minute away counts down to that minute, and is not read as resetting before it")
    func nextResetLineOneMinuteBeforeTheReset() {
        // A reset a second away would round to the minute that is now, so it reads as resetting; a minute away counts down.
        let reset = OverviewSummary.UpcomingReset(
            accountName: "Codex",
            windowTitle: "5-hour window",
            date: minute.addingTimeInterval(60)
        )
        #expect(MenuBarPopoverPresentation.nextResetLine(reset, now: minute)
            == "Next reset: Codex · 5-hour window in 1m 00s")
    }

    @Test("The popover is 340 points wide and at most 560 points high")
    func popoverSize() {
        #expect(MenuBarPopoverMetrics.width == 340)
        #expect(MenuBarPopoverMetrics.maximumHeight == 560)
    }

    @Test("A short list takes its own height")
    func shortListKeepsItsHeight() {
        #expect(MenuBarPopoverMetrics.listHeight(content: 300, header: 46, footer: 80) == 300)
    }

    @Test("A long list takes what the header and footer leave beneath the maximum, and so scrolls")
    func longListIsCapped() {
        #expect(MenuBarPopoverMetrics.listHeight(content: 900, header: 46, footer: 80) == 434)
    }

    @Test("Header and footer never push the list below nothing")
    func listNeverNegative() {
        #expect(MenuBarPopoverMetrics.listHeight(content: 300, header: 500, footer: 200) == 0)
    }
}
