import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Update Usage rules")
struct UsageUpdateRulesTests {
    /// The instant every rule is judged at. Windows are placed relative to it, so no test reads the clock.
    private let now = Date(timeIntervalSince1970: 1_791_734_000)

    /// A five-hour window that resets in three hours, with 40% entered an hour ago, which belongs to the current period.
    private func entered(id: UUID = UUID(), title: String = "5-hour window") -> ManualWindow {
        ManualWindow(id: id, title: title, kind: .fiveHour, periodSeconds: 18_000,
                     anchor: now.addingTimeInterval(3 * 3_600), usedPercent: 40,
                     usedUpdatedAt: now.addingTimeInterval(-3_600))
    }

    /// A five-hour window that has never been entered.
    private func neverEntered(id: UUID = UUID(), title: String = "Weekly") -> ManualWindow {
        ManualWindow(id: id, title: title, kind: .weekly, periodSeconds: 604_800,
                     anchor: now.addingTimeInterval(3 * 3_600), usedPercent: 0,
                     usedUpdatedAt: ManualWindow.neverEntered)
    }

    private func account(_ windows: [ManualWindow]) -> AgentAccount {
        AgentAccount(name: "Gemini", provider: .geminiApp, manualWindows: windows)
    }

    @Test("Only a hand-maintained agent offers Update Usage")
    func offers() {
        #expect(UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: .manual)))
        #expect(UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: .geminiApp)) == false)
        #expect(UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: .museCode)) == false)
        #expect(UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: .claudeCode)) == false)
        #expect(UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: .openCode)) == false)

        let manualSnap = UsageSnapshot(accountID: UUID(), fetchedAt: now, status: .ok, source: .manual)
        let liveSnap = UsageSnapshot(accountID: UUID(), fetchedAt: now, status: .ok, source: .liveAPI)
        #expect(UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: .museCode), snapshot: manualSnap))
        #expect(UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: .museCode), snapshot: liveSnap) == false)
    }

    @Test("Muse Code in manual fallback seeds 5-hour and weekly windows for Update Usage and saves changes")
    func museCodeManualFallbackSeeding() {
        let muse = AgentAccount(name: "Muse Code", provider: .museCode)
        let seeded = UsageUpdateRules.editableWindows(for: muse, now: now)
        #expect(seeded.map(\.kind) == [.fiveHour, .weekly])
        var rows = UsageUpdateRules.rows(for: seeded, now: now)
        #expect(rows.count == 2)
        // Unchanged save keeps manualWindows empty
        #expect(UsageUpdateRules.apply(rows, to: muse, now: now, seededWindows: seeded).manualWindows.isEmpty)
        // Entering usage persists both windows with the entered value
        rows[0].usedPercent = 30
        let saved = UsageUpdateRules.apply(rows, to: muse, now: now, seededWindows: seeded)
        #expect(saved.manualWindows.count == 2)
        #expect(saved.manualWindows[0].usedPercent == 30)
        #expect(saved.manualWindows[0].hasEnteredUsage)
    }

    @Test("The sheet opens with the share and reset that the Overview counts")
    func rowsShowWhatTheOverviewCounts() {
        let current = entered()
        let rows = UsageUpdateRules.rows(for: account([current]), now: now)
        #expect(rows.count == 1)
        #expect(rows[0].id == current.id)
        #expect(rows[0].usedPercent == 40)
        // The reset sits 20 seconds past a minute, so the sheet shows the minute before it, as the cards do (E4.6).
        #expect(rows[0].resetsAt == now.addingTimeInterval(3 * 3_600 - 20))
        #expect(rows[0].resetRange.lowerBound == now.addingTimeInterval(1))
    }

    @Test("A window never entered, or whose share was entered in an earlier period, opens with a dash rather than a zero")
    func rowsForUnenteredAndExpiredUsage() {
        #expect(UsageUpdateRules.rows(for: account([neverEntered()]), now: now)[0].usedPercent == nil)

        var earlier = entered()
        earlier.usedUpdatedAt = now.addingTimeInterval(-10 * 3_600)
        #expect(UsageUpdateRules.rows(for: account([earlier]), now: now)[0].usedPercent == nil)
    }

    @Test("Saving an outdated window with an entered zero writes that zero, so the window counts again")
    func enteredZeroRestoresAnOutdatedWindow() {
        var earlier = entered()
        earlier.usedUpdatedAt = now.addingTimeInterval(-10 * 3_600)
        var rows = UsageUpdateRules.rows(for: account([earlier]), now: now)
        rows[0].usedPercent = 0
        let saved = UsageUpdateRules.apply(rows, to: account([earlier]), now: now)
        #expect(saved.manualWindows[0].reading(at: now) == .current)
        #expect(saved.manualWindows[0].usedPercent == 0)
    }

    @Test("Saving an outdated window the person did not touch leaves it outdated")
    func untouchedOutdatedWindowStaysOutdated() {
        var earlier = entered()
        earlier.usedUpdatedAt = now.addingTimeInterval(-10 * 3_600)
        let rows = UsageUpdateRules.rows(for: account([earlier]), now: now)
        let saved = UsageUpdateRules.apply(rows, to: account([earlier]), now: now)
        #expect(saved.manualWindows[0].reading(at: now) == .outdated)
    }

    @Test("A window with a blank title is shown as Window")
    func blankTitleRow() {
        let rows = UsageUpdateRules.rows(for: account([entered(title: "   ")]), now: now)
        #expect(rows[0].title == "Window")
    }

    @Test("Applying the rows as they were opened changes nothing")
    func unchangedRowsChangeNothing() {
        let original = account([entered(), neverEntered()])
        let rows = UsageUpdateRules.rows(for: original, now: now)
        #expect(UsageUpdateRules.apply(rows, to: original, now: now) == original)
    }

    @Test("A reset with seconds is shown at its nearest minute, and saving the sheet unchanged keeps the entry time")
    func roundedResetIsSavedUnchanged() {
        // The schedule resets 20 seconds past a whole minute. The sheet shows that minute, and a save that changes nothing
        // must not read the reset as moved, which would stamp the entry with the time of the save.
        let minute = now.addingTimeInterval(3 * 3_600 - 20)
        let window = ManualWindow(title: "5-hour window", kind: .fiveHour, periodSeconds: 18_000,
                                  anchor: minute.addingTimeInterval(20), usedPercent: 40,
                                  usedUpdatedAt: now.addingTimeInterval(-3_600))
        let original = account([window])
        let rows = UsageUpdateRules.rows(for: original, now: now)
        #expect(rows[0].resetsAt == minute)
        #expect(UsageUpdateRules.apply(rows, to: original, now: now.addingTimeInterval(60)) == original)
    }

    @Test("A changed share is written with the entry time, and the window keeps its reset")
    func changedShare() {
        let window = entered()
        let original = account([window])
        var rows = UsageUpdateRules.rows(for: original, now: now)
        rows[0].usedPercent = 65

        let updated = UsageUpdateRules.apply(rows, to: original, now: now)
        let saved = updated.manualWindows[0]
        #expect(saved.usedPercent == 65)
        #expect(saved.usedUpdatedAt == now)
        #expect(saved.anchor == window.anchor)
    }

    @Test("A changed reset moves the schedule, and the share entered still counts")
    func changedReset() {
        let original = account([entered()])
        var rows = UsageUpdateRules.rows(for: original, now: now)
        let newReset = now.addingTimeInterval(3_600)
        rows[0].resetsAt = newReset

        let saved = UsageUpdateRules.apply(rows, to: original, now: now).manualWindows[0]
        #expect(ManualWindowEdit.nextReset(of: saved, now: now) == newReset)
        #expect(saved.usedUpdatedAt == now)
        #expect(ManualWindowEdit.usedPercent(of: saved, at: now) == 40)
    }

    @Test("Only the window that changed gets a new entry time; the other keeps its own")
    func untouchedWindowKeepsItsStamp() {
        let touched = entered()
        let untouched = neverEntered()
        let original = account([touched, untouched])
        var rows = UsageUpdateRules.rows(for: original, now: now)
        rows[0].usedPercent = 10

        let saved = UsageUpdateRules.apply(rows, to: original, now: now).manualWindows
        #expect(saved[0].usedUpdatedAt == now)
        #expect(saved[1].usedUpdatedAt == ManualWindow.neverEntered)
        #expect(saved[1].hasEnteredUsage == false)
    }

    @Test("Entering a share for a window never entered makes it entered")
    func firstEntry() {
        let original = account([neverEntered()])
        var rows = UsageUpdateRules.rows(for: original, now: now)
        rows[0].usedPercent = 12

        let saved = UsageUpdateRules.apply(rows, to: original, now: now).manualWindows[0]
        #expect(saved.hasEnteredUsage)
        #expect(saved.usedPercent == 12)
        #expect(ManualWindowEdit.usedPercent(of: saved, at: now) == 12)
    }

    @Test("Choosing zero for a window never entered makes it entered at zero, and a window left alone stays not entered")
    func firstEntryAtZero() {
        let original = account([neverEntered(), neverEntered(title: "Daily")])
        var rows = UsageUpdateRules.rows(for: original, now: now)
        rows[0].usedPercent = 0

        let saved = UsageUpdateRules.apply(rows, to: original, now: now).manualWindows
        #expect(saved[0].hasEnteredUsage)
        #expect(saved[0].usedPercent == 0)
        #expect(saved[0].usedUpdatedAt == now)
        #expect(saved[1].hasEnteredUsage == false)
    }

    @Test("A window never entered that is saved with no figure chosen stays not entered")
    func unchosenFigureStaysUnchosen() {
        let original = account([neverEntered()])
        let rows = UsageUpdateRules.rows(for: original, now: now)
        #expect(rows[0].usedPercent == nil)
        #expect(UsageUpdateRules.apply(rows, to: original, now: now) == original)
    }

    @Test("A share outside the scale is kept within 0 to 100, and a fraction is rounded to a whole percent")
    func clampingAndRounding() {
        let original = account([entered()])
        var rows = UsageUpdateRules.rows(for: original, now: now)

        rows[0].usedPercent = 150
        #expect(UsageUpdateRules.apply(rows, to: original, now: now).manualWindows[0].usedPercent == 100)

        rows[0].usedPercent = 40.4
        #expect(UsageUpdateRules.apply(rows, to: original, now: now) == original)
    }

    @Test("A window whose reset is only suggested opens with the suggestion, and the row says so")
    func suggestedScheduleRow() {
        var window = neverEntered()
        window.scheduleIsPlaceholder = true
        let rows = UsageUpdateRules.rows(for: account([window]), now: now)
        #expect(rows[0].isScheduleSuggested)
        // The suggested reset sits 20 seconds past a minute, so the row shows the minute before it (E4.6).
        #expect(rows[0].resetsAt == now.addingTimeInterval(3 * 3_600 - 20))
    }

    @Test("A window with a settled schedule is not labelled as suggested")
    func settledScheduleRow() {
        #expect(UsageUpdateRules.rows(for: account([entered()]), now: now)[0].isScheduleSuggested == false)
    }

    @Test("Saving a share for a suggested schedule confirms the schedule and keeps the reset")
    func savingAShareConfirmsTheSuggestion() {
        var window = neverEntered()
        window.scheduleIsPlaceholder = true
        let original = account([window])
        var rows = UsageUpdateRules.rows(for: original, now: now)
        rows[0].usedPercent = 25
        let saved = UsageUpdateRules.apply(rows, to: original, now: now).manualWindows[0]
        #expect(saved.usedPercent == 25)
        #expect(saved.scheduleIsPlaceholder == false)
        #expect(saved.anchor == window.anchor)
    }

    @Test("Saving a moved reset for a suggested schedule confirms it, and records no usage")
    func savingAResetConfirmsTheSuggestion() {
        var window = neverEntered()
        window.scheduleIsPlaceholder = true
        let original = account([window])
        var rows = UsageUpdateRules.rows(for: original, now: now)
        let chosen = now.addingTimeInterval(3_600)
        rows[0].resetsAt = chosen
        let saved = UsageUpdateRules.apply(rows, to: original, now: now).manualWindows[0]
        #expect(ManualWindowEdit.nextReset(of: saved, now: now) == chosen)
        #expect(saved.scheduleIsPlaceholder == false)
        #expect(saved.hasEnteredUsage == false)
    }

    @Test("Saving with nothing changed leaves a suggested schedule a suggestion")
    func unchangedSuggestionStaysASuggestion() {
        var window = neverEntered()
        window.scheduleIsPlaceholder = true
        let original = account([window])
        let rows = UsageUpdateRules.rows(for: original, now: now)
        #expect(UsageUpdateRules.apply(rows, to: original, now: now).manualWindows[0].scheduleIsPlaceholder)
    }

    @Test("A row for a window the agent no longer has is ignored")
    func unknownRowIsIgnored() {
        let original = account([entered()])
        let stray = UsageUpdateRow(
            id: UUID(),
            title: "Gone",
            usedPercent: 90,
            resetsAt: now.addingTimeInterval(3_600),
            resetRange: now.addingTimeInterval(1)...now.addingTimeInterval(18_000)
        )
        #expect(UsageUpdateRules.apply([stray], to: original, now: now) == original)
    }
}
