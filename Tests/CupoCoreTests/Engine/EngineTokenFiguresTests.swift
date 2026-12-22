import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// Answers every refresh with the same reading, whichever account asks.
struct FixedReadingProvider: UsageProvider {
    let kind: ProviderKind
    let reading: ProviderReading

    func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        .found("Test agent.")
    }

    func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        reading
    }
}

/// A gate that suspends the task waiting on it, and blocks no thread, until the test opens it.
actor CatchUpGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Returns at once when the gate is open; otherwise suspends the caller until `open()`.
    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Opens the gate and resumes every task that waits on it. Calling it again has no effect.
    func open() {
        isOpen = true
        let resumed = waiters
        waiters.removeAll()
        for waiter in resumed {
            waiter.resume()
        }
    }
}

/// An app model whose one account is answered by `FixedReadingProvider`, with the given log reader and file system.
@MainActor
final class TokenFiguresHarness {
    static let account = EngineFixtures.account("Claude Code", provider: .claudeCode, id: EngineFixtures.claudeID)
    static let log = URL(fileURLWithPath: "/Users/tester/.claude/projects/p/session.jsonl")

    let clock: EngineClock
    let files: InMemoryFileAccess
    let storage: InMemoryAppStorage
    let model: AppModel

    init(reading: ProviderReading, reader: (any TokenLogReader)?, isDemo: Bool = false,
         tokenLimits: TokenLedger.Limits = TokenLedger.Limits()) {
        let clock = EngineClock(EngineFixtures.start)
        let files = InMemoryFileAccess()
        self.clock = clock
        self.files = files
        storage = InMemoryAppStorage(accounts: [Self.account])
        let environment = ProviderEnvironment(
            http: EngineNoHTTP(), files: files, keychain: EngineNoKeychain(), processes: EngineNoProcesses(),
            homeDirectory: URL(fileURLWithPath: "/Users/tester"), now: { clock.now })
        let registry = ProviderRegistry([FixedReadingProvider(kind: .claudeCode, reading: reading)])
        let logs = reader.map { TokenLogRegistry([$0]) } ?? TokenLogRegistry()
        model = AppModel(registry: registry, storage: storage, environment: environment, isDemo: isDemo,
                         tickInterval: 3600, tokenLogs: logs, tokenLimits: tokenLimits)
    }

    /// Loads the saved state and runs one refresh of the account.
    func refresh() async {
        await model.loadSavedState()
        await model.refresh(id: Self.account.id)
    }

    /// The windows of the stored snapshot of the account.
    var windows: [QuotaWindow] {
        model.snapshot(for: Self.account.id)?.windows ?? []
    }
}

@MainActor
@Suite struct EngineTokenFiguresTests {
    private let now = EngineFixtures.start

    /// Two log lines inside the five-hour window of the readings below, and one far outside it: 1 050 tokens in the window.
    private func writeLog(_ harness: TokenFiguresHarness) {
        let stamp = { (seconds: Double) in Int(EngineFixtures.start.timeIntervalSince1970 + seconds) }
        harness.files.setFile(TokenFiguresHarness.log,
                              "t=\(stamp(-1_000)) in=1000 out=0\nt=\(stamp(-100)) in=50 out=0\nt=\(stamp(-20_000)) in=7 out=0\n",
                              modified: EngineFixtures.start.addingTimeInterval(-100))
    }

    /// A window that resets `resetsIn` seconds from now and lasts `duration` seconds.
    private func window(_ id: String, used: Double, resetsIn: TimeInterval? = 9_000, duration: TimeInterval = 18_000,
                        disabled: Bool = false) -> QuotaWindow {
        QuotaWindow(id: id, kind: .custom, title: id, usedFraction: used,
                    resetsAt: resetsIn.map { now.addingTimeInterval($0) }, duration: duration, isDisabled: disabled)
    }

    private func reading(_ windows: [QuotaWindow]) -> ProviderReading {
        ProviderReading(windows: windows, source: .liveAPI)
    }

    @Test func aSuccessfulReadingGetsItsTokenFiguresAndTheEstimate() async {
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let harness = TokenFiguresHarness(reading: reading([window("five", used: 0.42)]), reader: reader)
        writeLog(harness)

        await harness.refresh()

        let five = harness.windows.first
        #expect(five?.tokensUsed == 1_050)
        // 1 050 × 0.58 ÷ 0.42 = 1 450.
        #expect(five?.estimatedTokensLeft == 1_450)
    }

    @Test func theEstimateIsOmittedOutsideTheUsageThresholdsButTheCountIsKept() async {
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let harness = TokenFiguresHarness(reading: reading([window("low", used: 0.02), window("high", used: 0.996),
                                                           window("middle", used: 0.42)]),
                                          reader: reader)
        writeLog(harness)

        await harness.refresh()

        let byID = Dictionary(uniqueKeysWithValues: harness.windows.map { ($0.id, $0) })
        #expect(byID["low"]?.tokensUsed == 1_050)
        #expect(byID["low"]?.estimatedTokensLeft == nil)
        #expect(byID["high"]?.tokensUsed == 1_050)
        #expect(byID["high"]?.estimatedTokensLeft == nil)
        #expect(byID["middle"]?.estimatedTokensLeft == 1_450)
    }

    @Test func aWindowWithoutAKnownStartIsLeftWithoutFigures() async {
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let harness = TokenFiguresHarness(reading: reading([window("unknown", used: 0.4, resetsIn: nil)]), reader: reader)
        writeLog(harness)

        await harness.refresh()

        #expect(harness.windows.first?.tokensUsed == nil)
        #expect(harness.windows.first?.estimatedTokensLeft == nil)
    }

    @Test func aDisabledWindowIsLeftWithoutFigures() async {
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let harness = TokenFiguresHarness(reading: reading([window("paused", used: 0.4, disabled: true)]), reader: reader)
        writeLog(harness)

        await harness.refresh()

        #expect(harness.windows.first?.tokensUsed == nil)
    }

    @Test func aWindowThatHasNotStartedYetIsLeftWithoutFigures() async {
        // The reset is 30 000 seconds away and the window lasts 18 000, so it starts 12 000 seconds from now.
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let harness = TokenFiguresHarness(reading: reading([window("future", used: 0.1, resetsIn: 30_000)]), reader: reader)
        writeLog(harness)

        await harness.refresh()

        #expect(harness.windows.first?.tokensUsed == nil)
    }

    @Test func demoModeIsNeverCounted() async {
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let harness = TokenFiguresHarness(reading: reading([window("five", used: 0.42)]), reader: reader, isDemo: true)
        writeLog(harness)

        await harness.refresh()

        #expect(harness.windows.first?.tokensUsed == nil)
    }

    @Test func anAgentWithoutATokenReaderKeepsNoFigures() async {
        let harness = TokenFiguresHarness(reading: reading([window("five", used: 0.42)]), reader: nil)
        writeLog(harness)

        await harness.refresh()

        #expect(harness.windows.first?.tokensUsed == nil)
    }

    @Test func aReaderWithNoLogsPublishesTheReadingUnchanged() async {
        let reader = TestLogReader(files: [])
        let harness = TokenFiguresHarness(reading: reading([window("five", used: 0.42)]), reader: reader)

        await harness.refresh()

        #expect(harness.windows == [window("five", used: 0.42)])
    }

    @Test func aWindowWithoutACurrentReadingKeepsNoFiguresBesideACurrentOne() async {
        // Both windows have a known start inside the log's range, so only the reading rule keeps them without figures.
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let missing = QuotaWindow(id: "missing", kind: .custom, title: "missing", usedFraction: 0.3,
                                  resetsAt: now.addingTimeInterval(9_000), duration: 18_000, reading: .missing)
        let outdated = QuotaWindow(id: "outdated", kind: .custom, title: "outdated", usedFraction: 0.3,
                                   resetsAt: now.addingTimeInterval(9_000), duration: 18_000, reading: .outdated)
        let harness = TokenFiguresHarness(reading: reading([window("five", used: 0.42), missing, outdated]), reader: reader)
        writeLog(harness)

        await harness.refresh()

        let byID = Dictionary(uniqueKeysWithValues: harness.windows.map { ($0.id, $0) })
        #expect(byID["five"]?.tokensUsed == 1_050)
        #expect(byID["missing"]?.tokensUsed == nil)
        #expect(byID["missing"]?.estimatedTokensLeft == nil)
        #expect(byID["outdated"]?.tokensUsed == nil)
        #expect(byID["outdated"]?.estimatedTokensLeft == nil)
    }

    @Test func aCountLeftUnfinishedIsPublishedWithoutFiguresAndTheNextRefreshFinishesIt() async {
        // The read budget is smaller than the log, so the first count leaves a backlog and starts a catch-up count.
        // The catch-up count is held at its start by a gate, so no second ledger call runs until the test releases it
        // (E4.2). The reading is published without figures, and no thread is blocked. Once the gate is cleared, the next
        // refresh cancels the held catch-up, counts on, and its catch-up finishes the log and writes the figures.
        var limits = TokenLedger.Limits()
        limits.readBudget = 40
        limits.chunkSize = 16
        let reader = TestLogReader(files: [TokenFiguresHarness.log])
        let harness = TokenFiguresHarness(reading: reading([window("five", used: 0.42)]), reader: reader, tokenLimits: limits)
        writeLog(harness)
        let gate = CatchUpGate()
        harness.model.beforeCatchUp = { _ in await gate.wait() }

        await harness.refresh()

        #expect(harness.windows.first?.usedFraction == 0.42)
        #expect(harness.windows.first?.tokensUsed == nil)
        #expect(harness.model.catchUpCounts[TokenFiguresHarness.account.id] != nil)

        // Remove the hold before the next refresh, then open the gate so the cancelled first catch-up exits cleanly.
        // An automatic refresh: a user refresh within five seconds of the last one would be ignored.
        harness.model.beforeCatchUp = nil
        await harness.model.refresh(id: TokenFiguresHarness.account.id, userInitiated: false)
        await gate.open()
        let finished = await pollUntil { harness.windows.first?.tokensUsed != nil }

        #expect(finished)
        #expect(harness.windows.first?.tokensUsed == 1_050)
        #expect(harness.windows.first?.estimatedTokensLeft == 1_450)
        await harness.model.prepareForTermination()
    }
}
