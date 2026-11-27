import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

@Suite struct TokenLedgerTests {
    /// 2026-10-11T15:53:20Z: twenty seconds past a minute. The tests that depend on minute boundaries use `minuteStart`.
    private let t0 = Date(timeIntervalSince1970: 1_791_734_000)

    /// The start of the minute that holds `t0`.
    private var minuteStart: Date {
        Date(timeIntervalSince1970: (t0.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }
    private let account = AgentAccount(name: "Claude Code", provider: .claudeCode)
    private let logA = URL(fileURLWithPath: "/Users/tester/.claude/projects/a/session.jsonl")
    private let logB = URL(fileURLWithPath: "/Users/tester/.claude/projects/b/session.jsonl")

    /// A line with a timestamp `seconds` after `t0`, and the given usage.
    private func line(_ seconds: Double, input: Int = 0, output: Int = 0, id: String? = nil) -> String {
        var text = "t=\(Int(t0.timeIntervalSince1970 + seconds)) in=\(input) out=\(output)"
        if let id {
            text += " id=\(id)"
        }
        return text
    }

    /// The file contents of `lines`, each followed by a line break.
    private func text(_ lines: [String]) -> String {
        lines.map { $0 + "\n" }.joined()
    }

    private func ledger(_ harness: LedgerHarness, limits: TokenLedger.Limits = TokenLedger.Limits()) -> TokenLedger {
        TokenLedger(storage: harness.storage, environment: harness.environment, limits: limits)
    }

    @Test func aCountIsTheTokensOfTheSamplesInTheInterval() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 100, output: 50), line(70, input: 10), line(200, input: 5, output: 5)]),
                              modified: t0.addingTimeInterval(200))
        let reader = TestLogReader(files: [logA])
        let tallies = await ledger(harness).tallies(for: account, reader: reader,
                                                     intervals: [DateInterval(start: t0, duration: 120)])
        #expect(tallies?.map(\.total) == [160])
        #expect(tallies?.first?.input == 110)
        #expect(tallies?.first?.output == 50)
    }

    @Test func theBytesOfALogAreReadOnceAcrossCalls() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let first = [line(10, input: 1), line(20, input: 2), line(30, input: 3)]
        harness.files.setFile(logA, text(first), modified: t0)
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        let counter = ledger(harness)

        let firstTally = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(firstTally?.map(\.total) == [6])
        #expect(harness.counting.bytesRead == text(first).utf8.count)

        let secondTally = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(secondTally?.map(\.total) == [6])
        #expect(harness.counting.bytesRead == text(first).utf8.count)

        let added = line(40, input: 4) + "\n"
        harness.files.setFile(logA, text(first) + added, modified: t0.addingTimeInterval(40))
        let thirdTally = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(thirdTally?.map(\.total) == [10])
        #expect(harness.counting.bytesRead == text(first).utf8.count + added.utf8.count)
    }

    @Test func aPartialLastLineWaitsForTheNextCallAndIsCountedOnce() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let complete = line(10, input: 7) + "\n"
        let unfinished = line(20, input: 9)
        harness.files.setFile(logA, data: Data((complete + unfinished).utf8), modified: t0)
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        let counter = ledger(harness)

        let partial = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(partial?.map(\.total) == [7])

        harness.files.setFile(logA, data: Data((complete + unfinished + " out=1\n").utf8), modified: t0.addingTimeInterval(20))
        let finished = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(finished?.map(\.total) == [17])
    }

    @Test func aSampleWhoseIdentifierIsAlreadyCountedIsSkipped() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 5, id: "msg-1"), line(11, input: 5, id: "msg-1"),
                                          line(12, input: 3, id: "msg-2")]), modified: t0)
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        let counter = ledger(harness)

        let tally = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(tally?.map(\.total) == [8])

        harness.files.setFile(logA, text([line(10, input: 5, id: "msg-1"), line(11, input: 5, id: "msg-1"),
                                          line(12, input: 3, id: "msg-2"), line(13, input: 4, id: "msg-1")]),
                              modified: t0.addingTimeInterval(13))
        let again = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(again?.map(\.total) == [8])
    }

    @Test func aReplacedFileIsReadAgainFromTheStart() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 100), line(20, input: 100)]), modified: t0.addingTimeInterval(20))
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        let counter = ledger(harness)
        let before = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(before?.map(\.total) == [200])

        // A smaller file has replaced the log: none of its old samples can be trusted.
        harness.files.setFile(logA, text([line(30, input: 1)]), modified: t0.addingTimeInterval(30))
        let shrunk = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(shrunk?.map(\.total) == [1])
    }

    @Test func aFileOlderThanWhenItWasLastReadIsReadAgain() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 100)]), modified: t0.addingTimeInterval(50))
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        let counter = ledger(harness)
        _ = await counter.tallies(for: account, reader: reader, intervals: interval)

        // The same size, but an older modification date: the file was replaced by an older copy.
        harness.files.setFile(logA, text([line(10, input: 999)]), modified: t0.addingTimeInterval(5))
        let replaced = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(replaced?.map(\.total) == [999])
    }

    @Test func aLogTruncatedAndRegrownToTheSameSizeIsReadAgain() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 1)]), modified: t0)
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        let counter = ledger(harness)
        _ = await counter.tallies(for: account, reader: reader, intervals: interval)

        // The same length and a newer modification date: the log was replaced, not appended to.
        harness.files.setFile(logA, text([line(10, input: 9)]), modified: t0.addingTimeInterval(40))
        let replaced = await counter.tallies(for: account, reader: reader, intervals: interval)

        #expect(replaced?.map(\.total) == [9])
    }

    @Test func aBacklogBeyondTheReadBudgetIsFinishedByLaterCalls() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let lines = (0..<10).map { line(Double($0 * 5), input: $0 + 1) }
        harness.files.setFile(logA, text(lines), modified: t0)
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        var limits = TokenLedger.Limits()
        limits.readBudget = 60
        limits.chunkSize = 25
        let counter = ledger(harness, limits: limits)

        var calls = 0
        var result: [TokenTally]?
        while result == nil, calls < 50 {
            calls += 1
            result = await counter.tallies(for: account, reader: reader, intervals: interval)
        }

        #expect(calls > 1)
        #expect(result?.map(\.total) == [55])
    }

    @Test func aLineLongerThanTheLimitIsSkippedAndTheNextLinesAreCounted() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let padding = String(repeating: "x", count: 300)
        let long = line(10, input: 1000) + " prompt=" + padding
        harness.files.setFile(logA, text([long, line(20, input: 3)]), modified: t0)
        let reader = TestLogReader(files: [logA])
        var limits = TokenLedger.Limits()
        limits.maximumLineBytes = 64
        limits.chunkSize = 50
        let counter = ledger(harness, limits: limits)

        let tally = await counter.tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])
        #expect(tally?.map(\.total) == [3])
    }

    @Test func aMinuteBelongsToAnIntervalFromItsRoundedStartToItsEnd() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(600))
        let base = minuteStart
        let stamp = { (seconds: Double) in Int(base.timeIntervalSince1970 + seconds) }
        harness.files.setFile(logA, text(["t=\(stamp(-5)) in=1", "t=\(stamp(5)) in=2", "t=\(stamp(119)) in=4",
                                          "t=\(stamp(120)) in=8"]),
                              modified: base.addingTimeInterval(120))
        let reader = TestLogReader(files: [logA])
        // The start is 30 seconds into a minute, so that minute still counts; the end is exactly a minute boundary.
        // The minute before the start, and the minute that begins at the end, do not.
        let interval = DateInterval(start: base.addingTimeInterval(30), end: base.addingTimeInterval(120))
        let tally = await ledger(harness).tallies(for: account, reader: reader, intervals: [interval])
        #expect(tally?.map(\.total) == [6])
    }

    @Test func severalFilesOfOneAccountAreSummed() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 10)]), modified: t0)
        harness.files.setFile(logB, text([line(20, input: 20)]), modified: t0)
        let reader = TestLogReader(files: [logA, logB])
        let tally = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])
        #expect(tally?.map(\.total) == [30])
    }

    @Test func eachIntervalGetsItsOwnTallyInTheOrderGiven() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(600))
        harness.files.setFile(logA, text([line(10, input: 1), line(100, input: 10), line(400, input: 100)]),
                              modified: t0.addingTimeInterval(400))
        let reader = TestLogReader(files: [logA])
        let intervals = [
            DateInterval(start: t0.addingTimeInterval(300), duration: 300),
            DateInterval(start: t0, duration: 120),
        ]
        let tallies = await ledger(harness).tallies(for: account, reader: reader, intervals: intervals)
        // The first interval holds only the 400-second sample; the second holds the 10-second and 100-second samples.
        #expect(tallies?.map(\.total) == [100, 11])
    }

    @Test func nothingToReadGivesNil() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let reader = TestLogReader(files: [])
        let tally = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])
        #expect(tally == nil)
    }

    @Test func aLogThatWasLastModifiedBeforeTheIntervalIsNotListed() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(9_000))
        harness.files.setFile(logA, text([line(10, input: 99)]), modified: t0.addingTimeInterval(10))
        let reader = TestLogReader(files: [logA])
        // The only log was last written before the interval began, so nothing of it can be counted.
        let tally = await ledger(harness).tallies(for: account, reader: reader,
                                                  intervals: [DateInterval(start: t0.addingTimeInterval(3_600), duration: 3_600)])
        #expect(tally == nil)
    }

    @Test func theLedgerIsSavedOnlyWhenItChanged() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 1)]), modified: t0)
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        let counter = ledger(harness)

        _ = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(harness.storage.ledgerSaves == 1)
        _ = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(harness.storage.ledgerSaves == 1)

        harness.files.setFile(logA, text([line(10, input: 1), line(20, input: 1)]), modified: t0.addingTimeInterval(20))
        _ = await counter.tallies(for: account, reader: reader, intervals: interval)
        // The change waits: the ledger is saved at most once per ten minutes while it changes (E4.2).
        #expect(harness.storage.ledgerSaves == 1)
        harness.clock.now = t0.addingTimeInterval(300 + 600)
        _ = await counter.tallies(for: account, reader: reader, intervals: interval)
        #expect(harness.storage.ledgerSaves == 2)
    }

    @Test func aSavedLedgerLetsAFreshLedgerCountWithoutReadingTheLogsAgain() async throws {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 4), line(20, input: 6)]), modified: t0)
        let reader = TestLogReader(files: [logA])
        let interval = [DateInterval(start: t0, duration: 300)]
        _ = await ledger(harness).tallies(for: account, reader: reader, intervals: interval)
        let readBefore = harness.counting.bytesRead

        let restarted = await ledger(harness).tallies(for: account, reader: reader, intervals: interval)

        #expect(restarted?.map(\.total) == [10])
        #expect(harness.counting.bytesRead == readBefore)
    }

    @Test func retentionDropsOldMinutesAndLogsNotListedForThirtyFiveDaysWhenSaved() async throws {
        let day: TimeInterval = 86_400
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(-40 * day, input: 1), line(10, input: 2)]), modified: t0)
        harness.files.setFile(logB, text([line(10, input: 50)]), modified: t0)
        let reader = TestLogReader(files: [logA, logB])
        let counter = ledger(harness)
        _ = await counter.tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])

        // Thirty-six days later only log A has been written; log B has not been listed for thirty-six days.
        harness.clock.advance(by: 36 * day)
        harness.files.setFile(logA, text([line(-40 * day, input: 1), line(10, input: 2), line(36 * day, input: 3)]),
                              modified: t0.addingTimeInterval(36 * day))
        let laterReader = TestLogReader(files: [logA])
        _ = await counter.tallies(for: account, reader: laterReader,
                                  intervals: [DateInterval(start: t0.addingTimeInterval(36 * day - 300), duration: 300)])

        let saved = try harness.storage.loadTokenLedger()
        let data = try #require(saved)
        let document = try #require(TokenLedgerDocument.decode(data))
        #expect(document.files[logB.path] == nil)
        let oldest = (t0.addingTimeInterval(36 * day - 35 * day).timeIntervalSince1970 / 60).rounded(.down)
        for file in document.files.values {
            #expect(file.buckets.keys.allSatisfy { Double($0) >= oldest })
        }
    }

    @Test func theCountOfAMinuteOlderThanTheRetentionIsNotKeptAfterTheNextSave() async throws {
        let day: TimeInterval = 86_400
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(-40 * day, input: 9)]), modified: t0.addingTimeInterval(300))
        let reader = TestLogReader(files: [logA])
        _ = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])

        let saved = try harness.storage.loadTokenLedger()
        let data = try #require(saved)
        let document = try #require(TokenLedgerDocument.decode(data))
        #expect(document.files[logA.path]?.buckets.isEmpty == true)
    }

    @Test func theSavedLedgerHoldsNoLineContent() async throws {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let secret = "PROMPT-TEXT-THAT-MUST-NOT-BE-SAVED"
        harness.files.setFile(logA, text(["t=\(Int(t0.timeIntervalSince1970) + 10) in=5 prompt=\(secret)"]), modified: t0)
        let reader = TestLogReader(files: [logA])
        _ = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])

        let stored = try harness.storage.loadTokenLedger()
        let data = try #require(stored)
        let saveText = String(decoding: data, as: UTF8.self)
        #expect(!saveText.contains(secret))
        #expect(!saveText.contains("prompt"))
    }

    @Test func aCorruptSavedLedgerIsDiscardedAndCountedAgain() async throws {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        try harness.storage.saveTokenLedger(Data("this is not a ledger".utf8))
        harness.files.setFile(logA, text([line(10, input: 12)]), modified: t0)
        let reader = TestLogReader(files: [logA])

        let tally = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])

        #expect(tally?.map(\.total) == [12])
    }

    @Test func aLedgerOfAnotherVersionIsDiscardedAndCountedAgain() async throws {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        try harness.storage.saveTokenLedger(Data(#"{"version": 3, "files": {}}"#.utf8))
        harness.files.setFile(logA, text([line(10, input: 7)]), modified: t0)
        let reader = TestLogReader(files: [logA])

        let tally = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])

        #expect(tally?.map(\.total) == [7])
    }

    @Test func aLedgerThatCannotBeReadIsNeverWrittenOver() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.storage.refuseLoadingLedger()
        harness.files.setFile(logA, text([line(10, input: 3)]), modified: t0)
        let reader = TestLogReader(files: [logA])
        let counter = ledger(harness)

        let tally = await counter.tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])

        #expect(tally?.map(\.total) == [3])
        #expect(harness.storage.ledgerSaves == 0)
    }

    @Test func anUnreadableLedgerIsStillPrunedInMemory() async {
        // A ledger that cannot be written must not grow without bound: retention also applies to the copy in memory.
        let day: TimeInterval = 86_400
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.storage.refuseLoadingLedger()
        harness.files.setFile(logA, text([line(-40 * day, input: 9), line(10, input: 3)]), modified: t0)
        let reader = TestLogReader(files: [logA])

        let tally = await ledger(harness).tallies(
            for: account, reader: reader,
            intervals: [DateInterval(start: t0.addingTimeInterval(-41 * day), duration: 42 * day)])

        #expect(tally?.map(\.total) == [3])
        #expect(harness.storage.ledgerSaves == 0)
    }

    @Test func aLineWithoutATimestampCarriesNoSample() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text(["in=50 out=50", "t=\(Int(t0.timeIntervalSince1970) + 10) in=2"]), modified: t0)
        let reader = TestLogReader(files: [logA])
        let tally = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])
        #expect(tally?.map(\.total) == [2])
    }

    @Test func anAbsurdCountInALogIsCappedInsteadOfOverflowing() async throws {
        // A corrupt line must not make the ledger's sums overflow, because an overflow stops the whole app.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let huge = Int.max
        harness.files.setFile(logA, text([line(10, input: huge, output: huge), line(20, input: huge)]), modified: t0)
        let reader = TestLogReader(files: [logA])
        let tallies = await ledger(harness).tallies(for: account, reader: reader, intervals: [DateInterval(start: t0, duration: 300)])
        let tally = try #require(tallies?.first)
        #expect(tally.input == TokenLedgerDocument.countCeiling)
        #expect(tally.output == TokenLedgerDocument.countCeiling)
        #expect(tally.total == 2 * TokenLedgerDocument.countCeiling)
    }

    @Test func anIdentifierThatLeftTheRecentLimitIsCountedAgain() async {
        // With two identifiers kept, "a" is forgotten once "b" and "c" arrive, so its second line counts again.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(0, input: 1, id: "a"), line(5, input: 2, id: "b"),
                                          line(10, input: 4, id: "c"), line(15, input: 8, id: "a")]), modified: t0)
        let reader = TestLogReader(files: [logA])
        var limits = TokenLedger.Limits()
        limits.recentIdentifierLimit = 2
        let tally = await ledger(harness, limits: limits).tallies(for: account, reader: reader,
                                                                  intervals: [DateInterval(start: t0, duration: 300)])
        #expect(tally?.map(\.total) == [1 + 2 + 4 + 8])
    }
}
