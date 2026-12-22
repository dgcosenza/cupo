import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The command as a whole, run over fakes: exit codes, which providers run, the default selection and the output switches.
@Suite struct ProbeCLITests {
    /// A registry with a scripted Codex, a scripted Grok Bot, and scripted Gemini and custom agents, all recording into `log`.
    private func registry(_ log: ProbeCallLog) -> ProviderRegistry {
        ProviderRegistry([
            ProbeScriptedProvider(kind: .codex, detection: .found("Signed in with ChatGPT."),
                                  script: .reading(ProbeTestSupport.codexReading()), log: log),
            ProbeScriptedProvider(kind: .grokBot, detection: .notFound("Grok Bot has not stored any data on this Mac."),
                                  script: .failure(.notInstalled("Grok Bot has not stored any data on this Mac.")), log: log),
            ProbeScriptedProvider(kind: .geminiApp, detection: .notFound("The Gemini app was not found on this Mac."),
                                  script: .failure(.unavailable("Add at least one window to this agent.")), log: log),
            ProbeScriptedProvider(kind: .manual, detection: .notFound("Custom agents are added by hand."),
                                  script: .failure(.unavailable("Add at least one window to this agent.")), log: log),
        ])
    }

    @Test func aWrongKindExitsWithTwoAndChecksNothing() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["codex", "nope"], registry: registry(log), environment: parts.environment)

        #expect(output.exitCode == 2)
        #expect(output.standardOutput.isEmpty)
        #expect(output.standardError.hasPrefix("cupo-probe: Unknown provider kind \"nope\".\n\n"))
        #expect(output.standardError.contains(ProbeArguments.usage))
        #expect(log.recordedCalls.isEmpty)
    }

    @Test func helpPrintsTheUsageAndExitsWithZeroWithoutChecking() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["-h"], registry: registry(log), environment: parts.environment)

        #expect(output.exitCode == 0)
        #expect(output.standardOutput == ProbeArguments.usage + "\n")
        #expect(output.standardError.isEmpty)
        #expect(log.recordedCalls.isEmpty)
    }

    @Test func withNoKindsEveryProviderExceptTheHandMaintainedOnesIsChecked() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: [], registry: registry(log), environment: parts.environment)

        #expect(output.exitCode == 0)
        #expect(output.standardError.isEmpty)
        #expect(log.recordedCalls == [
            "detect codex", "fetch codex", "detect geminiApp", "fetch geminiApp", "detect grokBot", "fetch grokBot",
        ])
        #expect(output.standardOutput.contains("Codex (codex)"))
        #expect(output.standardOutput.contains("Grok Bot (grokBot)"))
        #expect(output.standardOutput.contains("Gemini (geminiApp)"))
        #expect(!output.standardOutput.contains("(manual)"))
    }

    @Test func aNamedKindIsCheckedEvenWhenTheDefaultRunAlsoIncludesIt() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["geminiApp"], registry: registry(log), environment: parts.environment)

        #expect(output.exitCode == 0)
        #expect(log.recordedCalls == ["detect geminiApp", "fetch geminiApp"])
        #expect(output.standardOutput.contains("Gemini (geminiApp)"))
    }

    @Test func theUsageTextNamesTheHandMaintainedKindsInCatalogOrder() {
        #expect(ProbeArguments.usage.contains("every provider except the hand-maintained ones (manual) is checked."))
    }

    @Test func anExplicitManualKindIsCheckedWithItsDefaultAccount() async {
        let parts = TestEnvironment.make()
        let registry = ProviderRegistry([ManualProvider()])

        let output = await ProbeCLI.execute(arguments: ["manual"], registry: registry, environment: parts.environment)

        // The default windows have never been entered, so each one reads as missing and carries its note. Their schedules are
        // placeholders until the user sets a reset, so neither window has a reset time to print (E4.7).
        let lines = output.standardOutput.components(separatedBy: "\n")
        #expect(output.exitCode == 0)
        #expect(lines.contains("Custom Agent (manual)"))
        #expect(lines.contains("  Detected: no. Custom agents are added by hand."))
        #expect(lines.contains("    5-hour window | reading missing | reset unknown | Not entered yet"))
        #expect(lines.contains("    Weekly | reading missing | reset unknown | Not entered yet"))
    }

    @Test func aProviderFailureIsReportedAndDoesNotChangeTheExitCode() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["grokBot"], registry: registry(log), environment: parts.environment)

        #expect(output.exitCode == 0)
        #expect(output.standardOutput.contains("  Error: notInstalled"))
        #expect(output.standardOutput.contains("  Message: Grok Bot has not stored any data on this Mac."))
    }

    @Test func showAccountFlowsThroughTheCommand() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let hidden = await ProbeCLI.execute(arguments: ["codex"], registry: registry(log), environment: parts.environment)
        let shown = await ProbeCLI.execute(arguments: ["--show-account", "codex"], registry: registry(log), environment: parts.environment)

        #expect(!hidden.standardOutput.contains("person@example.com"))
        #expect(shown.standardOutput.contains("  Account: person@example.com"))
    }

    @Test func jsonSwitchPrintsOneArrayInsteadOfTheTextReport() async throws {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["--json", "codex"], registry: registry(log), environment: parts.environment)
        let value = try JSONValue.parse(output.standardOutput)

        #expect(output.exitCode == 0)
        #expect(value.arrayValue?.count == 1)
        #expect(value[0]["kind"].stringValue == "codex")
        #expect(value[0]["plan"].stringValue == "Plus")
        #expect(!output.standardOutput.contains("Codex (codex)"))
    }

    @Test func noRegisteredProvidersPrintNothingAndExitWithZero() async {
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: [], registry: ProviderRegistry([]), environment: parts.environment)

        #expect(output.exitCode == 0)
        #expect(output.standardOutput.isEmpty)
        #expect(output.standardError.isEmpty)
    }

    @Test func theDefaultProbeChecksGitHubCopilotAndSkipsTheHandMaintainedKinds() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()
        let registry = ProviderRegistry([
            ProbeScriptedProvider(kind: .gitHubCopilot,
                                  detection: .found("The GitHub CLI is installed. Cupo asks it for your sign-in when it reads Copilot."),
                                  script: .reading(ProbeTestSupport.emptyReading()), log: log),
            ProbeScriptedProvider(kind: .manual, detection: .notFound("Custom agents are added by hand."),
                                  script: .failure(.unavailable("Add at least one window to this agent.")), log: log),
        ])

        let output = await ProbeCLI.execute(arguments: [], registry: registry, environment: parts.environment)

        #expect(output.exitCode == 0)
        #expect(log.recordedCalls == ["detect gitHubCopilot", "fetch gitHubCopilot"])
        #expect(output.standardOutput.contains("GitHub Copilot (gitHubCopilot)"))
    }
}
