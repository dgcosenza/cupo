import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// Claude Code writes one line per content block of a message, and every line carries the message identifier. The first
/// line holds the usage as it stood when the message started, so the ledger counts the largest tally seen for each
/// identifier, in the minute of its first line (E3.1).
@Suite struct TokenLedgerRepeatedRequestTests {
    /// 2026-10-11T15:53:20Z: twenty seconds past a minute, as in `TokenLedgerTests`.
    private let t0 = Date(timeIntervalSince1970: 1_791_734_000)
    private let account = AgentAccount(name: "Claude Code", provider: .claudeCode)
    private let logA = URL(fileURLWithPath: "/Users/tester/.claude/projects/a/session.jsonl")

    /// The start of the minute that holds `t0`.
    private var minuteStart: Date {
        Date(timeIntervalSince1970: (t0.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    /// The whole minute that lies `offset` minutes after the minute of `t0`.
    private func minute(_ offset: Int) -> DateInterval {
        DateInterval(start: minuteStart.addingTimeInterval(Double(offset) * 60), duration: 60)
    }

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

    @Test func threeLinesOfOneRequestCountTheLargestOutputInTheMinuteOfTheFirstLine() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, output: 3, id: "msg-1"), line(70, output: 120, id: "msg-1"),
                                          line(130, output: 250, id: "msg-1")]),
                              modified: t0.addingTimeInterval(130))
        let tallies = await ledger(harness).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                     intervals: [minute(0), minute(1), minute(2)])
        // The later lines add only what they raise, and they land in the minute of the first line.
        #expect(tallies?.map(\.output) == [250, 0, 0])
    }

    @Test func aLaterLineWithSmallerCountsChangesNothing() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 5, output: 250, id: "msg-1"),
                                          line(20, input: 4, output: 120, id: "msg-1")]),
                              modified: t0.addingTimeInterval(20))
        let tallies = await ledger(harness).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                     intervals: [minute(0)])
        #expect(tallies?.first?.input == 5)
        #expect(tallies?.first?.output == 250)
    }

    @Test func aLaterLineThatRaisesOneCountRaisesOnlyThatCount() async {
        // The second line holds more input and less output, so the request counts its largest value of each.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, input: 5, output: 250, id: "msg-1"),
                                          line(20, input: 9, output: 120, id: "msg-1")]),
                              modified: t0.addingTimeInterval(20))
        let tallies = await ledger(harness).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                     intervals: [minute(0)])
        #expect(tallies?.first?.input == 9)
        #expect(tallies?.first?.output == 250)
        #expect(tallies?.first?.total == 259)
    }

    @Test func aRequestSplitBetweenTwoCallsCountsTheSameAsInOneCall() async {
        let lines = [line(10, output: 3, id: "msg-1"), line(70, output: 120, id: "msg-1"), line(130, output: 250, id: "msg-1")]
        let intervals = [minute(0), minute(1), minute(2)]

        let whole = LedgerHarness(clock: t0.addingTimeInterval(300))
        whole.files.setFile(logA, text(lines), modified: t0.addingTimeInterval(130))
        let oneCall = await ledger(whole).tallies(for: account, reader: TestLogReader(files: [logA]), intervals: intervals)

        // The first call ends after the second line; the second call reads the rest of the same message.
        let split = LedgerHarness(clock: t0.addingTimeInterval(300))
        let counter = ledger(split)
        split.files.setFile(logA, text(Array(lines.prefix(2))), modified: t0.addingTimeInterval(70))
        _ = await counter.tallies(for: account, reader: TestLogReader(files: [logA]), intervals: intervals)
        split.files.setFile(logA, text(lines), modified: t0.addingTimeInterval(130))
        let twoCalls = await counter.tallies(for: account, reader: TestLogReader(files: [logA]), intervals: intervals)

        #expect(oneCall?.map(\.output) == [250, 0, 0])
        #expect(twoCalls?.map(\.output) == oneCall?.map(\.output))
    }

    @Test func aRequestSplitBetweenTwoLedgersIsCountedOnceFromTheSavedDocument() async {
        // The first ledger is gone before the last line of the request is written, so its memory must be in the saved document.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let reader = TestLogReader(files: [logA])
        let intervals = [minute(0), minute(1), minute(2)]
        harness.files.setFile(logA, text([line(10, output: 3, id: "msg-1"), line(70, output: 120, id: "msg-1")]),
                              modified: t0.addingTimeInterval(70))
        _ = await ledger(harness).tallies(for: account, reader: reader, intervals: intervals)

        harness.files.setFile(logA, text([line(10, output: 3, id: "msg-1"), line(70, output: 120, id: "msg-1"),
                                          line(130, output: 250, id: "msg-1")]),
                              modified: t0.addingTimeInterval(130))
        let restarted = await ledger(harness).tallies(for: account, reader: reader, intervals: intervals)

        #expect(restarted?.map(\.output) == [250, 0, 0])
    }

    @Test func twoRequestsWrittenInterleavedAreCountedSeparately() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([
            line(10, output: 10, id: "a"),     // minute 0: request a starts
            line(70, output: 100, id: "b"),    // minute 1: request b starts
            line(130, output: 50, id: "a"),    // minute 2: a rises to 50, counted in minute 0
            line(190, output: 300, id: "b"),   // minute 3: b rises to 300, counted in minute 1
            line(200, output: 30, id: "a"),    // minute 3: a is smaller, so nothing changes
        ]), modified: t0.addingTimeInterval(200))
        let tallies = await ledger(harness).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                     intervals: [minute(0), minute(1), minute(2), minute(3)])
        #expect(tallies?.map(\.output) == [50, 300, 0, 0])
    }

    @Test func aRecentRequestIsStillRaisedWhenALaterLineArrives() async {
        // With two requests remembered, "c" is still remembered when its second line arrives and counts its larger output.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(0, output: 10, id: "a"), line(5, output: 5, id: "b"),
                                          line(10, output: 7, id: "c"), line(15, output: 30, id: "c")]),
                              modified: t0)
        var limits = TokenLedger.Limits()
        limits.recentIdentifierLimit = 2
        let tallies = await ledger(harness, limits: limits).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                                    intervals: [minute(0)])
        #expect(tallies?.map(\.output) == [10 + 5 + 30])
    }

    @Test func aRequestForgottenBeyondTheLimitIsCountedInFullWhenItAppearsAgain() async {
        // The memory holds two requests, so "a" is forgotten when "c" arrives. Its later line then counts in full: a known limit.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(0, output: 10, id: "a"), line(5, output: 5, id: "b"),
                                          line(10, output: 7, id: "c"), line(15, output: 30, id: "a")]),
                              modified: t0)
        var limits = TokenLedger.Limits()
        limits.recentIdentifierLimit = 2
        let tallies = await ledger(harness, limits: limits).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                                    intervals: [minute(0)])
        #expect(tallies?.map(\.output) == [10 + 5 + 7 + 30])
    }

    @Test func samplesWithoutAnIdentifierAreEachCounted() async {
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        harness.files.setFile(logA, text([line(10, output: 5), line(20, output: 5)]), modified: t0.addingTimeInterval(20))
        let tallies = await ledger(harness).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                     intervals: [minute(0)])
        #expect(tallies?.map(\.output) == [10])
    }

    @Test func aVersionOneLedgerOnDiskIsDiscardedAndTheLogsAreCountedAgain() async throws {
        // Version 1 counted only the first line of a repeated request. The saved bucket below is wrong on purpose and the
        // file is marked as fully read: a document that were trusted would report 999 tokens and read nothing.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let content = text([line(10, input: 7, id: "msg-1")])
        harness.files.setFile(logA, content, modified: t0)
        let size = content.utf8.count
        let minuteIndex = Int64(((t0.timeIntervalSince1970 + 10) / 60).rounded(.down))
        let saved = """
        {"version": 1, "files": {"\(logA.path)": {"offset": \(size), "size": \(size), \
        "modifiedAt": \(t0.timeIntervalSince1970), "listedAt": \(t0.timeIntervalSince1970), "skippingLine": false, \
        "recentIdentifiers": [], "buckets": [{"minute": \(minuteIndex), "tally": \
        {"input": 999, "output": 0, "cacheRead": 0, "cacheWrite": 0}}]}}}
        """
        try harness.storage.saveTokenLedger(Data(saved.utf8))
        #expect(TokenLedgerDocument.decode(Data(saved.utf8)) == nil)

        let tallies = await ledger(harness).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                     intervals: [minute(0)])
        #expect(tallies?.map(\.input) == [7])
    }

    @Test func aDocumentOfVersionOneIsDiscardedEvenWhenItsLayoutReads() async throws {
        // The same wrong bucket in the current layout: only the version can reject it.
        let harness = LedgerHarness(clock: t0.addingTimeInterval(300))
        let content = text([line(10, input: 7, id: "msg-1")])
        harness.files.setFile(logA, content, modified: t0)
        let size = content.utf8.count
        let minuteIndex = Int64(((t0.timeIntervalSince1970 + 10) / 60).rounded(.down))
        let saved = """
        {"version": 1, "files": {"\(logA.path)": {"offset": \(size), "size": \(size), \
        "modifiedAt": \(t0.timeIntervalSince1970), "listedAt": \(t0.timeIntervalSince1970), "skippingLine": false, \
        "recentRequests": [], "buckets": [{"minute": \(minuteIndex), "tally": \
        {"input": 999, "output": 0, "cacheRead": 0, "cacheWrite": 0}}]}}}
        """
        try harness.storage.saveTokenLedger(Data(saved.utf8))

        let tallies = await ledger(harness).tallies(for: account, reader: TestLogReader(files: [logA]),
                                                     intervals: [minute(0)])
        #expect(tallies?.map(\.input) == [7])
    }
}
