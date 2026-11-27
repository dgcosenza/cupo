import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent template drafts")
struct AgentTemplateDraftTests {
    /// A UTC instant, so that every expectation is a fixed date rather than a value read from the clock.
    private func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    @Test("A draft is a hand-maintained account named after the tool, with its symbol, tint and plan note")
    func draftShape() {
        let now = utc(2026, 10, 12, 9)
        let draft = AgentTemplateDraft.make(AgentTemplateCatalog.cursor, existing: [], now: now)
        #expect(draft.name == "Cursor")
        #expect(draft.provider == .manual)
        #expect(draft.symbolName == "cursorarrow.rays")
        #expect(draft.tintHex == "#6B7280")
        #expect(draft.notes == AgentTemplateCatalog.cursor.planNote)
        #expect(draft.settings[ProviderSettingKey.templateID] == "cursor")
        #expect(draft.isEnabled)
        #expect(draft.createdAt == now)
    }

    @Test("The name of a draft is unique among the accounts that exist")
    func uniqueName() {
        let existing = [AgentAccount(name: "Cursor", provider: .manual), AgentAccount(name: "Cursor 2", provider: .manual)]
        let draft = AgentTemplateDraft.make(AgentTemplateCatalog.cursor, existing: existing, now: utc(2026, 10, 12))
        #expect(draft.name == "Cursor 3")
    }

    @Test("A draft is placed after every existing account")
    func placedLast() {
        let existing = [
            AgentAccount(name: "A", provider: .codex, sortIndex: 4),
            AgentAccount(name: "B", provider: .codex, sortIndex: 2),
        ]
        let draft = AgentTemplateDraft.make(AgentTemplateCatalog.kiro, existing: existing, now: utc(2026, 10, 12))
        #expect(draft.sortIndex == 5)
        let first = AgentTemplateDraft.make(AgentTemplateCatalog.kiro, existing: [], now: utc(2026, 10, 12))
        #expect(first.sortIndex == 0)
    }

    @Test("Every window of a template becomes a window whose usage is not entered yet")
    func windowsNotEntered() {
        let now = utc(2026, 10, 12, 9)
        let draft = AgentTemplateDraft.make(AgentTemplateCatalog.chatGPT, existing: [], now: now)
        #expect(draft.manualWindows.map(\.title) == ["3-hour window", "Weekly"])
        #expect(draft.manualWindows.map(\.kind) == [.custom, .weekly])
        #expect(draft.manualWindows.map(\.periodSeconds) == [10_800, 604_800])
        for window in draft.manualWindows {
            #expect(window.hasEnteredUsage == false)
            #expect(window.usedPercent == 0)
            #expect(window.reading(at: now) == .missing)
        }
    }

    @Test("Every window made from a template has a placeholder schedule, so it shows no reset time until one is set")
    func windowsHavePlaceholderSchedules() {
        let now = utc(2026, 10, 12, 9)
        let draft = AgentTemplateDraft.make(AgentTemplateCatalog.chatGPT, existing: [], now: now)
        let allPlaceholders = draft.manualWindows.allSatisfy { $0.scheduleIsPlaceholder }
        #expect(allPlaceholders)
        for window in draft.manualWindows {
            #expect(window.knownNextReset(after: now) == nil)
        }
    }

    @Test("A monthly window resets on the first instant of the next month in UTC")
    func monthlyAnchor() {
        let now = utc(2026, 10, 12, 9)
        let window = AgentTemplateDraft.window(for: .monthly("Included usage"), now: now)
        #expect(window.followsCalendarMonth)
        #expect(window.anchor == utc(2026, 11, 1))
        #expect(window.nextReset(after: now) == utc(2026, 11, 1))
    }

    @Test("The first instant of the next month is taken in UTC, across a year end")
    func monthlyAnchorAcrossYearEnd() {
        let now = utc(2026, 12, 31, 23, 30)
        #expect(AgentTemplateDraft.anchor(for: .monthly("Credits"), now: now) == utc(2027, 1, 1))
    }

    @Test("A window that is not monthly starts at now, so its first reset is one period later")
    func fixedAnchorIsNow() {
        let now = utc(2026, 10, 12, 9)
        let window = AgentTemplateDraft.window(for: .hours(3, "3-hour window"), now: now)
        #expect(window.followsCalendarMonth == false)
        #expect(window.anchor == now)
        #expect(window.nextReset(after: now) == now.addingTimeInterval(10_800))
        let daily = AgentTemplateDraft.window(for: .daily("Daily requests"), now: now)
        #expect(daily.nextReset(after: now) == now.addingTimeInterval(86_400))
    }

    @Test("Every template in the catalog makes a draft whose windows all have a positive length")
    func everyTemplateDrafts() {
        for template in AgentTemplateCatalog.all {
            let draft = AgentTemplateDraft.make(template, existing: [], now: utc(2026, 10, 12))
            #expect(draft.manualWindows.isEmpty == false)
            #expect(draft.manualWindows.allSatisfy { $0.periodSeconds > 0 })
            #expect(draft.settings[ProviderSettingKey.templateID] == template.id)
        }
    }
}
