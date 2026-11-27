import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// `cupo-probe --scan`: which kinds it lists, that it asks each one only whether it is detected, the templates it finds, its two
/// output forms, and the command line around it. Everything runs over fakes.
@Suite struct ProbeScanTests {
    /// Every provider kind that discovery offers: all of them except `manual`, in catalog order.
    private let kinds = ProviderKind.allCases.filter { $0 != .manual }

    /// A registry in which every provider kind is a scripted provider that records its calls. The kinds in `found` are detected.
    private func registry(_ log: ProbeCallLog, found: Set<ProviderKind> = [.codex]) -> ProviderRegistry {
        let providers: [any UsageProvider] = ProviderKind.allCases.map { kind in
            ProbeScriptedProvider(
                kind: kind,
                detection: found.contains(kind) ? .found("Signed in with ChatGPT.") : .notFound("Not found on this Mac."),
                script: .reading(ProbeTestSupport.emptyReading()),
                log: log
            )
        }
        return ProviderRegistry(providers)
    }

    /// Fakes in which Cursor is installed and the `qwen` command is on the tool search path, so two templates are found.
    private func partsWithTwoTemplates() -> TestParts {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Applications/Cursor.app/Contents/Info.plist"), "")
        parts.processes.setTool("qwen", at: URL(fileURLWithPath: "/usr/local/bin/qwen"))
        return parts
    }

    @Test func theScanListsEveryKindExceptManualInCatalogOrder() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["--scan"], registry: registry(log), environment: parts.environment)

        #expect(output.exitCode == 0)
        #expect(output.standardError.isEmpty)
        let headings = output.standardOutput.components(separatedBy: "\n").filter { $0.hasSuffix(")") && !$0.hasPrefix(" ") }
        #expect(headings == kinds.map { "\(ProviderCatalog.descriptor(for: $0).displayName) (\($0.rawValue))" })
        #expect(!output.standardOutput.contains("(manual)"))
    }

    @Test func eachBlockGivesTheDetectionAndItsSentence() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["--scan"], registry: registry(log), environment: parts.environment)

        #expect(output.standardOutput.contains("Codex (codex)\n  Detected: yes. Signed in with ChatGPT.\n"))
        #expect(output.standardOutput.contains("Claude Code (claudeCode)\n  Detected: no. Not found on this Mac.\n"))
    }

    @Test func theTextReportHasTheTwoGroupsUnderTheirHeadings() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["--scan"], registry: registry(log), environment: parts.environment)

        #expect(output.standardOutput.hasPrefix("Read automatically\n\nClaude Code (claudeCode)\n"))
        #expect(output.standardOutput.hasSuffix("\nTracked by hand\n\nNo agent tracked by hand was found on this Mac.\n"))
    }

    @Test func theScanAsksEachKindWhetherItIsDetectedAndNeverForAReading() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        _ = await ProbeCLI.execute(arguments: ["--scan"], registry: registry(log), environment: parts.environment)

        #expect(log.recordedCalls == kinds.map { "detect \($0.rawValue)" })
        #expect(log.fetchedAccounts.isEmpty)
    }

    @Test func aKindWithoutAProviderIsReportedAsNotDetectedWithTheProbesSentence() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()
        let providers: [any UsageProvider] = [
            ProbeScriptedProvider(kind: .codex, detection: .found("Signed in with ChatGPT."),
                                  script: .reading(ProbeTestSupport.emptyReading()), log: log),
        ]

        let output = await ProbeCLI.execute(arguments: ["--scan"], registry: ProviderRegistry(providers), environment: parts.environment)

        #expect(output.standardOutput.contains("Claude Code (claudeCode)\n  Detected: no. Cupo has no reader for this type of agent.\n"))
    }

    @Test func aTemplateFoundOnThisMacIsListedUnderTrackedByHandWithItsSentence() async {
        let log = ProbeCallLog()
        let parts = partsWithTwoTemplates()

        let output = await ProbeCLI.execute(arguments: ["--scan"], registry: registry(log), environment: parts.environment)

        // Templates come after the agent kinds, in catalog order, each with the sentence the detector gave.
        #expect(output.standardOutput.hasSuffix(
            "Tracked by hand\n\nCursor (cursor)\n  Detected: yes. Cursor is installed.\n\nQwen Code (qwen-code)\n  Detected: yes. The `qwen` command is installed.\n"
        ))
        #expect(!output.standardOutput.contains("No agent tracked by hand"))
    }

    @Test func aTemplateThatIsNotFoundIsNotListed() async {
        let log = ProbeCallLog()
        let parts = partsWithTwoTemplates()

        let output = await ProbeCLI.execute(arguments: ["--scan"], registry: registry(log), environment: parts.environment)

        #expect(!output.standardOutput.contains("(perplexity)"))
        #expect(!output.standardOutput.contains("(windsurf)"))
        #expect(!output.standardOutput.contains("(chatgpt)"))
    }

    @Test func theTemplateCheckRunsNothingAndAsksNoProviderForAReading() async {
        let log = ProbeCallLog()
        let parts = partsWithTwoTemplates()

        _ = await ProbeCLI.execute(arguments: ["--scan"], registry: registry(log), environment: parts.environment)

        #expect(parts.processes.invocations.isEmpty)
        #expect(log.fetchedAccounts.isEmpty)
    }

    @Test func theJSONFormHasTheTwoGroupsWithOneObjectPerKind() async throws {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        let output = await ProbeCLI.execute(arguments: ["--json", "--scan"], registry: registry(log), environment: parts.environment)
        let value = try JSONValue.parse(output.standardOutput)
        let automatic = value["readAutomatically"]

        #expect(output.exitCode == 0)
        #expect(automatic.arrayValue?.count == kinds.count)
        #expect(automatic[0]["kind"].stringValue == "claudeCode")
        #expect(automatic[0]["detected"].boolValue == false)
        #expect(automatic[1]["kind"].stringValue == "codex")
        #expect(automatic[1]["name"].stringValue == "Codex")
        #expect(automatic[1]["detected"].boolValue == true)
        #expect(automatic[1]["detection"].stringValue == "Signed in with ChatGPT.")
        #expect(automatic[1]["template"].isNull)
        #expect(value["trackedByHand"].arrayValue?.isEmpty == true)
        #expect(!output.standardOutput.contains("Codex (codex)"))
        #expect(log.fetchedAccounts.isEmpty)
    }

    @Test func theJSONFormListsOnlyTheFoundTemplatesWithTheirIdentifiersAndSentences() async throws {
        let log = ProbeCallLog()
        let parts = partsWithTwoTemplates()

        let output = await ProbeCLI.execute(arguments: ["--json", "--scan"], registry: registry(log), environment: parts.environment)
        let value = try JSONValue.parse(output.standardOutput)
        let templates = value["trackedByHand"]

        #expect(templates.arrayValue?.count == 2)
        #expect(templates[0]["template"].stringValue == "cursor")
        #expect(templates[0]["name"].stringValue == "Cursor")
        #expect(templates[0]["detected"].boolValue == true)
        #expect(templates[0]["detection"].stringValue == "Cursor is installed.")
        #expect(templates[0]["kind"].isNull)
        #expect(templates[1]["template"].stringValue == "qwen-code")
        #expect(templates[1]["detection"].stringValue == "The `qwen` command is installed.")
        #expect(value["readAutomatically"][0]["template"].isNull)
    }

    @Test func aScanTakesNoProviderKindNoTokenCountAndNoAccountLabel() async {
        let log = ProbeCallLog()
        let parts = TestEnvironment.make()

        for arguments in [["--scan", "codex"], ["--scan", "--tokens"], ["--scan", "--show-account"]] {
            let output = await ProbeCLI.execute(arguments: arguments, registry: registry(log), environment: parts.environment)
            #expect(output.exitCode == 2, "arguments \(arguments)")
            #expect(output.standardOutput.isEmpty, "arguments \(arguments)")
            #expect(output.standardError.hasPrefix("cupo-probe: "), "arguments \(arguments)")
        }
        #expect(log.recordedCalls.isEmpty)
    }

    @Test func theScanSwitchIsParsedWithOrWithoutTheJSONSwitch() {
        #expect(ProbeArguments.parse(["--scan"]) == .scan(json: false))
        #expect(ProbeArguments.parse(["--json", "--scan"]) == .scan(json: true))
        #expect(ProbeArguments.parse(["--scan", "--json"]) == .scan(json: true))
    }

    @Test func theUsageTextDescribesTheScanSwitch() {
        #expect(ProbeArguments.usage.contains("cupo-probe --scan [--json]"))
        #expect(ProbeArguments.usage.contains("--scan           list the agents found on this Mac"))
    }
}
