import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// When the token ledger is written: at most once per ten minutes while it changes, at once when a backlog completes, and
/// on shutdown (E4.2). A ledger that is not saved only means that its logs are read again at the next launch.
@Suite struct TokenLedgerSavePolicyTests {
    /// 2026-10-11T15:53:20Z, as in the other ledger tests.
    private let t0 = Date(timeIntervalSince1970: 1_791_734_000)
    private let account = AgentAccount(name: "Claude Code", provider: .claudeCode)
    private let logA = URL(fileURLWithPath: "/Users/tester/.claude/projects/a/session.jsonl")

    /// An interval that covers every line these tests write.
    private var everything: [DateInterval] {
        [DateInterval(start: t0.addingTimeInterval(-3_600), end: t0.addingTimeInterval(3_600))]
    }

    /// A log line of `input` fresh tokens, written `seconds` after `t0`.
    private func line(_ seconds: Double, input: Int) -> String {
        "t=\(Int(t0.timeIntervalSince1970 + seconds)) in=\(input) out=0"
    }

    /// The file contents of `lines`, each followed by a line break.
    private func text(_ lines: [String]) -> String {
        lines.map { $0 + "\n" }.joined()
    }

    @Test func aChangeWithinTenMinutesOfTheLastSaveWaitsForTheNextSaveDue() async {
        let harness = LedgerHarness(clock: t0)
        let ledger = TokenLedger(storage: harness.storage, environment: harness.environment, limits: TokenLedger.Limits())
        let reader = TestLogReader(files: [logA])
        harness.files.setFile(logA, text([line(0, input: 1)]), modified: t0)
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 1)

        harness.clock.now = t0.addingTimeInterval(60)
        harness.files.setFile(logA, text([line(0, input: 1), line(60, input: 2)]), modified: t0.addingTimeInterval(60))
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 1)

        harness.clock.now = t0.addingTimeInterval(600)
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 2)
    }

    @Test func aBacklogThatCompletesIsSavedAtOnceEvenWithinTenMinutes() async {
        let harness = LedgerHarness(clock: t0)
        var limits = TokenLedger.Limits()
        limits.readBudget = 40
        limits.chunkSize = 16
        let ledger = TokenLedger(storage: harness.storage, environment: harness.environment, limits: limits)
        let reader = TestLogReader(files: [logA])
        harness.files.setFile(logA, text([line(0, input: 1)]), modified: t0)
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 1)

        harness.clock.now = t0.addingTimeInterval(60)
        harness.files.setFile(logA, text([line(0, input: 1), line(60, input: 2), line(120, input: 3), line(180, input: 4)]),
                              modified: t0.addingTimeInterval(180))
        var result = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(result == .backlog)
        #expect(harness.storage.ledgerSaves == 1)

        var calls = 0
        while result == .backlog, calls < 100 {
            result = await ledger.count(for: account, reader: reader, intervals: everything)
            calls += 1
        }
        #expect(result != .backlog)
        #expect(harness.storage.ledgerSaves == 2)
    }

    @Test func anotherAccountFinishingDoesNotCloseAnOpenBacklog() async {
        let harness = LedgerHarness(clock: t0)
        let otherAccount = AgentAccount(name: "Other", provider: .claudeCode)
        let logB = URL(fileURLWithPath: "/Users/tester/.claude/projects/b/session.jsonl")
        var limits = TokenLedger.Limits()
        limits.readBudget = 30
        limits.chunkSize = 16
        let ledger = TokenLedger(storage: harness.storage, environment: harness.environment, limits: limits)
        harness.files.setFile(logA, text([line(0, input: 1), line(60, input: 2)]), modified: t0)
        harness.files.setFile(logB, text([line(0, input: 3)]), modified: t0)

        let first = await ledger.count(for: account, reader: TestLogReader(files: [logA]), intervals: everything)
        #expect(first == .backlog)
        #expect(harness.storage.ledgerSaves == 1)

        let other = await ledger.count(for: otherAccount, reader: TestLogReader(files: [logB]), intervals: everything)
        #expect(other == .ready([TokenTally(input: 3, output: 0, cacheRead: 0, cacheWrite: 0)]))
        // Only the account with the backlog may close it; another account finishing must not force a save.
        #expect(harness.storage.ledgerSaves == 1)
    }

    @Test func flushSavesTheChangesThatAreWaitingAndNothingWhenNothingChanged() async {
        let harness = LedgerHarness(clock: t0)
        let ledger = TokenLedger(storage: harness.storage, environment: harness.environment, limits: TokenLedger.Limits())
        let reader = TestLogReader(files: [logA])
        await ledger.flush()
        #expect(harness.storage.ledgerSaves == 0)

        harness.files.setFile(logA, text([line(0, input: 1)]), modified: t0)
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 1)

        harness.clock.now = t0.addingTimeInterval(60)
        harness.files.setFile(logA, text([line(0, input: 1), line(60, input: 2)]), modified: t0.addingTimeInterval(60))
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 1)

        await ledger.flush()
        #expect(harness.storage.ledgerSaves == 2)
        await ledger.flush()
        #expect(harness.storage.ledgerSaves == 2)
    }

    @Test func aClockSetBackCountsAsDueSoTheSavesDoNotStop() async {
        let harness = LedgerHarness(clock: t0)
        let ledger = TokenLedger(storage: harness.storage, environment: harness.environment, limits: TokenLedger.Limits())
        let reader = TestLogReader(files: [logA])
        harness.files.setFile(logA, text([line(0, input: 1)]), modified: t0)
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 1)

        harness.clock.now = t0.addingTimeInterval(-30)
        harness.files.setFile(logA, text([line(0, input: 1), line(60, input: 2)]), modified: t0.addingTimeInterval(60))
        _ = await ledger.count(for: account, reader: reader, intervals: everything)
        #expect(harness.storage.ledgerSaves == 2)
    }
}
