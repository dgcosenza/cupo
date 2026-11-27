import Foundation
import Testing
@testable import CupoCore

/// An account made from an agent template (E4.1): its name, icon, note, template identifier and the windows the template
/// describes, none of them entered yet. A calendar-month window starts on the first day of the next UTC month.
@Suite struct AccountFactoryTemplateTests {
    /// 2026-10-12T12:00:00Z.
    private let october = Date(timeIntervalSince1970: 1_791_806_400)

    private func utc(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = DateComponents(year: year, month: month, day: day, hour: hour)
        return calendar.date(from: parts) ?? .distantPast
    }

    @Test func aTemplateBecomesAHandMaintainedAccountThatRemembersItsTemplate() {
        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: october)

        #expect(account.provider == .manual)
        #expect(account.name == "Cursor")
        #expect(account.symbolName == "cursorarrow.rays")
        #expect(account.tintHex == "#6B7280")
        #expect(account.notes == AgentTemplateCatalog.cursor.planNote)
        #expect(account.setting(ProviderSettingKey.templateID) == "cursor")
        #expect(account.isEnabled)
        #expect(account.createdAt == october)
    }

    @Test func aCalendarMonthWindowStartsOnTheFirstDayOfTheNextMonth() throws {
        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: october)

        let window = try #require(account.manualWindows.first)
        #expect(window.title == "Included usage")
        #expect(window.kind == .monthly)
        #expect(window.followsCalendarMonth)
        #expect(window.anchor == utc(2026, 11, 1))
        #expect(window.periodSeconds == 30 * 86_400)
        #expect(window.usedPercent == 0)
        #expect(window.usedUpdatedAt == ManualWindow.neverEntered)
        #expect(!window.hasEnteredUsage)
    }

    @Test func aCalendarMonthWindowInDecemberStartsOnTheFirstOfJanuary() throws {
        let december = utc(2026, 12, 20, hour: 9)

        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: december)

        let window = try #require(account.manualWindows.first)
        #expect(window.anchor == utc(2027, 1, 1))
    }

    @Test func aCalendarMonthWindowInFebruaryStartsOnTheFirstOfMarch() throws {
        let february = utc(2027, 2, 28, hour: 23)

        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: february)

        let window = try #require(account.manualWindows.first)
        #expect(window.anchor == utc(2027, 3, 1))
    }

    @Test func aWindowThatIsNotCalendarBoundStartsOneNowAndCountsItsPeriod() throws {
        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.qwenCode, existing: [], now: october)

        let window = try #require(account.manualWindows.first)
        #expect(window.kind == .daily)
        #expect(!window.followsCalendarMonth)
        #expect(window.anchor == october)
        #expect(window.periodSeconds == 86_400)
    }

    @Test func everyWindowOfATemplateBecomesOneWindowInItsOrder() {
        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.chatGPT, existing: [], now: october)

        #expect(account.manualWindows.map(\.title) == ["3-hour window", "Weekly"])
        let expectedPeriods: [TimeInterval] = [3 * 3_600, 7 * 86_400]
        #expect(account.manualWindows.map(\.periodSeconds) == expectedPeriods)
    }

    @Test func theNameIsMadeUniqueLikeTheNameOfAnyOtherAccount() {
        let existing = [AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: october)]

        let second = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: existing, now: october)

        #expect(second.name == "Cursor 2")
        #expect(second.sortIndex == 1)
    }

    @Test func aTemplateAccountCountsItsCalendarPeriodAsItsDuration() throws {
        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: october)

        let window = try #require(account.manualWindows.first)
        // The period that holds 12 October runs from 1 October to 1 November: 31 days.
        #expect(window.periodLength(at: october) == 31 * 86_400)
        #expect(window.nextReset(after: october) == utc(2026, 11, 1))
    }
}
