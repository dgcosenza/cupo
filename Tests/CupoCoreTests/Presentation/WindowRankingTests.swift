import Foundation
import Testing
@testable import CupoCore

@Suite struct WindowRankingTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A window named by `id`, resetting `resetIn` seconds after `now` (or never, when nil).
    private func window(_ id: String, _ kind: WindowKind = .fiveHour, group: String? = nil,
                        used: Double, resetIn: TimeInterval? = nil, disabled: Bool = false) -> QuotaWindow {
        PresentationFixture.window(id: id, kind: kind, title: id, group: group, used: used,
                                   resetsAt: resetIn.map { now.addingTimeInterval($0) }, disabled: disabled)
    }

    @Test func mostConstrainedIsTheHighestUsageAmongEnabledWindows() {
        let windows = [
            window("a", used: 0.5),
            window("b", used: 0.8, disabled: true),
            window("c", used: 0.7),
        ]
        #expect(WindowRanking.mostConstrained(windows)?.id == "c")
    }

    @Test func aTieGoesToTheWindowThatResetsSooner() {
        let windows = [window("late", used: 0.5, resetIn: 500), window("soon", used: 0.5, resetIn: 50)]
        #expect(WindowRanking.mostConstrained(windows)?.id == "soon")
    }

    @Test func aKnownResetBeatsAnUnknownOneOnATie() {
        let windows = [window("unknown", used: 0.5), window("known", used: 0.5, resetIn: 500)]
        #expect(WindowRanking.mostConstrained(windows)?.id == "known")
    }

    @Test func aFullTieKeepsTheFirstWindowGiven() {
        let windows = [window("first", used: 0.5), window("second", used: 0.5)]
        #expect(WindowRanking.mostConstrained(windows)?.id == "first")
    }

    @Test func noEnabledWindowMeansNoMostConstrainedWindow() {
        #expect(WindowRanking.mostConstrained([]) == nil)
        #expect(WindowRanking.mostConstrained([window("off", used: 1, disabled: true)]) == nil)
    }

    @Test func nextResetIsTheSoonestFutureResetOfAWindowInUse() {
        let windows = [
            window("in-use-later", used: 0.2, resetIn: 500),
            window("unused", used: 0, resetIn: 100),
            window("disabled", used: 0.3, resetIn: 300, disabled: true),
            window("passed", used: 0.1, resetIn: -10),
            window("in-use-sooner", used: 0.4, resetIn: 200),
        ]
        #expect(WindowRanking.nextReset(windows, now: now)?.id == "in-use-sooner")
    }

    @Test func nextResetIsNilWhenNothingQualifies() {
        #expect(WindowRanking.nextReset([window("unused", used: 0, resetIn: 100)], now: now) == nil)
        #expect(WindowRanking.nextReset([window("no-reset", used: 0.3)], now: now) == nil)
        #expect(WindowRanking.nextReset([], now: now) == nil)
    }

    @Test func groupsAppearInOrderOfFirstAppearanceWithWindowsByKind() {
        let windows = [
            window("claude-weekly", .weekly, group: "Claude", used: 0.1),
            window("gemini-5h", .fiveHour, group: "Gemini", used: 0.2),
            window("claude-5h", .fiveHour, group: "Claude", used: 0.3),
            window("gemini-weekly", .weekly, group: "Gemini", used: 0.4),
        ]
        let groups = WindowRanking.grouped(windows)
        #expect(groups.map(\.name) == ["Claude", "Gemini"])
        #expect(groups[0].windows.map(\.id) == ["claude-5h", "claude-weekly"])
        #expect(groups[1].windows.map(\.id) == ["gemini-5h", "gemini-weekly"])
    }

    @Test func unlabelledWindowsFormTheirGroupAtTheirFirstPlace() {
        let windows = [
            window("loose-weekly", .weekly, used: 0.1),
            window("grouped", .fiveHour, group: "Pool", used: 0.2),
            window("loose-5h", .fiveHour, used: 0.3),
        ]
        let groups = WindowRanking.grouped(windows)
        #expect(groups.map(\.name) == [nil, "Pool"])
        #expect(groups[0].windows.map(\.id) == ["loose-5h", "loose-weekly"])
    }

    @Test func blankLabelsCountAsNoLabel() {
        let windows = [
            window("empty", group: "", used: 0.1),
            window("spaces", group: "   ", used: 0.2),
        ]
        let groups = WindowRanking.grouped(windows)
        #expect(groups.count == 1)
        #expect(groups.first?.name == nil)
        let ids = groups.first?.windows.map { $0.id }
        #expect(ids == ["empty", "spaces"])
    }

    @Test func windowsOrderByKindRankAndKeepTheirOrderWithinARank() {
        let windows = [
            window("monthly", .monthly, used: 0.1),
            window("custom", .custom, used: 0.1),
            window("weekly", .weekly, used: 0.1),
            window("daily", .daily, used: 0.1),
            window("five-hour-first", .fiveHour, used: 0.1),
            window("five-hour-second", .fiveHour, used: 0.1),
        ]
        let ids = WindowRanking.grouped(windows).first?.windows.map(\.id)
        #expect(ids == ["five-hour-first", "five-hour-second", "daily", "weekly", "monthly", "custom"])
    }

    @Test func disabledWindowsStayInTheirGroups() {
        let windows = [
            window("off", .fiveHour, group: "Pool", used: 0, disabled: true),
            window("on", .weekly, group: "Pool", used: 0.5),
        ]
        let groups = WindowRanking.grouped(windows)
        #expect(groups.count == 1)
        #expect(groups.first?.windows.map(\.id) == ["off", "on"])
    }

    @Test func groupIdentifiersAreUniqueEvenForAGroupNamedUngrouped() {
        let windows = [
            window("loose", used: 0.1),
            window("named", group: "ungrouped", used: 0.1),
        ]
        let groups = WindowRanking.grouped(windows)
        let identifiers = Set(groups.map { $0.id })
        #expect(identifiers.count == 2)
    }
}
