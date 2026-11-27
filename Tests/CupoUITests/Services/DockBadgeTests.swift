import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Dock badge")
struct DockBadgeTests {
    /// The instant the badge is worked out at. Reset times are offsets from it.
    private let now = Date(timeIntervalSince1970: 1_791_734_000)

    /// One enabled agent whose five-hour window is 78% used, so its remaining share reads "22%".
    private func summary(for settings: AppSettings) -> MenuBarSummary {
        let account = AgentAccount(name: "Codex", provider: .codex)
        let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.78,
                                 resetsAt: now.addingTimeInterval(3_600), duration: 18_000)
        let snapshot = UsageSnapshot(accountID: account.id, fetchedAt: now, lastSuccessAt: now,
                                     status: .ok, source: .liveAPI, windows: [window])
        return MenuBarSummary.make(accounts: [account], snapshots: [account.id: snapshot],
                                   settings: settings, now: now)
    }

    @Test("The badge is off unless the setting is on")
    func offByDefault() {
        #expect(AppSettings().showDockBadge == false)
        #expect(DockBadge.label(for: summary(for: AppSettings()), showsBadge: false) == nil)
    }

    @Test("With the setting on, the badge is the percentage of the most constrained window")
    func badgeText() {
        #expect(DockBadge.label(for: summary(for: AppSettings()), showsBadge: true) == "22%")
    }

    @Test("A summary with no window to show gives no badge")
    func noWindow() {
        let empty = MenuBarSummary.make(accounts: [], snapshots: [:], settings: AppSettings(), now: now)
        #expect(empty.text == nil)
        #expect(DockBadge.label(for: empty, showsBadge: true) == nil)
    }

    @Test("A badge keeps the most constrained window even when the menu bar shows an icon only")
    func iconOnlyMenuBar() {
        var settings = AppSettings()
        settings.menuBarStyle = .iconOnly
        #expect(DockBadge.label(for: summary(for: settings), showsBadge: true) == nil)

        let summaryOnly = DockBadge.summarySettings(settings)
        #expect(summaryOnly.menuBarStyle == .mostConstrained)
        #expect(DockBadge.label(for: summary(for: summaryOnly), showsBadge: true) == "22%")
    }

    @Test("Working out the badge changes no other setting")
    func onlyTheStyleChanges() {
        var settings = AppSettings()
        settings.menuBarStyle = .pinnedAccount
        settings.menuBarAccountID = UUID()
        settings.showDockBadge = true

        var expected = settings
        expected.menuBarStyle = .mostConstrained
        #expect(DockBadge.summarySettings(settings) == expected)
    }

    @Test("The badge is read again at the next reset only while it is shown")
    func waitsForAResetOnlyWhileShown() {
        let reset = now.addingTimeInterval(60)
        #expect(DockBadge.resetReadTime(showsBadge: true, nextReset: reset) == reset)
        #expect(DockBadge.resetReadTime(showsBadge: false, nextReset: reset) == nil)
        #expect(DockBadge.resetReadTime(showsBadge: true, nextReset: nil) == nil)
    }
}
