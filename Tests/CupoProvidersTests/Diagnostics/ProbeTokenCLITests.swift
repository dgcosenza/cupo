import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The `--tokens` command as a whole, run over fakes: which kinds are counted, the wrong command lines, the progress lines,
/// and what the report never shows.
@Suite struct ProbeTokenCLITests {
    private let now = ProbeTokenTestSupport.now

    /// Runs the command over `parts` with the live token readers and the probe's in-memory ledger, with progress lines to `sink`.
    private func execute(_ arguments: [String], _ parts: TestParts, sink: ProbeLineSink) async -> ProbeOutput {
        await ProbeCLI.execute(arguments: arguments, registry: ProviderRegistry([]), tokenLogs: LiveProviders.tokenLogs(),
                               environment: parts.environment, progress: { sink.append($0) },
                               makeCounter: ProbeCLI.inMemoryLedger)
    }

    /// One Claude Code line and one Codex line, both an hour old, so that both agents have tokens to count.
    private func writeLogs(_ parts: TestParts) {
        ProbeTokenTestSupport.writeClaudeLog(parts.files, "-Users-tester-app/session.jsonl", lines: [
            ProbeTokenTestSupport.claudeLine(messageID: "msg_TEST-CLI", timestamp: "2026-10-11T14:53:20Z",
                                             input: 1000, output: 100, cacheWrite: 0, cacheRead: 0),
        ], modified: now)
        ProbeTokenTestSupport.writeCodexLog(parts.files, lines: [
            CodexTokenLogTestSupport.tokenCountLine(timestamp: "2026-10-11T14:53:20Z"),
        ], modified: now)
    }

    // MARK: Which kinds are counted

    @Test func withNoKindsEveryKindWithTokenLogsIsCountedInCatalogOrderAndProgressGoesToTheSink() async {
        let parts = TestEnvironment.make()
        writeLogs(parts)
        let sink = ProbeLineSink()
        let output = await execute(["--tokens"], parts, sink: sink)
        let text = output.standardOutput
        #expect(output.exitCode == 0)
        #expect(output.standardError.isEmpty)
        #expect(!text.contains("Gemini"))
        guard let claude = text.range(of: "Claude Code (claudeCode)"), let codex = text.range(of: "Codex (codex)") else {
            Issue.record("Both agents with token logs are listed.")
            return
        }
        #expect(claude.lowerBound < codex.lowerBound)
        #expect(sink.lines == ["Claude Code: call 1 is complete.", "Codex: call 1 is complete."])
        #expect(!text.contains("is complete."))
        #expect(!text.contains("call 1"))
    }

    @Test func aKindNamedAfterTokensCountsOnlyThatKind() async {
        let parts = TestEnvironment.make()
        writeLogs(parts)
        let output = await execute(["--tokens", "codex"], parts, sink: ProbeLineSink())
        #expect(output.standardOutput.contains("Codex (codex)"))
        #expect(!output.standardOutput.contains("Claude Code"))
    }

    @Test func theJSONSwitchPrintsOneArrayOfCounts() async throws {
        let parts = TestEnvironment.make()
        writeLogs(parts)
        let output = await execute(["--tokens", "--json"], parts, sink: ProbeLineSink())
        let value = try JSONValue.parse(output.standardOutput)
        #expect(output.exitCode == 0)
        #expect(value.arrayValue?.count == 2)
        #expect(value[0]["kind"].stringValue == "claudeCode")
        #expect(value[0]["intervals"][0]["input"].intValue == 1000)
        #expect(value[0]["intervals"][0]["output"].intValue == 100)
        #expect(value[1]["kind"].stringValue == "codex")
    }

    // MARK: Wrong command lines

    @Test func showAccountIsRefusedWithTokensAndNothingIsCounted() async {
        let parts = TestEnvironment.make()
        writeLogs(parts)
        let sink = ProbeLineSink()
        let output = await execute(["--tokens", "--show-account"], parts, sink: sink)
        #expect(output.exitCode == 2)
        #expect(output.standardOutput.isEmpty)
        #expect(output.standardError.hasPrefix("cupo-probe: --show-account does not apply to --tokens.\n\n"))
        #expect(sink.lines.isEmpty)
    }

    @Test func aKindWithoutTokenLogsIsRefusedAndNothingIsCounted() async {
        let parts = TestEnvironment.make()
        writeLogs(parts)
        let sink = ProbeLineSink()
        let output = await execute(["--tokens", "geminiApp"], parts, sink: sink)
        #expect(output.exitCode == 2)
        #expect(output.standardOutput.isEmpty)
        #expect(output.standardError.contains("cupo-probe: Cupo reads no token logs for \"geminiApp\".\n"))
        #expect(sink.lines.isEmpty)
    }

    // MARK: Logs that are missing, and what the report never shows

    @Test func withNoLogsEveryKindSaysSoAndTheCommandStillSucceeds() async {
        let parts = TestEnvironment.make()
        let sink = ProbeLineSink()
        let output = await execute(["--tokens"], parts, sink: sink)
        #expect(output.exitCode == 0)
        #expect(output.standardOutput.components(separatedBy: "No readable log files.").count == 3)
        #expect(sink.lines == [
            "Claude Code: call 1 found no readable log files.",
            "Codex: call 1 found no readable log files.",
        ])
    }

    @Test func theReportAndItsProgressNameNoPathNoSessionAndNoLogText() async {
        let parts = TestEnvironment.make()
        writeLogs(parts)
        let sink = ProbeLineSink()
        let output = await execute(["--tokens"], parts, sink: sink)
        let printed = [output.standardOutput, output.standardError] + sink.lines
        // The logs carry a home path, a session identifier, a message identifier and a sentence of conversation text.
        let forbidden = ["/Users", ".jsonl", "TEST-", "msg_", "Example reply", "rollout-", "sessionId"]
        for text in printed {
            for fragment in forbidden {
                #expect(!text.contains(fragment), "The output must not contain \(fragment).")
            }
        }
    }
}
