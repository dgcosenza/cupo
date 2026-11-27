import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// How a token count is made: the calls it makes, when it stops, what it reports and how long it takes. The counter is scripted,
/// except in the last test, which runs the real ledger over in-memory logs.
@Suite struct ProbeTokenRunnerTests {
    private let now = ProbeTokenTestSupport.now

    /// Three distinct tallies, one per interval, so that a mix-up between the intervals shows.
    private let tallies = [
        TokenTally(input: 1, output: 2, cacheRead: 3, cacheWrite: 4),
        TokenTally(input: 10, output: 20, cacheRead: 30, cacheWrite: 40),
        TokenTally(input: 100, output: 200, cacheRead: 300, cacheWrite: 400),
    ]

    /// Runs the Claude Code count over `environment` with `counter`, and returns the entries.
    private func run(
        _ counter: ScriptedTokenCounter,
        environment: ProviderEnvironment,
        sink: ProbeLineSink,
        readers: TokenLogRegistry = LiveProviders.tokenLogs(),
        kinds: [ProviderKind] = [.claudeCode]
    ) async -> [ProbeTokenEntry] {
        await ProbeTokenRunner.run(kinds: kinds, readers: readers, environment: environment,
                                   makeCounter: { _ in counter }, progress: { sink.append($0) })
    }

    // MARK: Calls and their outcome

    @Test func aCountThatCompletesAtOnceMakesOneCallAndReportsEveryInterval() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        let sink = ProbeLineSink()
        let entries = await run(ScriptedTokenCounter([tallies]), environment: parts.environment, sink: sink)
        #expect(entries.count == 1)
        #expect(entries[0].status == .complete)
        #expect(entries[0].tallies == tallies)
        #expect(entries[0].calls == 1)
        #expect(entries[0].logFiles == 1)
        #expect(sink.lines == ["Claude Code: call 1 is complete."])
    }

    @Test func aBacklogIsCountedAgainUntilTheCountCompletes() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        let sink = ProbeLineSink()
        let entries = await run(ScriptedTokenCounter([nil, nil, tallies]), environment: parts.environment, sink: sink)
        #expect(entries[0].status == .complete)
        #expect(entries[0].calls == 3)
        #expect(entries[0].tallies == tallies)
        #expect(sink.lines == [
            "Claude Code: call 1 left a backlog; counting again.",
            "Claude Code: call 2 left a backlog; counting again.",
            "Claude Code: call 3 is complete.",
        ])
    }

    @Test func aBacklogThatNeverClearsStopsAfterSixtyCallsAndReportsNoFigures() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        let sink = ProbeLineSink()
        let counter = ScriptedTokenCounter([])
        let entries = await run(counter, environment: parts.environment, sink: sink)
        let made = await counter.callCount
        #expect(entries[0].status == .incomplete)
        #expect(entries[0].calls == 60)
        #expect(made == 60)
        #expect(entries[0].tallies.isEmpty)
        #expect(sink.lines.count == 60)
        #expect(sink.lines.last == "Claude Code: call 60 left a backlog; stopping after 60 calls.")
    }

    @Test func aCountWithNoLogFilesStopsAfterOneCall() async {
        let parts = TestEnvironment.make()
        let sink = ProbeLineSink()
        let counter = ScriptedTokenCounter([])
        let entries = await run(counter, environment: parts.environment, sink: sink)
        let made = await counter.callCount
        #expect(entries[0].status == .noReadableLogs)
        #expect(entries[0].calls == 1)
        #expect(entries[0].logFiles == 0)
        #expect(entries[0].tallies.isEmpty)
        #expect(made == 1)
        #expect(sink.lines == ["Claude Code: call 1 found no readable log files."])
    }

    @Test func logsThatAreListedButCannotBeReadStopTheCountAfterOneCall() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        var environment = parts.environment
        environment.files = UnreadableFileAccess(parts.files)
        let sink = ProbeLineSink()
        let entries = await run(ScriptedTokenCounter([]), environment: environment, sink: sink)
        #expect(entries[0].status == .noReadableLogs)
        #expect(entries[0].logFiles == 1)
        #expect(entries[0].calls == 1)
        #expect(sink.lines == ["Claude Code: call 1 found no readable log files."])
    }

    @Test func logsThatAreMeasuredButCannotBeOpenedStopTheCountAfterOneCall() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        var environment = parts.environment
        environment.files = UnreadableFileAccess(parts.files, reportsSizes: true)
        let sink = ProbeLineSink()
        let counter = ScriptedTokenCounter([])
        let entries = await run(counter, environment: environment, sink: sink)
        let made = await counter.callCount
        #expect(entries[0].status == .noReadableLogs)
        #expect(entries[0].logFiles == 1)
        #expect(entries[0].calls == 1)
        #expect(made == 1)
        #expect(sink.lines == ["Claude Code: call 1 found no readable log files."])
    }

    @Test func theRealLedgerEndsAtOnceWhenEveryListedLogIsMeasuredButCannotBeOpened() async {
        // The ledger answers nothing for such logs, as it does for a backlog, so only the readability check tells them apart.
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        var environment = parts.environment
        environment.files = UnreadableFileAccess(parts.files, reportsSizes: true)
        let entries = await ProbeTokenRunner.run(
            kinds: [.claudeCode], readers: LiveProviders.tokenLogs(), environment: environment,
            makeCounter: { TokenLedger(storage: InMemoryAppStorage(), environment: $0) }, progress: { _ in })
        #expect(entries[0].status == .noReadableLogs)
        #expect(entries[0].calls == 1)
        #expect(entries[0].logFiles == 1)
        #expect(entries[0].tallies.isEmpty)
    }

    @Test func aKindWithoutAReaderHasNoLogsAndIsNeverCounted() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        let sink = ProbeLineSink()
        let counter = ScriptedTokenCounter([tallies])
        let entries = await run(counter, environment: parts.environment, sink: sink, readers: TokenLogRegistry())
        let made = await counter.callCount
        #expect(entries == [ProbeTokenEntry(kind: .claudeCode, name: "Claude Code", status: .noReadableLogs,
                                            logFiles: 0, calls: 0, seconds: 0, tallies: [])])
        #expect(made == 0)
        #expect(sink.lines.isEmpty)
    }

    @Test func theLogFilesConsideredCountEachPathOnce() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        let log = URL(fileURLWithPath: ClaudeCodeTokenLogTestSupport.projects + "/app/session.jsonl")
        let readers = TokenLogRegistry([DuplicatingLogReader(log: log)])
        let entries = await run(ScriptedTokenCounter([tallies]), environment: parts.environment,
                                sink: ProbeLineSink(), readers: readers)
        #expect(entries[0].logFiles == 1)
    }

    // MARK: Time and the request

    @Test func theSecondsOfTheWholeCountAreTheClockTimeOfItsCalls() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        let counter = ScriptedTokenCounter([nil, tallies], clock: parts.clock, secondsPerCall: 0.75)
        let entries = await run(counter, environment: parts.environment, sink: ProbeLineSink())
        #expect(entries[0].calls == 2)
        #expect(entries[0].seconds == 1.5)
    }

    @Test func theCountIsMadeForAnAccountOfTheKindAndItsIntervalsEndNow() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeOneClaudeLog(parts.files)
        let counter = ScriptedTokenCounter([tallies])
        _ = await run(counter, environment: parts.environment, sink: ProbeLineSink())
        let accounts = await counter.accounts
        let intervals = await counter.intervalsReceived
        #expect(accounts.count == 1)
        #expect(accounts.first?.provider == .claudeCode)
        #expect(accounts.first?.name == "Claude Code")
        #expect(accounts.first?.createdAt == now)
        #expect(intervals == [ProbeTokenWindow.intervals(endingAt: now)])
    }

    // MARK: The real ledger over in-memory logs

    @Test func theRealLedgerCountsEachIntervalFromTheLinesWithinIt() async {
        let parts = TestEnvironment.make()
        ProbeTokenTestSupport.writeClaudeLog(parts.files, "app/session.jsonl", lines: [
            // One hour old: within all three intervals.
            ProbeTokenTestSupport.claudeLine(messageID: "msg_TEST-A", timestamp: "2026-10-11T14:53:20Z",
                                             input: 100, output: 10, cacheWrite: 5, cacheRead: 50),
            // Six hours old: outside the last five hours.
            ProbeTokenTestSupport.claudeLine(messageID: "msg_TEST-B", timestamp: "2026-10-11T09:53:20Z",
                                             input: 200, output: 20, cacheWrite: 7, cacheRead: 70),
            // Three days old: only within the last seven days.
            ProbeTokenTestSupport.claudeLine(messageID: "msg_TEST-C", timestamp: "2026-10-08T15:53:20Z",
                                             input: 300, output: 30, cacheWrite: 9, cacheRead: 90),
            // Eight days old: within none of the intervals.
            ProbeTokenTestSupport.claudeLine(messageID: "msg_TEST-D", timestamp: "2026-10-03T15:53:20Z",
                                             input: 9999, output: 999, cacheWrite: 99, cacheRead: 999),
        ], modified: now)
        let entries = await ProbeTokenRunner.run(
            kinds: [.claudeCode], readers: LiveProviders.tokenLogs(), environment: parts.environment,
            makeCounter: { TokenLedger(storage: InMemoryAppStorage(), environment: $0) }, progress: { _ in })
        #expect(entries[0].status == .complete)
        #expect(entries[0].calls == 1)
        #expect(entries[0].logFiles == 1)
        #expect(entries[0].tallies == [
            TokenTally(input: 100, output: 10, cacheRead: 50, cacheWrite: 5),
            TokenTally(input: 300, output: 30, cacheRead: 120, cacheWrite: 12),
            TokenTally(input: 600, output: 60, cacheRead: 210, cacheWrite: 21),
        ])
    }
}
