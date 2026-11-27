import Foundation
import Testing
@testable import CupoCore

@Suite struct DemoDataTests {
    /// Sunday 11 October 2026, 15:00 in Buenos Aires.
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    /// The demo reading of the first account of `kind`, fetched through the demo registry.
    private func reading(_ kind: ProviderKind, at clock: Date? = nil) async throws -> ProviderReading {
        let when = clock ?? now
        let account = try #require(DemoData.accounts(now: when).first(where: { $0.provider == kind }))
        let provider = try #require(DemoData.registry().provider(for: kind))
        return try await provider.fetchUsage(for: account, in: PresentationTestEnvironment.make(now: when))
    }

    private func window(_ reading: ProviderReading, _ id: String) -> QuotaWindow? {
        reading.windows.first(where: { $0.id == id })
    }

    /// The demo account with this name. Each extra account has a name of its own, so the name identifies it.
    private func account(named name: String) throws -> AgentAccount {
        try #require(DemoData.accounts(now: now).first(where: { $0.name == name }))
    }

    @Test func theDemoHasEveryBuiltInAgentTheExtraAccountsAndTheCustomAgent() {
        let accounts = DemoData.accounts(now: now)
        #expect(accounts.map(\.name) == [
            "Claude Code", "Claude Code — Work account",
            "Codex", "Codex — Team account",
            "Antigravity",
            "Gemini",
            "Gemini CLI",
            "Grok Build", "Grok Build — Personal",
            "Grok Bot",
            "OpenCode",
            "Cursor",
            "Custom Agent",
        ])
        #expect(accounts.map(\.provider) == [
            .claudeCode, .claudeCode, .codex, .codex, .antigravity, .geminiApp, .geminiCLI, .grokBuild, .grokBuild,
            .grokBot, .openCode, .manual, .manual,
        ])
        #expect(Set(accounts.map(\.id)).count == 13)
        #expect(accounts.map(\.sortIndex) == Array(0..<13))
    }

    @Test func theOriginalDemoAgentsKeepTheirIdentifiersAndNames() {
        // Saved snapshots and other tests refer to these identifiers, so they never change.
        let accounts = DemoData.accounts(now: now)
        let expected: [(id: String, name: String)] = [
            ("CA5E0000-0000-4000-8000-000000000001", "Claude Code"),
            ("CA5E0000-0000-4000-8000-000000000002", "Codex"),
            ("CA5E0000-0000-4000-8000-000000000003", "Antigravity"),
            ("CA5E0000-0000-4000-8000-000000000004", "Gemini CLI"),
            ("CA5E0000-0000-4000-8000-000000000005", "Grok Build"),
            ("CA5E0000-0000-4000-8000-000000000006", "Grok Bot"),
            ("CA5E0000-0000-4000-8000-000000000007", "Custom Agent"),
        ]
        for entry in expected {
            let found = accounts.first { $0.id.uuidString == entry.id }
            #expect(found?.name == entry.name, "\(entry.id)")
        }
    }

    @Test func onlyTheHandMaintainedAgentsCarryManualWindows() throws {
        let accounts = DemoData.accounts(now: now)
        for account in accounts where !ProviderCatalog.descriptor(for: account.provider).isManuallyTracked {
            #expect(account.manualWindows.isEmpty)
        }
        let custom = accounts.first(where: { $0.name == "Custom Agent" })
        // The anchors are the next resets: 3 hours and 5 days after the clock.
        #expect(custom?.manualWindows.map(\.anchor) == [now.addingTimeInterval(10_800), now.addingTimeInterval(432_000)])
        #expect(custom?.manualWindows.map(\.usedPercent) == [35, 20])

        // The Gemini app has its 5-hour window entered, and its weekly window has not been entered yet.
        let gemini = try account(named: "Gemini")
        #expect(gemini.manualWindows.map(\.usedPercent) == [23, 0])
        #expect(gemini.manualWindows.map(\.hasEnteredUsage) == [true, false])
        #expect(gemini.manualWindows.map(\.anchor) == [now.addingTimeInterval(9_000), now.addingTimeInterval(388_800)])
    }

    @Test func theGeminiAppHasOneEnteredWindowAndOneThatIsNotEnteredYet() async throws {
        let gemini = try await reading(.geminiApp)
        #expect(gemini.windows.map(\.id) == ["manual:CA5E0000-0000-4000-8000-000000000121", "manual:CA5E0000-0000-4000-8000-000000000122"])
        #expect(gemini.windows.map(\.usedFraction) == [0.23, 0])
        #expect(gemini.windows.map(\.note) == [nil, WindowNotes.notEntered])
        // The window nobody has entered has a placeholder schedule, so it shows no reset time (E4.7).
        #expect(gemini.windows[0].resetsAt != nil)
        #expect(gemini.windows[1].resetsAt == nil)
    }

    @Test func openCodeReportsItsFreeRequestsItsBudgetAndItsUsage() async throws {
        let answer = try await reading(.openCode)
        #expect(answer.windows.map(\.id) == ["openrouter_free_daily", "budget_daily"])
        #expect(window(answer, "openrouter_free_daily")?.note == "38 of 50 requests left today")
        let budget = try #require(window(answer, "budget_daily"))
        #expect(budget.tokensUsed == 4_300_000)
        #expect(budget.estimatedTokensLeft == 700_000)
        #expect(answer.facts.map(\.label) == ["Last 5 hours", "Today", "This week", "OpenRouter plan"])
    }

    @Test func theClaudeCodeAndCodexWindowsCarryTokenFiguresWithTheEngineEstimate() async throws {
        let claude = try await reading(.claudeCode)
        let claudeFiveHour = try #require(window(claude, "five_hour"))
        #expect(claudeFiveHour.tokensUsed == 14_200_000)
        #expect(claudeFiveHour.estimatedTokensLeft == 19_609_524)
        #expect(claudeFiveHour.estimatedTokensLeft == TokenEstimate.tokensLeft(tokensUsed: 14_200_000, usedFraction: 0.42))

        let codex = try await reading(.codex)
        for windowID in ["five_hour", "weekly"] {
            let codexWindow = try #require(window(codex, windowID))
            #expect(codexWindow.tokensUsed != nil)
            #expect(codexWindow.estimatedTokensLeft == TokenEstimate.tokensLeft(tokensUsed: codexWindow.tokensUsed,
                                                                                usedFraction: codexWindow.usedFraction))
        }
    }

    @Test func onlyThePausedAgentIsDisabled() throws {
        let accounts = DemoData.accounts(now: now)
        #expect(accounts.filter { !$0.isEnabled }.map(\.name) == ["Grok Build — Personal"])
        let paused = try account(named: "Grok Build — Personal")
        #expect(paused.isEnabled == false)
    }

    @Test func theLongNameIsLongerThanEveryBuiltInName() throws {
        let long = try account(named: "Claude Code — Work account")
        let longestBuiltIn = ProviderCatalog.all.map { $0.displayName.count }.max() ?? 0
        #expect(long.name.count > longestBuiltIn)
        #expect(long.isEnabled)
        #expect(long.provider == .claudeCode)
    }

    @Test func everyDemoAccountHasAProviderInTheDemoRegistry() {
        let registry = DemoData.registry()
        for account in DemoData.accounts(now: now) {
            #expect(registry.provider(for: account.provider) != nil, "\(account.provider.rawValue)")
        }
        #expect(registry.kinds == ProviderKind.allCases)
    }

    @Test func everyAccountThatAnswersReadsTheSameTwice() async throws {
        // Each answering account must return the same reading for a fixed clock, however often it is asked.
        let environment = PresentationTestEnvironment.make(now: now)
        for account in DemoData.accounts(now: now) where DemoCatalog.resolve(account).answersRefresh {
            let provider = try #require(DemoData.registry().provider(for: account.provider))
            let first = try await provider.fetchUsage(for: account, in: environment)
            let second = try await provider.fetchUsage(for: account, in: environment)
            #expect(first == second, "\(account.name)")
        }
    }

    @Test func everyAnsweringAccountReadsItsCatalogWindowsAtTheClock() async throws {
        let environment = PresentationTestEnvironment.make(now: now)
        for account in DemoData.accounts(now: now) where DemoCatalog.resolve(account).answersRefresh {
            let provider = try #require(DemoData.registry().provider(for: account.provider))
            let answer = try await provider.fetchUsage(for: account, in: environment)
            #expect(answer.windows == DemoCatalog.windows(for: DemoCatalog.resolve(account), now: now), "\(account.name)")
        }
    }

    @Test func readingsFollowTheClock() async throws {
        let early = try await reading(.claudeCode)
        let late = try await reading(.claudeCode, at: now.addingTimeInterval(100))
        // Every reset is measured from the clock, so a later clock moves each reset by the same 100 seconds.
        #expect(late.windows.map(\.resetsAt) == early.windows.map { $0.resetsAt?.addingTimeInterval(100) })
    }

    @Test func claudeCodeIsHealthy() async throws {
        let claude = try await reading(.claudeCode)
        #expect(window(claude, "five_hour")?.usedFraction == 0.42)
        #expect(window(claude, "weekly")?.usedFraction == 0.61)
        #expect(claude.planName == "Max")
    }

    @Test func theLongNameAccountHasItsOwnHealthyNumbers() async throws {
        let work = try account(named: "Claude Code — Work account")
        let provider = try #require(DemoData.registry().provider(for: .claudeCode))
        let answer = try await provider.fetchUsage(for: work, in: PresentationTestEnvironment.make(now: now))
        #expect(window(answer, "five_hour")?.usedFraction == 0.18)
        #expect(window(answer, "weekly")?.usedFraction == 0.53)
        #expect(answer.planName == "Team")
    }

    @Test func codexIsInWarningOnItsFiveHourWindow() async throws {
        let codex = try await reading(.codex)
        let fiveHour = try #require(window(codex, "five_hour"))
        #expect(Severity(usedFraction: fiveHour.usedFraction) == .warning)
        #expect(codex.facts == [UsageFact(label: "Reset credits", value: "2 available")])
    }

    @Test func theUnreachableAgentFailsWithATransientError() async throws {
        let team = try account(named: "Codex — Team account")
        let provider = try #require(DemoData.registry().provider(for: .codex))
        do {
            _ = try await provider.fetchUsage(for: team, in: PresentationTestEnvironment.make(now: now))
            Issue.record("The unreachable agent returned a reading.")
        } catch let error as ProviderError {
            #expect(error.isTransient)
            #expect(error.message == "Demo mode: the agent did not answer in time.")
        }
    }

    @Test func antigravityHasTwoGroupsWithADisabledWindowAndAnUnstartedWindow() async throws {
        let antigravity = try await reading(.antigravity)
        let groups = WindowRanking.grouped(antigravity.windows)
        #expect(groups.map(\.name) == ["Gemini Models", "Claude and GPT models"])

        let claude = try #require(groups.first(where: { $0.name == "Claude and GPT models" }))
        // The weekly limit of this group is exhausted, and its 5-hour window is not applicable.
        #expect(claude.windows.first(where: { $0.kind == .weekly })?.usedFraction == 1)
        #expect(claude.windows.first(where: { $0.kind == .fiveHour })?.isDisabled == true)

        let gemini = try #require(groups.first(where: { $0.name == "Gemini Models" }))
        // The 5-hour window of this group has not started, so it has no reset time yet.
        let unstarted = try #require(gemini.windows.first(where: { $0.kind == .fiveHour }))
        #expect(unstarted.resetsAt == nil)
        #expect(unstarted.usedFraction == 0)
    }

    @Test func grokBuildIsExhaustedWeeklyOnly() async throws {
        let grok = try await reading(.grokBuild)
        #expect(grok.windows.map(\.kind) == [.weekly])
        #expect(grok.windows.first?.usedFraction == 1)
    }

    @Test func grokBotReadsAnAppCacheOverThreeHoursOldAndAlwaysSaysSo() async throws {
        let bot = try await reading(.grokBot)
        #expect(bot.source == .localCache)
        let dataAsOf = try #require(bot.dataAsOf)
        #expect(dataAsOf < now.addingTimeInterval(-3 * 3600))
        // The age truncates to whole hours, so it must still read "3h ago" a few seconds or minutes after the reading,
        // whichever way the display clock lags the reading.
        #expect(AgeFormatter.string(since: dataAsOf, now: now) == "3h ago")
        #expect(AgeFormatter.string(since: dataAsOf, now: now.addingTimeInterval(-30)) == "3h ago")
        #expect(AgeFormatter.string(since: dataAsOf, now: now.addingTimeInterval(90)) == "3h ago")
    }

    @Test func geminiCLIHasAnExpiredSignIn() async throws {
        let account = try #require(DemoData.accounts(now: now).first(where: { $0.provider == .geminiCLI }))
        let provider = try #require(DemoData.registry().provider(for: .geminiCLI))
        do {
            _ = try await provider.fetchUsage(for: account, in: PresentationTestEnvironment.make(now: now))
            Issue.record("Gemini CLI returned a reading although its sign-in has expired.")
        } catch let error as ProviderError {
            guard case .needsAuthentication = error else {
                Issue.record("Expected needsAuthentication, got \(error).")
                return
            }
        }
    }

    @Test func theSnapshotsSeedOnlyTheAccountsThatTheFirstRefreshCannotReplace() throws {
        // The paused agent is never refreshed, and the unreachable agent fails its refresh, so both start with a reading.
        let snapshots = DemoData.snapshots(now: now)
        let team = try account(named: "Codex — Team account")
        let paused = try account(named: "Grok Build — Personal")
        #expect(Set(snapshots.keys) == [team.id, paused.id])
    }

    @Test func theUnreachableAgentStartsWithItsReadingFromThreeHoursAgo() throws {
        let team = try account(named: "Codex — Team account")
        let earlier = try #require(DemoData.snapshots(now: now)[team.id])
        #expect(earlier.status.isOK)
        #expect(earlier.lastSuccessAt == now.addingTimeInterval(-3 * 3600))
        #expect(earlier.planName == "Team")
        #expect(earlier.windows == DemoCatalog.windows(for: DemoCatalog.resolve(team), now: now))
    }

    @Test func thePausedAgentStartsWithItsWindowsAndNoFailure() throws {
        let paused = try account(named: "Grok Build — Personal")
        let idle = try #require(DemoData.snapshots(now: now)[paused.id])
        #expect(idle.status.isOK)
        #expect(idle.windows.map(\.usedFraction) == [0.27])
    }

    @Test func aFailedRefreshOfTheUnreachableAgentKeepsItsEarlierWindows() async throws {
        let team = try account(named: "Codex — Team account")
        let earlier = try #require(DemoData.snapshots(now: now)[team.id])
        let provider = try #require(DemoData.registry().provider(for: .codex))
        let outcome: Result<ProviderReading, ProviderError>
        do {
            let answer = try await provider.fetchUsage(for: team, in: PresentationTestEnvironment.make(now: now))
            outcome = .success(answer)
        } catch let error as ProviderError {
            outcome = .failure(error)
        }
        let updated = SnapshotReducer.reduce(previous: earlier, accountID: team.id, outcome: outcome, now: now)
        #expect(updated.status == .failed("Demo mode: the agent did not answer in time."))
        #expect(updated.windows == earlier.windows)
        #expect(updated.lastSuccessAt == earlier.lastSuccessAt)
        #expect(updated.fetchedAt == now)
    }

    @Test func historyCoversEveryAccountWithReadableWindows() throws {
        let history = DemoData.history(now: now)
        let accounts = DemoData.accounts(now: now)
        let geminiID = try #require(accounts.first(where: { $0.provider == .geminiCLI })?.id)
        // Gemini CLI never produces a reading, so it has no history; every other account does.
        #expect(history[geminiID] == nil)
        #expect(Set(history.keys) == Set(accounts.map(\.id)).subtracting([geminiID]))
    }

    @Test func historyIsOldestFirstAndEachWindowRises() {
        let history = DemoData.history(now: now)
        for demo in DemoCatalog.accounts {
            let points = history[demo.id] ?? []
            #expect(points.map(\.timestamp) == points.map(\.timestamp).sorted(), "\(demo.id.uuidString)")
            #expect(points.allSatisfy { $0.resetsAt != nil }, "\(demo.id.uuidString)")
            // A cached or unreachable reading is older than the clock, so its samples stop before now.
            let ceiling = now.addingTimeInterval(-DemoCatalog.readingAge(demo))
            #expect(points.allSatisfy { $0.timestamp <= ceiling }, "\(demo.id.uuidString)")
            for windowID in Set(points.map(\.windowID)) {
                let series = points.filter { $0.windowID == windowID }
                let rises = zip(series, series.dropFirst()).allSatisfy { $0.usedFraction <= $1.usedFraction }
                #expect(rises, "\(windowID)")
            }
        }
    }

    @Test func historyIsDeterministicForAFixedClock() {
        #expect(DemoData.history(now: now) == DemoData.history(now: now))
    }

    @Test func eachWindowsHistoryEndsAtItsCurrentReading() throws {
        // The chart’s last point is the number the header shows, taken at the moment of the reading. A window without a current
        // reading (a hand-maintained window not entered yet) has no history by design, so only the windows that count are checked.
        let history = DemoData.history(now: now)
        for demo in DemoCatalog.accounts {
            let readingTime = now.addingTimeInterval(-DemoCatalog.readingAge(demo))
            for window in DemoCatalog.windows(for: demo, now: now) where window.resetsAt != nil && WindowRanking.reportsUsage(window) {
                let series = (history[demo.id] ?? []).filter { $0.windowID == window.id }
                let last = try #require(series.last, "\(demo.id.uuidString) \(window.id) has no history.")
                #expect(abs(last.timestamp.timeIntervalSince(readingTime)) < 1, "\(demo.id.uuidString) \(window.id)")
                #expect(abs(last.usedFraction - window.usedFraction) < 1e-9, "\(demo.id.uuidString) \(window.id)")
            }
        }
    }

    @Test func codexFiveHourWindowForecastsAWillRunOut() async throws {
        // Hand-computed from the demo curve: the look-back holds 35 samples from 1 h before now.
        // Oldest sample is 0.549 at 0.976 h before now, so the rate is (0.88 - 0.549) / 0.976 = 0.339 an hour.
        // Projected: 0.88 + 0.339 x (5,700 / 3,600 h) = 1.416, so the limit is reached before the reset.
        let codex = try await reading(.codex)
        let codexID = try #require(DemoCatalog.accounts.first(where: { $0.kind == .codex })?.id)
        let fiveHour = try #require(window(codex, "five_hour"))
        let forecast = Forecast.make(window: fiveHour, history: DemoData.history(now: now)[codexID] ?? [], now: now)
        #expect(forecast.outlook == .willRunOut)
    }

    @Test func everyActiveWindowHasEnoughDemoHistoryToForecast() {
        let history = DemoData.history(now: now)
        for demo in DemoCatalog.accounts {
            for activeWindow in DemoCatalog.windows(for: demo, now: now) where WindowRanking.reportsUsage(activeWindow) && activeWindow.resetsAt != nil {
                let forecast = Forecast.make(window: activeWindow, history: history[demo.id] ?? [], now: now)
                #expect(forecast.outlook != .notEnoughData, "\(demo.id.uuidString) \(activeWindow.id)")
            }
        }
    }
}
