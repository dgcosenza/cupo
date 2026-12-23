import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The shared rule of wave 3, checked on each live provider’s own fixture: a provider reports a window only with a current
/// reading. A window that carries no figure is left out, never reported as zero, so none of these windows needs the
/// `missing` or `outdated` state. Each test runs the provider’s pure mapper on its fixture and asserts that the windows are
/// present and current.
@Suite struct CurrentReadingRuleTests {
    private let now = TestEnvironment.referenceNow

    /// `true` when every window has a current reading. Evaluated outside `#expect`, which cannot take a key path here.
    private func allCurrent(_ windows: [QuotaWindow]) -> Bool {
        windows.allSatisfy { $0.hasCurrentReading }
    }

    @Test func claudeCodeWindowsAreCurrent() throws {
        let reading = try ClaudeCodeUsageMapper.reading(from: Data(ClaudeCodeFixtures.usageMain.utf8), planName: nil)
        let current = allCurrent(reading.windows)
        #expect(!reading.windows.isEmpty)
        #expect(current)
    }

    @Test func codexWindowsAreCurrent() throws {
        let reading = try CodexUsageMapper.reading(fromUsageBody: Data(CodexFixtures.usage.utf8), now: now)
        let current = allCurrent(reading.windows)
        #expect(!reading.windows.isEmpty)
        #expect(current)
    }

    @Test func codexAppServerWindowsAreCurrent() throws {
        let reply = try #require(CodexAppServerMapper.reply(in: CodexFixtures.appServerLines))
        let reading = try CodexAppServerMapper.reading(from: reply, now: now)
        let current = allCurrent(reading.windows)
        #expect(!reading.windows.isEmpty)
        #expect(current)
    }

    @Test func antigravityWindowsAreCurrent() throws {
        let document = try JSONValue.parse(AntigravityFixtures.usageOutput)
        let reading = try AntigravityUsageMapper.reading(from: document, now: AntigravityFixtures.fixtureNow)
        let current = allCurrent(reading.windows)
        #expect(!reading.windows.isEmpty)
        #expect(current)
    }

    @Test func geminiCLIWindowsAreCurrent() throws {
        let payload = try JSONValue.parse(GeminiCLIFixtures.retrieveUserQuota)
        let windows = GeminiCLIUsageMapper.windows(fromQuota: payload, now: now)
        let current = allCurrent(windows)
        #expect(!windows.isEmpty)
        #expect(current)
    }

    @Test func grokBuildWindowsAreCurrent() throws {
        let billing = try JSONValue.parse(GrokBuildFixtures.billing)
        let reading = try GrokBuildUsageMapper.reading(from: billing, planName: nil, accountLabel: nil)
        let current = allCurrent(reading.windows)
        #expect(!reading.windows.isEmpty)
        #expect(current)
    }

    @Test func grokBotWindowsAreCurrent() throws {
        let reading = try GrokBotUsageMapper.reading(from: Data(GrokBotFixtures.weeklyUsage.utf8))
        let current = allCurrent(reading.windows)
        #expect(!reading.windows.isEmpty)
        #expect(current)
    }

    @Test func githubCopilotWindowsAreCurrent() throws {
        for json in [GitHubCopilotFixtures.userFree, GitHubCopilotFixtures.userPremium] {
            let reading = try GitHubCopilotUsageMapper.reading(fromBody: Data(json.utf8))
            let current = allCurrent(reading.windows)
            #expect(!reading.windows.isEmpty)
            #expect(current)
        }
    }

    @Test func openCodeWindowsAreCurrent() throws {
        let allowance = try #require(OpenRouterAllowance(body: Data(OpenCodeFixtures.budgetKey.utf8)))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let totals = OpenCodeTotals(
            fiveHours: .zero,
            today: .zero,
            week: .zero,
            models: [OpenCodeModelUse(providerID: "openrouter", modelID: "nvidia/nemotron-3-super-120b-a12b:free", tokens: 1)],
            usedOpenRouterToday: true
        )
        let reading = OpenCodeReading.make(
            totals: totals,
            openRouter: .allowance(allowance, credits: nil),
            rateLimit: nil,
            dailyBudget: .tokens(5_000_000),
            weeklyBudget: .noBudget,
            periods: OpenCodePeriods(now: now, calendar: calendar)
        )
        let current = allCurrent(reading.windows)
        #expect(reading.windows.count == 3)
        #expect(current)
    }

    @Test func museCodeWindowsAreCurrent() throws {
        let payload = try JSONValue.parse(#"{"auth_status":"authenticated","tier":"high_usage","subs_usage":{"window_seconds":18000,"used_percent":28,"reset_in_seconds":9000}}"#)
        let reading = try MuseCodeAPI.mapReading(from: payload, now: now, source: .liveAPI)
        let current = allCurrent(reading.windows)
        #expect(reading.windows.count == 1)
        #expect(current)
    }
}
