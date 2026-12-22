import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// A provider that answers every refresh with one reading and counts its reads, so that a test can see whether a token
/// count asked the provider for anything. A catch-up count must read only the agent's logs (E4.2).
final class CountingReadingProvider: UsageProvider, @unchecked Sendable {
    let kind: ProviderKind = .claudeCode
    private let reading: ProviderReading
    private let lock = NSLock()
    private var reads = 0

    init(reading: ProviderReading) {
        self.reading = reading
    }

    /// How many times `fetchUsage` was called.
    var readCount: Int {
        lock.withLock { reads }
    }

    func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        .found("Test agent.")
    }

    func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        lock.withLock { reads += 1 }
        return reading
    }
}

/// An app model with one Claude Code account, its logs in memory and a token ledger whose read budget the test chooses.
@MainActor
private final class CatchUpHarness {
    static let log = URL(fileURLWithPath: "/Users/tester/.claude/projects/p/session.jsonl")
    static let account = EngineFixtures.account("Claude Code", provider: .claudeCode, id: EngineFixtures.claudeID)

    let clock: EngineClock
    let files: InMemoryFileAccess
    let storage: InMemoryAppStorage
    let provider: CountingReadingProvider
    let model: AppModel

    init(limits: TokenLedger.Limits) {
        let clock = EngineClock(EngineFixtures.start)
        let files = InMemoryFileAccess()
        let storage = InMemoryAppStorage(accounts: [Self.account])
        let provider = CountingReadingProvider(reading: ProviderReading(
            windows: [EngineFixtures.window("five_hour", used: 0.5, resetsAt: EngineFixtures.start.addingTimeInterval(9_000))],
            source: .liveAPI))
        let environment = ProviderEnvironment(
            http: EngineNoHTTP(), files: files, keychain: EngineNoKeychain(), processes: EngineNoProcesses(),
            homeDirectory: URL(fileURLWithPath: "/Users/tester"), now: { clock.now })
        self.clock = clock
        self.files = files
        self.storage = storage
        self.provider = provider
        model = AppModel(registry: ProviderRegistry([provider]), storage: storage, environment: environment,
                         isDemo: false, tickInterval: 3_600,
                         tokenLogs: TokenLogRegistry([TestLogReader(files: [Self.log])]), tokenLimits: limits)
    }

    /// Four lines of 100, 200, 300 and 400 fresh input tokens, all inside the five-hour window: 1 000 tokens in all.
    func writeFourLines() {
        let start = Int(EngineFixtures.start.timeIntervalSince1970)
        let text = (1...4).map { index in "t=\(start - 1_000 + index * 60) in=\(index * 100) out=0\n" }.joined()
        files.setFile(Self.log, text, modified: EngineFixtures.start.addingTimeInterval(-100))
    }

    /// `count` lines of one fresh input token each, all inside the five-hour window: `count` tokens in all.
    func writeLines(_ count: Int) {
        let start = Int(EngineFixtures.start.timeIntervalSince1970)
        let text = (0..<count).map { "t=\(start - 1_000 + $0) in=1 out=0\n" }.joined()
        files.setFile(Self.log, text, modified: EngineFixtures.start.addingTimeInterval(-100))
    }
}

@MainActor
@Suite struct EngineTokenCatchUpTests {
    private let now = EngineFixtures.start

    /// A budget of 40 bytes read in chunks of 16: the four lines above need several calls, so the first count leaves a backlog.
    private var backlogLimits: TokenLedger.Limits {
        var limits = TokenLedger.Limits()
        limits.readBudget = 40
        limits.chunkSize = 16
        return limits
    }

    @Test func aBacklogIsFinishedByACatchUpCountThatReadsNoProvider() async throws {
        let harness = CatchUpHarness(limits: backlogLimits)
        harness.writeFourLines()
        await harness.model.loadSavedState()

        await harness.model.refresh(id: CatchUpHarness.account.id)
        let finished = await pollUntil {
            harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed != nil
        }

        #expect(finished)
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == 1_000)
        #expect(harness.provider.readCount == 1)
        let saved = try harness.storage.loadSnapshots()
        #expect(saved[CatchUpHarness.account.id]?.windows.first?.tokensUsed == 1_000)
    }

    @Test func aCountThatFinishesInOneCallStartsNoCatchUp() async {
        let harness = CatchUpHarness(limits: TokenLedger.Limits())
        harness.writeFourLines()
        await harness.model.loadSavedState()

        await harness.model.refresh(id: CatchUpHarness.account.id)

        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == 1_000)
        #expect(harness.model.catchUpCounts.isEmpty)
    }

    @Test func terminatingEndsTheCatchUpCountsAndStartsNoOthers() async {
        let harness = CatchUpHarness(limits: backlogLimits)
        harness.writeFourLines()
        await harness.model.loadSavedState()
        await harness.model.refresh(id: CatchUpHarness.account.id)

        await harness.model.prepareForTermination()

        #expect(harness.model.catchUpCounts.isEmpty)
    }

    @Test func aFigureGoesOnlyToTheWindowOfTheSamePeriodAndIsTheFreshCount() {
        let harness = CatchUpHarness(limits: TokenLedger.Limits())
        let resetsAt = now.addingTimeInterval(9_000)
        harness.model.setSnapshot(EngineFixtures.snapshot(CatchUpHarness.account.id, windows: [
            EngineFixtures.window("five_hour", used: 0.5, resetsAt: resetsAt),
        ]))
        let interval = DateInterval(start: now.addingTimeInterval(-9_000), end: now)
        let tally = TokenTally(input: 50, output: 10, cacheRead: 3_000_000, cacheWrite: 5)

        // The window has moved on to another period: nothing is written.
        harness.model.writeTokenFigures(accountID: CatchUpHarness.account.id, targets: [
            TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt.addingTimeInterval(18_000), interval: interval),
        ], tallies: [tally])
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == nil)

        // The same period: the fresh tokens are written together with the whole breakdown.
        harness.model.writeTokenFigures(accountID: CatchUpHarness.account.id, targets: [
            TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt, interval: interval),
        ], tallies: [tally])
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == 65)
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokenBreakdown == tally)
    }

    /// A budget of one log line per ledger call: every line of `writeLines` is 24 bytes. A call reads up to its budget, but
    /// starts again at the last complete line, so a budget smaller than a line would never finish it; the production budget
    /// is far larger than the longest line Cupo keeps (see `TokenLedger.Limits`).
    private var oneLineLimits: TokenLedger.Limits {
        var limits = TokenLedger.Limits()
        limits.readBudget = 24
        limits.chunkSize = 24
        return limits
    }

    @Test func aCatchUpCountThatFinishesWithinTheCallLimitWritesTheFigures() async {
        // Three lines, one per call: the refresh reads the first, the catch-up the other two.
        let harness = CatchUpHarness(limits: oneLineLimits)
        harness.writeLines(3)
        await harness.model.loadSavedState()

        await harness.model.refresh(id: CatchUpHarness.account.id)
        let finished = await pollUntil {
            harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed != nil
        }

        #expect(finished)
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == 3)
    }

    @Test func aCatchUpCountStopsAtTheCallLimitAndWritesNothingWhileTheBacklogRemains() async {
        // 300 lines at one line per call need more calls than `maximumCatchUpCalls`, so the count stops with a backlog left.
        let harness = CatchUpHarness(limits: oneLineLimits)
        harness.writeLines(300)
        await harness.model.loadSavedState()

        await harness.model.refresh(id: CatchUpHarness.account.id)
        let stopped = await pollUntil { harness.model.catchUpCounts.isEmpty }

        #expect(stopped)
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == nil)
    }

    @Test func aCatchUpCountReadsNothingForAnAccountThatIsDisabledOrDeleted() async {
        let harness = CatchUpHarness(limits: TokenLedger.Limits())
        harness.writeFourLines()
        await harness.model.loadSavedState()
        let resetsAt = now.addingTimeInterval(9_000)
        harness.model.setSnapshot(EngineFixtures.snapshot(CatchUpHarness.account.id, windows: [
            EngineFixtures.window("five_hour", used: 0.5, resetsAt: resetsAt),
        ]))
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        let reader = TestLogReader(files: [CatchUpHarness.log])

        var disabled = CatchUpHarness.account
        disabled.isEnabled = false
        harness.model.replaceAccounts([disabled])
        await harness.model.runCatchUp(accountID: CatchUpHarness.account.id, reader: reader, targets: [target])
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == nil)

        harness.model.replaceAccounts([])
        await harness.model.runCatchUp(accountID: CatchUpHarness.account.id, reader: reader, targets: [target])
        #expect(harness.model.snapshot(for: CatchUpHarness.account.id)?.windows.first?.tokensUsed == nil)
    }

    @Test func aCatchUpFromAnOlderReadingDoesNotReplaceANewerFigure() async {
        let harness = CatchUpHarness(limits: TokenLedger.Limits())
        harness.writeFourLines()
        await harness.model.loadSavedState()
        let id = CatchUpHarness.account.id
        let resetsAt = now.addingTimeInterval(9_000)
        var window = EngineFixtures.window("five_hour", used: 0.5, resetsAt: resetsAt)
        window.tokensUsed = 5_000
        harness.model.setSnapshot(EngineFixtures.snapshot(id, windows: [window]))
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        let reader = TestLogReader(files: [CatchUpHarness.log])

        harness.model.tokenFigureEpoch[id] = 1
        harness.model.startCatchUp(for: CatchUpHarness.account, reader: reader, targets: [target])
        harness.model.tokenFigureEpoch[id] = 2
        let stopped = await pollUntil { harness.model.catchUpCounts.isEmpty }

        #expect(stopped)
        #expect(harness.model.snapshot(for: id)?.windows.first?.tokensUsed == 5_000)
        await harness.model.prepareForTermination()
    }

    @Test func aSecondCatchUpForTheSameAccountDoesNotStartWhileTheFirstIsRegistered() async {
        // Both requests are made without a suspension in between, so the first catch-up has not run when the second is asked for.
        let harness = CatchUpHarness(limits: backlogLimits)
        harness.writeFourLines()
        await harness.model.loadSavedState()
        let resetsAt = now.addingTimeInterval(9_000)
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        let reader = TestLogReader(files: [CatchUpHarness.log])
        let id = CatchUpHarness.account.id

        harness.model.startCatchUp(for: CatchUpHarness.account, reader: reader, targets: [target])
        let first = harness.model.catchUpCounts[id]
        harness.model.startCatchUp(for: CatchUpHarness.account, reader: reader, targets: [target])

        #expect(first != nil)
        #expect(harness.model.catchUpCounts.count == 1)
        #expect(harness.model.catchUpCounts[id] == first)
        await harness.model.prepareForTermination()
    }

    @Test func aCountThatFinishesWhileItsRefreshIsInFlightGivesItsFiguresToThatRefreshsSnapshot() async {
        // The count finishes first: no snapshot exists yet and the refresh that owns the coming snapshot is still in flight.
        let harness = CatchUpHarness(limits: TokenLedger.Limits())
        await harness.model.loadSavedState()
        let id = CatchUpHarness.account.id
        let resetsAt = now.addingTimeInterval(9_000)
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        let token = UUID()
        harness.model.attemptTokens[id] = token
        harness.model.writeTokenFigures(accountID: id, targets: [target], tallies: [TokenTally(input: 1_000)])
        #expect(harness.model.snapshot(for: id) == nil)
        #expect(harness.model.pendingTokenFigures[id] != nil)

        // The refresh then stores its snapshot, which carries the figures of the count.
        let reading = ProviderReading(windows: [EngineFixtures.window("five_hour", used: 0.5, resetsAt: resetsAt)], source: .liveAPI)
        harness.model.completeAttempt(id: id, token: token, revision: 0, outcome: .success(reading))

        #expect(harness.model.snapshot(for: id)?.windows.first?.tokensUsed == 1_000)
        #expect(harness.model.pendingTokenFigures[id] == nil)
        await harness.model.prepareForTermination()
    }

    @Test func aNewRefreshThatFinishesInOneCallClearsThePreviousCatchUpWithoutLeaking() async {
        let harness = CatchUpHarness(limits: TokenLedger.Limits())
        harness.writeFourLines()
        await harness.model.loadSavedState()
        let id = CatchUpHarness.account.id
        let resetsAt = now.addingTimeInterval(9_000)
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        let reader = TestLogReader(files: [CatchUpHarness.log])
        let gate = CatchUpGate()
        harness.model.beforeCatchUp = { _ in await gate.wait() }
        harness.model.startCatchUp(for: CatchUpHarness.account, reader: reader, targets: [target])
        #expect(harness.model.catchUpCounts[id] != nil)

        // A fresh refresh finishes in one call: it cancels and removes the old catch-up and leaves catchUpCounts empty.
        harness.model.beforeCatchUp = nil
        await harness.model.refresh(id: id, userInitiated: false)
        await gate.open()

        #expect(harness.model.snapshot(for: id)?.windows.first?.tokensUsed == 1_000)
        #expect(harness.model.catchUpCounts.isEmpty)
        await harness.model.prepareForTermination()
    }

    @Test func stalePendingTokenFiguresFromAnOlderEpochDoNotOverwriteFreshFigures() async {
        let harness = CatchUpHarness(limits: TokenLedger.Limits())
        harness.writeFourLines()
        await harness.model.loadSavedState()
        let id = CatchUpHarness.account.id
        let resetsAt = now.addingTimeInterval(9_000)
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        // Simulate an older catch-up storing pending figures while a newer refresh is fetching.
        harness.model.pendingTokenFigures[id] = PendingTokenFigures(targets: [target], tallies: [TokenTally(input: 77)])

        await harness.model.refresh(id: id, userInitiated: false)

        #expect(harness.model.snapshot(for: id)?.windows.first?.tokensUsed == 1_000)
        #expect(harness.model.pendingTokenFigures[id] == nil)
        await harness.model.prepareForTermination()
    }

    @Test func aStaleEpochCannotStartACatchUpAfterANewerReading() async {
        let harness = CatchUpHarness(limits: backlogLimits)
        harness.writeFourLines()
        await harness.model.loadSavedState()
        let id = CatchUpHarness.account.id
        let resetsAt = now.addingTimeInterval(9_000)
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        let reader = TestLogReader(files: [CatchUpHarness.log])

        harness.model.tokenFigureEpoch[id] = 3
        harness.model.startCatchUp(for: CatchUpHarness.account, reader: reader, targets: [target], epoch: 2)

        #expect(harness.model.catchUpCounts.isEmpty)
        await harness.model.prepareForTermination()
    }

    @Test func disablingAnAccountCancelsAndClearsItsCatchUpCount() async {
        let harness = CatchUpHarness(limits: backlogLimits)
        harness.writeFourLines()
        await harness.model.loadSavedState()
        let id = CatchUpHarness.account.id
        let resetsAt = now.addingTimeInterval(9_000)
        let target = TokenCountTarget(windowID: "five_hour", resetsAt: resetsAt,
                                      interval: DateInterval(start: now.addingTimeInterval(-9_000), end: now))
        let reader = TestLogReader(files: [CatchUpHarness.log])
        let gate = CatchUpGate()
        harness.model.beforeCatchUp = { _ in await gate.wait() }
        harness.model.startCatchUp(for: CatchUpHarness.account, reader: reader, targets: [target])
        #expect(harness.model.catchUpCounts[id] != nil)

        harness.model.setEnabled(false, id: id)
        await gate.open()

        #expect(harness.model.catchUpCounts.isEmpty)
        await harness.model.prepareForTermination()
    }
}
