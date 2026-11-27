import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// The demo data shows a template agent (E4.1): Cursor’s included usage on a calendar-month window, entered twenty minutes ago.
/// The OpenCode budget window carries an exact remainder, and a hand-maintained window’s length follows its calendar (E4.4).
@Suite struct DemoTemplateTests {
    /// 2026-10-12T12:00:00Z.
    private let now = Date(timeIntervalSince1970: 1_791_806_400)

    private func cursorAccount() throws -> AgentAccount {
        try #require(DemoData.accounts(now: now).first { $0.setting(ProviderSettingKey.templateID) == "cursor" })
    }

    @Test func theDemoCursorAgentIsAHandMaintainedAccountOfItsTemplate() throws {
        let cursor = try cursorAccount()

        #expect(cursor.name == "Cursor")
        #expect(cursor.provider == .manual)
        #expect(cursor.isEnabled)
        let window = try #require(cursor.manualWindows.first)
        #expect(window.title == "Included usage")
        #expect(window.followsCalendarMonth)
        #expect(window.usedPercent == 41)
        #expect(window.usedUpdatedAt == now.addingTimeInterval(-1_200))
    }

    @Test func theDemoCursorReadingUsesTheMonthPeriodAndItsNextReset() async throws {
        let cursor = try cursorAccount()
        let environment = TestEnvironment.make(now: now).environment

        let reading = try await DemoProvider(kind: .manual).fetchUsage(for: cursor, in: environment)

        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 0.41)
        #expect(window.hasCurrentReading)
        // The reset falls twelve days after the reading, and the period that holds the reading starts a month before it.
        #expect(window.resetsAt == now.addingTimeInterval(12 * 86_400))
        #expect(window.duration == TimeInterval(30 * 86_400))
    }

    @Test func theDemoCursorHistoryStartsAtTheStartOfItsMonthPeriod() throws {
        let cursor = try cursorAccount()
        let history = DemoData.history(now: now)[cursor.id] ?? []

        let first = try #require(history.first)
        #expect(first.timestamp == now.addingTimeInterval(12 * 86_400 - 30 * 86_400))
    }

    @Test func theOpenCodeBudgetWindowHasAnExactRemainderAndTheOtherWindowAnEstimate() throws {
        let openCode = try #require(DemoCatalog.accounts.first { $0.kind == .openCode })

        let windows = DemoCatalog.windows(for: openCode, now: now)

        let budget = try #require(windows.first { $0.id == "budget_daily" })
        #expect(budget.tokensLeftIsExact)
        #expect(budget.estimatedTokensLeft == 700_000)
        let requests = try #require(windows.first { $0.id == "openrouter_free_daily" })
        #expect(!requests.tokensLeftIsExact)
    }

    @Test func aDemoWindowThatFollowsTheCalendarIsDrawnWithItsMonthLength() throws {
        let cursor = try #require(DemoCatalog.accounts.first { $0.templateID == "cursor" })
        let spec = try #require(cursor.windows.first)

        #expect(DemoCatalog.duration(of: spec, now: now) == 30 * 86_400)
    }

    @Test func aDemoWindowThatIsNotCalendarBoundKeepsItsLength() throws {
        let openCode = try #require(DemoCatalog.accounts.first { $0.kind == .openCode })
        let spec = try #require(openCode.windows.first { $0.id == "openrouter_free_daily" })

        #expect(DemoCatalog.duration(of: spec, now: now) == 86_400)
    }
}
