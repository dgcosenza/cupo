import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// Maps each real response fixture and asserts every value the mapping produces.
@Suite struct ClaudeCodeFixtureMappingTests {
    /// 2026-10-11T20:49:59.918614Z, the reset of every five-hour window in the fixtures.
    private let fiveHourReset = 1_791_751_799.918614
    /// 2026-10-18T07:59:59.918643Z, the reset of every weekly window in the fixtures.
    private let weeklyReset = 1_792_310_399.918643
    private let fiveHourDuration: Double = 18_000
    private let weeklyDuration: Double = 604_800

    @Test func mainFixtureMapsOnlyTheTwoStandardWindows() throws {
        let reading = try ClaudeCodeUsageMapper.reading(from: Data(ClaudeCodeFixtures.usageMain.utf8), planName: "Pro")
        expectClaudeWindows(reading.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.03,
                                        resetsAt: fiveHourReset, duration: fiveHourDuration),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0,
                                        resetsAt: weeklyReset, duration: weeklyDuration),
        ])
        #expect(reading.planName == "Pro")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts.isEmpty)
        #expect(reading.source == .liveAPI)
        #expect(reading.dataAsOf == nil)
    }

    @Test func idleFixtureKeepsTheUnstartedFiveHourWindowWithItsNote() throws {
        let reading = try ClaudeCodeUsageMapper.reading(from: Data(ClaudeCodeFixtures.usageIdle.utf8), planName: "Pro")
        expectClaudeWindows(reading.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0,
                                        resetsAt: nil, duration: fiveHourDuration, note: "Starts with your next request"),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.17,
                                        resetsAt: weeklyReset, duration: weeklyDuration),
        ])
        #expect(reading.planName == "Pro")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts.isEmpty)
        #expect(reading.source == .liveAPI)
    }

    @Test func maxPlanFixtureMapsTheModelWeeklyWindowsAndExtraUsage() throws {
        let reading = try ClaudeCodeUsageMapper.reading(from: Data(ClaudeCodeFixtures.usageMaxPlan.utf8), planName: "Max 5×")
        expectClaudeWindows(reading.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.625,
                                        resetsAt: fiveHourReset, duration: fiveHourDuration),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.41,
                                        resetsAt: weeklyReset, duration: weeklyDuration),
            ClaudeCodeWindowExpectation(id: "weekly_opus", kind: .weekly, title: "Weekly · Opus", used: 0.88,
                                        resetsAt: weeklyReset, duration: weeklyDuration),
            ClaudeCodeWindowExpectation(id: "weekly_sonnet", kind: .weekly, title: "Weekly · Sonnet", used: 0.12,
                                        resetsAt: weeklyReset, duration: weeklyDuration),
        ])
        #expect(reading.planName == "Max 5×")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts == [UsageFact(label: "Extra usage", value: "25% of the monthly limit used")])
        #expect(reading.source == .liveAPI)
    }

    @Test func limitsOnlyFixtureIsReadFromTheLimitsArray() throws {
        let reading = try ClaudeCodeUsageMapper.reading(from: Data(ClaudeCodeFixtures.usageLimitsOnly.utf8), planName: "Pro")
        expectClaudeWindows(reading.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.45,
                                        resetsAt: fiveHourReset, duration: fiveHourDuration),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.71,
                                        resetsAt: weeklyReset, duration: weeklyDuration),
            ClaudeCodeWindowExpectation(id: "weekly_opus", kind: .weekly, title: "Weekly · Opus", used: 0.9,
                                        resetsAt: weeklyReset, duration: weeklyDuration),
        ])
        #expect(reading.planName == "Pro")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts.isEmpty)
        #expect(reading.source == .liveAPI)
    }

    @Test func limitsListFixtureIsTheWindowListAndCarriesTheWeeklyBreakdown() throws {
        // 2026-10-13T01:39:59.677487Z and 2026-10-18T07:59:59.677507Z: the resets of the session and weekly limits.
        let reading = try ClaudeCodeUsageMapper.reading(from: Data(ClaudeCodeFixtures.usageWithLimitsList.utf8), planName: "Pro")
        expectClaudeWindows(reading.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.13,
                                        resetsAt: 1_791_855_599.677487, duration: fiveHourDuration),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.64,
                                        resetsAt: 1_792_310_399.677507, duration: weeklyDuration),
        ])
        #expect(reading.facts == [UsageFact(label: "Weekly usage by product", value: "Claude Code 100%")])
        #expect(reading.planName == "Pro")
        #expect(reading.source == .liveAPI)
    }

    @Test func fixtureWindowsCarryNoGroupAndAreNeverDisabled() throws {
        for json in [ClaudeCodeFixtures.usageMain, ClaudeCodeFixtures.usageMaxPlan, ClaudeCodeFixtures.usageIdle,
                     ClaudeCodeFixtures.usageLimitsOnly, ClaudeCodeFixtures.usageWithLimitsList] {
            let reading = try ClaudeCodeUsageMapper.reading(from: Data(json.utf8), planName: nil)
            #expect(reading.windows.allSatisfy { $0.group == nil && !$0.isDisabled })
        }
    }
}
