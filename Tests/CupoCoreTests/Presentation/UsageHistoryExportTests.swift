import Foundation
import Testing
@testable import CupoCore

@Suite("Usage history export")
struct UsageHistoryExportTests {
    private let start = Date(timeIntervalSince1970: 1_791_734_000)

    private func account(_ name: String, id: UUID, provider: ProviderKind = .codex) -> AgentAccount {
        AgentAccount(id: id, name: name, provider: provider, createdAt: start)
    }

    @Test func rowsFollowTheAgentsThenTimeThenWindow() {
        let first = UUID()
        let second = UUID()
        let accounts = [account("Codex", id: first), account("Claude", id: second, provider: .claudeCode)]
        let points: [UUID: [HistoryPoint]] = [
            first: [
                HistoryPoint(windowID: "weekly", timestamp: start.addingTimeInterval(60), usedFraction: 0.2),
                HistoryPoint(windowID: "five_hour", timestamp: start.addingTimeInterval(60), usedFraction: 0.1),
                HistoryPoint(windowID: "five_hour", timestamp: start, usedFraction: 0.05),
            ],
            second: [HistoryPoint(windowID: "weekly", timestamp: start, usedFraction: 0.4)],
        ]
        let rows = UsageHistoryExport.rows(accounts: accounts, points: points,
                                           windowTitles: [first: ["five_hour": "5-hour window"]])
        #expect(rows.map(\.windowID) == ["five_hour", "five_hour", "weekly", "weekly"])
        #expect(rows.map(\.accountName) == ["Codex", "Codex", "Codex", "Claude"])
        #expect(rows[0].windowTitle == "5-hour window")
        #expect(rows[2].windowTitle == "weekly")
    }

    @Test func theCsvHasAHeaderAndOneLinePerSample() {
        let id = UUID()
        let accounts = [account("Codex", id: id)]
        let points = [id: [HistoryPoint(windowID: "five_hour", timestamp: start, usedFraction: 0.256,
                                        resetsAt: start.addingTimeInterval(3600))]]
        let csv = UsageHistoryExport.csv(accounts: accounts, points: points,
                                         windowTitles: [id: ["five_hour": "5-hour window"]])
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 3)
        #expect(lines[0] == Substring(UsageHistoryExport.header))
        #expect(lines[1] == "Codex,codex,5-hour window,five_hour,25.60,2026-10-11T15:53:20Z,2026-10-11T16:53:20Z")
        #expect(lines[2].isEmpty)
    }

    @Test func anEmptyHistoryIsStillAHeader() {
        #expect(UsageHistoryExport.csv(accounts: [], points: [:]) == UsageHistoryExport.header + "\n")
    }

    @Test func aFieldWithACommaAQuoteOrALineBreakIsQuoted() {
        #expect(UsageHistoryExport.escape("plain") == "plain")
        #expect(UsageHistoryExport.escape("a,b") == "\"a,b\"")
        #expect(UsageHistoryExport.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(UsageHistoryExport.escape("two\nlines") == "\"two\nlines\"")
    }

    @Test func aFieldThatCouldStartAFormulaIsPrefixedWithAnApostrophe() {
        #expect(UsageHistoryExport.escape("=SUM(A1:A2)") == "'=SUM(A1:A2)")
        #expect(UsageHistoryExport.escape("+1") == "'+1")
        #expect(UsageHistoryExport.escape("-cmd") == "'-cmd")
        #expect(UsageHistoryExport.escape("@handle") == "'@handle")
        #expect(UsageHistoryExport.escape("plain") == "plain")
        // The apostrophe comes before quoting, so a formula’s comma is still quoted.
        #expect(UsageHistoryExport.escape("=a,b") == "\"'=a,b\"")
    }

    @Test func thePercentageUsesADotWhateverTheSystemLocale() {
        #expect(UsageHistoryExport.percent(0.5) == "50.00")
        #expect(UsageHistoryExport.percent(1) == "100.00")
        #expect(UsageHistoryExport.percent(0.125) == "12.50")
    }

    @Test func aCommaInAnAgentNameIsEscapedInTheDocument() {
        let id = UUID()
        let csv = UsageHistoryExport.csv(
            accounts: [account("Codex, work", id: id)],
            points: [id: [HistoryPoint(windowID: "five_hour", timestamp: start, usedFraction: 0.5)]]
        )
        #expect(csv.contains("\"Codex, work\",codex,"))
    }
}
