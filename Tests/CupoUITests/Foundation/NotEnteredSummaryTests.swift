import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Windows without a current reading are left out of the summaries")
struct NotEnteredSummaryTests {
    /// The instant the summaries are read at. Reset times are offsets from it, so no test reads the clock.
    private let now = Date(timeIntervalSince1970: 1_791_734_000)

    /// A weekly window that was never entered: its reading is missing, and the manual provider reports it with its note.
    private func notEntered(resetIn: TimeInterval = 432_000) -> QuotaWindow {
        QuotaWindow(id: "manual:weekly", kind: .weekly, title: "Weekly", usedFraction: 0,
                    resetsAt: now.addingTimeInterval(resetIn), duration: 604_800,
                    note: ManualWindowNote.notEntered, reading: .missing)
    }

    /// A weekly window whose period has ended since its usage was entered: its reading is outdated.
    private func outdated() -> QuotaWindow {
        QuotaWindow(id: "manual:monthly", kind: .monthly, title: "Monthly", usedFraction: 0,
                    resetsAt: now.addingTimeInterval(86_400), duration: 2_592_000,
                    note: WindowNotes.notUpdatedSinceReset, reading: .outdated)
    }

    /// A five-hour window with usage entered and a reset in two hours.
    private func entered(used: Double = 0.4) -> QuotaWindow {
        QuotaWindow(id: "manual:five", kind: .fiveHour, title: "5-hour window", usedFraction: used,
                    resetsAt: now.addingTimeInterval(7_200), duration: 18_000)
    }

    private func snapshot(_ account: AgentAccount, windows: [QuotaWindow]) -> UsageSnapshot {
        UsageSnapshot(accountID: account.id, fetchedAt: now, lastSuccessAt: now, status: .ok,
                      source: .manual, windows: windows)
    }

    @Test("The windows that count for a summary are the ones with a current reading, projected to now")
    func summaryWindowsKeepOnlyTheCurrent() {
        let account = AgentAccount(name: "Gemini", provider: .geminiApp)
        let result = ManualWindowNote.summaryWindows(
            snapshot(account, windows: [notEntered(), outdated(), entered()]), now: now
        )
        #expect(result.map(\.id) == ["manual:five"])
    }

    @Test("A window never entered is left out even after its reset has passed")
    func passedNotEnteredWindowIsLeftOut() {
        let account = AgentAccount(name: "Gemini", provider: .geminiApp)
        let passed = snapshot(account, windows: [notEntered(resetIn: -60)])
        #expect(ManualWindowNote.summaryWindows(passed, now: now).isEmpty)
    }

    @Test("A current window whose reset has passed becomes outdated, so it is left out of the summaries too")
    func passedCurrentWindowIsLeftOut() {
        let account = AgentAccount(name: "Gemini", provider: .geminiApp)
        let passed = QuotaWindow(id: "manual:five", kind: .fiveHour, title: "5-hour window", usedFraction: 0.4,
                                 resetsAt: now.addingTimeInterval(-60), duration: 18_000)
        #expect(ManualWindowNote.summaryWindows(snapshot(account, windows: [passed]), now: now).isEmpty)
    }

    @Test("Without a snapshot an agent has no windows to rank")
    func noSnapshotHasNoWindows() {
        #expect(ManualWindowNote.summaryWindows(nil, now: now).isEmpty)
    }

    @Test("Taking out the windows without a current reading keeps the rest of each snapshot as it was")
    func currentOnlyKeepsEverythingElse() {
        let account = AgentAccount(name: "Gemini", provider: .geminiApp)
        let original = snapshot(account, windows: [notEntered(), outdated(), entered()])
        let filtered = ManualWindowNote.currentOnly([account.id: original])[account.id]
        #expect(filtered?.windows.map(\.id) == ["manual:five"])
        #expect(filtered?.accountID == original.accountID)
        #expect(filtered?.status == original.status)
        #expect(filtered?.source == original.source)
        #expect(filtered?.lastSuccessAt == original.lastSuccessAt)
    }

    @Test("The menu bar never shows a window without a current reading as 100% left, and shows the current window")
    func menuBarNeverReadsUnknownAsLeft() {
        let account = AgentAccount(name: "Gemini", provider: .geminiApp)

        let onlyNotEntered = MenuBarSummary.make(
            accounts: [account],
            snapshots: ManualWindowNote.currentOnly([account.id: snapshot(account, windows: [notEntered()])]),
            settings: AppSettings(),
            now: now
        )
        #expect(onlyNotEntered.text == nil)
        #expect(onlyNotEntered.usedFraction == nil)

        let withCurrent = MenuBarSummary.make(
            accounts: [account],
            snapshots: ManualWindowNote.currentOnly([account.id: snapshot(account, windows: [notEntered(), entered()])]),
            settings: AppSettings(),
            now: now
        )
        #expect(withCurrent.text == "60%")
        #expect(withCurrent.windowTitle == "5-hour window")
    }
}
