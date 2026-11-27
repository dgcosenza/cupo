import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The token report as text and as JSON: the figures of each interval, how each count ended, and the number formats.
@Suite struct ProbeTokenFormatterTests {
    /// A complete count of Claude Code: a first interval with millions of tokens, a second with five, and a third with none.
    private let complete = ProbeTokenEntry(
        kind: .claudeCode, name: "Claude Code", status: .complete, logFiles: 2, calls: 1, seconds: 0.5,
        tallies: [
            TokenTally(input: 1_250_000, output: 1200, cacheRead: 0, cacheWrite: 300),
            TokenTally(input: 5, output: 0, cacheRead: 0, cacheWrite: 0),
            TokenTally.zero,
        ]
    )

    /// The lines of a report, without the empty line that ends it.
    private func lines(_ text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" {
            lines.removeLast()
        }
        return lines
    }

    // MARK: Text

    @Test func noEntriesPrintNothing() {
        #expect(ProbeTokenFormatter.text([]) == "")
    }

    @Test func aCompleteCountShowsEveryIntervalWithExactAndFormattedFigures() {
        #expect(lines(ProbeTokenFormatter.text([complete])) == [
            "Claude Code (claudeCode)",
            "  Log files considered: 2",
            "  Calls: 1, time: 0.50 s",
            "  Last 5 hours",
            "    Input: 1250000 (1.25M)",
            "    Output: 1200 (1.2k)",
            "    Cache read: 0 (0)",
            "    Cache write: 300 (300)",
            "    Total: 1251500 (1.25M)",
            "  Last 24 hours",
            "    Input: 5 (5)",
            "    Output: 0 (0)",
            "    Cache read: 0 (0)",
            "    Cache write: 0 (0)",
            "    Total: 5 (5)",
            "  Last 7 days",
            "    Input: 0 (0)",
            "    Output: 0 (0)",
            "    Cache read: 0 (0)",
            "    Cache write: 0 (0)",
            "    Total: 0 (0)",
        ])
    }

    @Test func aCountWithNoReadableLogsSaysSoAndShowsNoFigures() {
        let entry = ProbeTokenEntry(kind: .codex, name: "Codex", status: .noReadableLogs, logFiles: 0, calls: 1,
                                    seconds: 0, tallies: [])
        #expect(lines(ProbeTokenFormatter.text([entry])) == [
            "Codex (codex)",
            "  Log files considered: 0",
            "  Calls: 1, time: 0.00 s",
            "  No readable log files.",
        ])
    }

    @Test func anIncompleteCountSaysItStoppedAndShowsNoPartialFigures() {
        let entry = ProbeTokenEntry(kind: .claudeCode, name: "Claude Code", status: .incomplete, logFiles: 3, calls: 60,
                                    seconds: 42, tallies: [])
        #expect(lines(ProbeTokenFormatter.text([entry])) == [
            "Claude Code (claudeCode)",
            "  Log files considered: 3",
            "  Calls: 60, time: 42.00 s",
            "  The count did not finish: the logs still hold unread data after 60 calls. No figures are shown.",
        ])
    }

    @Test func blocksAreSeparatedByOneBlankLineAndTheReportEndsWithOneNewline() {
        let codex = ProbeTokenEntry(kind: .codex, name: "Codex", status: .noReadableLogs, logFiles: 0, calls: 1,
                                    seconds: 0, tallies: [])
        let text = ProbeTokenFormatter.text([complete, codex])
        let blocks = text.components(separatedBy: "\n\n")
        #expect(blocks.count == 2)
        #expect(blocks.first?.hasPrefix("Claude Code (claudeCode)") == true)
        #expect(blocks.last?.hasPrefix("Codex (codex)") == true)
        #expect(text.hasSuffix("\n"))
        #expect(!text.hasSuffix("\n\n"))
    }

    @Test func secondsHaveTwoDecimalsWithAPeriodAndNegativeOrNonFiniteValuesReadAsZero() {
        #expect(ProbeTokenFormatter.seconds(1.5) == "1.50")
        #expect(ProbeTokenFormatter.seconds(0.004) == "0.00")
        #expect(ProbeTokenFormatter.seconds(-2) == "0.00")
        #expect(ProbeTokenFormatter.seconds(.infinity) == "0.00")
        #expect(ProbeTokenFormatter.seconds(.nan) == "0.00")
    }

    // MARK: JSON

    @Test func jsonIsOneArrayWithTheCountOfEachIntervalByItsName() throws {
        let value = try JSONValue.parse(ProbeTokenFormatter.json([complete]))
        #expect(value.arrayValue?.count == 1)
        #expect(value[0]["kind"].stringValue == "claudeCode")
        #expect(value[0]["name"].stringValue == "Claude Code")
        #expect(value[0]["status"].stringValue == "complete")
        #expect(value[0]["logFiles"].intValue == 2)
        #expect(value[0]["calls"].intValue == 1)
        #expect(value[0]["seconds"].doubleValue == 0.5)
        #expect(value[0]["intervals"].arrayValue?.count == 3)
        #expect(value[0]["intervals"][0]["interval"].stringValue == "last5Hours")
        #expect(value[0]["intervals"][0]["input"].intValue == 1_250_000)
        #expect(value[0]["intervals"][0]["output"].intValue == 1200)
        #expect(value[0]["intervals"][0]["cacheRead"].intValue == 0)
        #expect(value[0]["intervals"][0]["cacheWrite"].intValue == 300)
        #expect(value[0]["intervals"][0]["total"].intValue == 1_251_500)
        #expect(value[0]["intervals"][1]["interval"].stringValue == "last24Hours")
        #expect(value[0]["intervals"][2]["interval"].stringValue == "last7Days")
    }

    @Test func aCountThatDidNotCompleteHasNoIntervalsButTheSameKeys() throws {
        let incomplete = ProbeTokenEntry(kind: .claudeCode, name: "Claude Code", status: .incomplete, logFiles: 3, calls: 60,
                                         seconds: 42, tallies: [])
        let value = try JSONValue.parse(ProbeTokenFormatter.json([complete, incomplete]))
        #expect(value[1]["status"].stringValue == "incomplete")
        #expect(value[1]["intervals"].arrayValue?.isEmpty == true)
        #expect((value[0].objectValue ?? [:]).keys.sorted() == (value[1].objectValue ?? [:]).keys.sorted())
    }
}
