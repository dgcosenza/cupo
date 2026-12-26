import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The reading through the fakes: the database failures, the facts of the fixture row, the log, the database path and the
/// token budgets.
@Suite struct OpenCodeFlowTests {
    /// A rig whose database exists and whose `sqlite3` answers with `answer`.
    private func makeRig(answer: String = OpenCodeFixtures.usageRow, exitCode: Int32 = 0) -> OpenCodeRig {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.answerQueries(answer, exitCode: exitCode)
        return rig
    }

    // MARK: Database failures

    @Test func aMissingDatabaseFailsWithNotInstalledAndRunsNothing() async {
        let rig = OpenCodeRig()
        rig.answerQueries(OpenCodeFixtures.usageRow)
        let error = await rig.providerError(for: OpenCodeRig.account())
        #expect(error == .notInstalled("OpenCode has not stored any sessions on this Mac."))
        #expect(rig.runs.runs.isEmpty)
    }

    @Test func aQueryThatExitsWithAnErrorIsUnreadable() async {
        let error = await makeRig(answer: "", exitCode: 1).providerError(for: OpenCodeRig.account())
        #expect(error == .invalidResponse("OpenCode’s database could not be read."))
    }

    @Test func anAnswerThatIsNotTheUsageRowIsUnreadable() async {
        let error = await makeRig(answer: "{\"unexpected\":true}").providerError(for: OpenCodeRig.account())
        #expect(error == .invalidResponse("OpenCode’s database could not be read."))
    }

    @Test func aToolThatCannotStartPassesItsErrorOn() async {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.parts.processes.onRun(tool: OpenCodeRig.sqliteTool) { _, _ in
            throw ProviderError.notInstalled("sqlite3 is not installed.")
        }
        let error = await rig.providerError(for: OpenCodeRig.account())
        #expect(error == .notInstalled("sqlite3 is not installed."))
    }

    @Test func aQueryThatDoesNotFinishInTimePassesItsErrorOn() async {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.parts.processes.onRun(tool: OpenCodeRig.sqliteTool) { _, _ in
            throw ProviderError.network("sqlite3 did not finish in time.")
        }
        let error = await rig.providerError(for: OpenCodeRig.account())
        #expect(error == .network("sqlite3 did not finish in time."))
    }

    @Test func aCancelledQueryPropagatesCancellation() async {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.parts.processes.onRun(tool: OpenCodeRig.sqliteTool) { _, _ in
            throw CancellationError()
        }
        let thrown = await rig.thrownError(for: OpenCodeRig.account())
        #expect(thrown is CancellationError)
    }

    @Test func anErrorOfAnyOtherTypeFromTheToolIsReadAsAnUnreadableDatabase() async {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.parts.processes.onRun(tool: OpenCodeRig.sqliteTool) { _, _ in
            throw OpenCodeTransportFailure()
        }
        let error = await rig.providerError(for: OpenCodeRig.account())
        #expect(error == .invalidResponse("OpenCode’s database could not be read."))
    }

    // MARK: Facts of the usage

    @Test func theFixtureRowGivesTheUsageFactsAndNoWindowWithoutAKey() async throws {
        let rig = makeRig()
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [
            UsageFact(label: "Last 5 hours", value: "1.25M tokens · $0.42"),
            UsageFact(label: "Today", value: "4.3M tokens · $1.37"),
            UsageFact(label: "This week", value: "286M tokens · $8.72"),
            UsageFact(label: "Models this week", value: "nemotron-3-ultra-free, openrouter/nvidia/nemotron-3-super-120b-a12b:free"),
        ])
        #expect(reading.source == .localCache)
        #expect(reading.dataAsOf == nil)
        #expect(reading.planName == nil)
        #expect(reading.accountLabel == nil)
    }

    @Test func noSavedKeyMakesNoRequestAtAll() async throws {
        let rig = makeRig()
        _ = try await rig.reading(for: OpenCodeRig.account())
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func anEmptyDatabaseIsAValidReadingOfZeros() async throws {
        let rig = makeRig(answer: "[]")
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [
            UsageFact(label: "Last 5 hours", value: "0 tokens"),
            UsageFact(label: "Today", value: "0 tokens"),
            UsageFact(label: "This week", value: "0 tokens"),
        ])
    }

    @Test func aPeriodWithoutCostOmitsTheCostPart() async throws {
        let answer = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"cost_5h\":0.42", with: "\"cost_5h\":0")
        let reading = try await makeRig(answer: answer).reading(for: OpenCodeRig.account())
        #expect(reading.facts.first == UsageFact(label: "Last 5 hours", value: "1.25M tokens"))
    }

    // MARK: The database path

    @Test func theDatabasePathSettingReplacesTheDefaultAndIsExpandedFromHome() async throws {
        let rig = OpenCodeRig()
        rig.addDatabase(at: URL(fileURLWithPath: "/Users/tester/custom/opencode.db"))
        rig.answerQueries("[]")
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.databasePath: "~/custom/opencode.db"])
        _ = try await rig.reading(for: account)
        let run = try #require(rig.runs.runs.first)
        #expect(run.arguments[4] == "/Users/tester/custom/opencode.db")
    }

    @Test func aDatabasePathSettingThatNamesNoFileIsNotInstalledEvenWhenTheDefaultExists() async {
        let rig = makeRig()
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.databasePath: "~/missing/opencode.db"])
        let error = await rig.providerError(for: account)
        #expect(error == .notInstalled("OpenCode has not stored any sessions on this Mac."))
        #expect(rig.runs.runs.isEmpty)
    }

    // MARK: Token budgets

    @Test func aDailyBudgetShowsTodaysShareTheTokensUsedAndTheTokensLeft() async throws {
        let rig = makeRig()
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.dailyTokenBudget: "5M"])
        let reading = try await rig.reading(for: account)
        let window = try #require(reading.windows.first)
        #expect(reading.windows.count == 1)
        #expect(window.id == "budget_daily")
        #expect(window.kind == .daily)
        #expect(window.title == "Daily token budget")
        #expect(window.usedFraction == 0.86)
        #expect(window.duration == 86_400)
        #expect(window.tokensUsed == 4_300_000)
        #expect(window.estimatedTokensLeft == 700_000)
        #expect(window.tokensLeftIsExact)
        // The reference clock is Sunday 15:53 UTC; the day ends at the next UTC midnight of the rig's calendar.
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_791_763_200))
    }

    @Test func aWeeklyBudgetResetsAtTheStartOfTheNextWeekAndCapsItsShare() async throws {
        let rig = makeRig()
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.weeklyTokenBudget: "100M"])
        let reading = try await rig.reading(for: account)
        let window = try #require(reading.windows.first)
        #expect(window.id == "budget_weekly")
        #expect(window.kind == .weekly)
        #expect(window.title == "Weekly token budget")
        #expect(window.usedFraction == 1)
        #expect(window.duration == 604_800)
        #expect(window.tokensUsed == 286_400_000)
        #expect(window.estimatedTokensLeft == 0)
        #expect(window.tokensLeftIsExact)
        // The week of the reference clock runs from Monday 2026-10-05 to Monday 2026-10-12, both in UTC.
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_791_763_200))
    }

    @Test func theDailyBudgetComesBeforeTheWeeklyBudget() async throws {
        let rig = makeRig()
        let account = OpenCodeRig.account(settings: [
            ProviderSettingKey.weeklyTokenBudget: "100M",
            ProviderSettingKey.dailyTokenBudget: "5M",
        ])
        let reading = try await rig.reading(for: account)
        #expect(reading.windows.map(\.id) == ["budget_daily", "budget_weekly"])
    }

    @Test func aBudgetOfZeroOrBlankAddsNoWindowAndNoFact() async throws {
        let rig = makeRig()
        let account = OpenCodeRig.account(settings: [
            ProviderSettingKey.dailyTokenBudget: "0",
            ProviderSettingKey.weeklyTokenBudget: "   ",
        ])
        let reading = try await rig.reading(for: account)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts.count == 4)
    }

    @Test func aBudgetThatIsNotANumberAddsOneFactAndNoWindow() async throws {
        let rig = makeRig()
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.dailyTokenBudget: "lots of tokens"])
        let reading = try await rig.reading(for: account)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts.last == UsageFact(label: "Daily token budget", value: "Could not be read as a number of tokens."))
        #expect(reading.facts.count == 5)
    }

    @Test func aWeeklyBudgetThatIsNotANumberNamesTheWeeklyBudget() async throws {
        let rig = makeRig()
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.weeklyTokenBudget: "5 MB"])
        let reading = try await rig.reading(for: account)
        #expect(reading.facts.last == UsageFact(label: "Weekly token budget", value: "Could not be read as a number of tokens."))
    }

    // MARK: The log

    @Test func aRecentRateLimitInTheLogAddsItsFact() async throws {
        let rig = makeRig()
        rig.write("timestamp=2026-10-11T14:53:20.453Z level=ERROR run=2cfa45ae message=\"Failed to drain Session\" cause=\"AI.Error: Rate limit exceeded. Please try again later.\"\n", at: OpenCodeRig.log)
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts == [
            UsageFact(label: "Last 5 hours", value: "1.25M tokens · $0.42"),
            UsageFact(label: "Today", value: "4.3M tokens · $1.37"),
            UsageFact(label: "This week", value: "286M tokens · $8.72"),
            UsageFact(label: "Models this week", value: "nemotron-3-ultra-free, openrouter/nvidia/nemotron-3-super-120b-a12b:free"),
            UsageFact(label: "Free-model limit", value: "Hit 1h 00m ago"),
        ])
    }

    @Test func theLogFactNamesTheModelWhenTheLineDoes() async throws {
        let rig = makeRig()
        rig.write("timestamp=2026-10-11T15:53:19.000Z level=ERROR modelID=mimo-v2.6-flash-free cause=\"AI.Error: Rate limit exceeded\"\n", at: OpenCodeRig.log)
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts.last == UsageFact(label: "Free-model limit", value: "Hit 1s ago · mimo-v2.6-flash-free"))
    }

    @Test func aLogWithoutAUsefulLineAddsNoFact() async throws {
        let rig = makeRig()
        rig.write(#"""
        timestamp=2026-10-09T14:53:20.453Z level=ERROR cause="AI.Error: Rate limit exceeded."
        timestamp=2026-10-11T14:53:20.331Z level=INFO run=74d0a168 message="spawning process" command=/bin/zsh args="[grep -a Rate limit exceeded]"
        timestamp=2026-10-11T15:53:20.331Z level=ERROR cause="AI.Error: something else"
        """#, at: OpenCodeRig.log)
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts.count == 4)
    }
}
