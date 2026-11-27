import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// How the CLI bridge starts the Codex CLI for the default profile and for a second profile, and the guarantee that
/// neither profile is ever answered from the other profile’s home.
@Suite struct CodexProfileBridgeTests {
    private let provider = CodexProvider()
    private let cli = URL(fileURLWithPath: "/usr/local/bin/codex")
    private let env = URL(fileURLWithPath: "/usr/bin/env")
    private let secondAuth = #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"access_token":"FAKE-CODEX-ACCESS-TOKEN-2","account_id":"second-account"}}"#

    /// A `converse` answer to request 1 that reports a five-hour window at `usedPercent`.
    private static func reply(usedPercent: Int) -> [String] {
        [#"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":\#(usedPercent),"windowDurationMins":300,"resetsAt":1791751107}}}}"#]
    }

    /// Both profiles' sessions are rejected by the usage endpoint. The default CLI answers with 10% used; the CLI started
    /// through `/usr/bin/env` answers with 77% when it was given the second home, and with 99% for any other home.
    private func rejectedProfiles() -> TestParts {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.writeAuth(parts.files, secondAuth, directory: "/Users/tester/second-codex")
        CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
        parts.processes.setTool("codex", at: cli)
        parts.files.setFile(cli, "")
        parts.processes.onConverse(tool: "codex") { _, _ in Self.reply(usedPercent: 10) }
        parts.processes.onConverse(tool: "env") { arguments, _ in
            Self.reply(usedPercent: arguments.first == "CODEX_HOME=/Users/tester/second-codex" ? 77 : 99)
        }
        return parts
    }

    @Test func theDefaultHomeRunsTheCLIDirectlyWithAppServer() {
        let parts = TestEnvironment.make()
        let invocation = CodexCLIBridge.invocation(for: CodexTestSupport.account(), cli: cli, in: parts.environment)
        #expect(invocation.executable == cli)
        #expect(invocation.arguments == ["app-server"])
    }

    @Test func aSecondHomeRunsTheCLIThroughEnvWithItsHomeAsCodexHome() {
        let parts = TestEnvironment.make()
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "~/second-codex"])
        let invocation = CodexCLIBridge.invocation(for: account, cli: cli, in: parts.environment)
        #expect(invocation.executable == env)
        #expect(invocation.arguments == ["CODEX_HOME=/Users/tester/second-codex", "/usr/local/bin/codex", "app-server"])
    }

    @Test func anAbsoluteSecondHomeIsPassedAsGiven() {
        let parts = TestEnvironment.make()
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "/Volumes/Work/codex"])
        let invocation = CodexCLIBridge.invocation(for: account, cli: cli, in: parts.environment)
        #expect(invocation.executable == env)
        #expect(invocation.arguments == ["CODEX_HOME=/Volumes/Work/codex", "/usr/local/bin/codex", "app-server"])
    }

    @Test func everySpellingOfTheDefaultDirectoryIsTheDefaultProfile() {
        let parts = TestEnvironment.make()
        for spelling in ["~/.codex", "~/.codex/", "/Users/tester/.codex", "/Users/tester//.codex/.", "  ~/.codex  "] {
            let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: spelling])
            let invocation = CodexCLIBridge.invocation(for: account, cli: cli, in: parts.environment)
            #expect(invocation.executable == cli, "\(spelling)")
            #expect(invocation.arguments == ["app-server"], "\(spelling)")
        }
    }

    @Test func aSecondProfileAnsweredByEnvIsReadAsItsOwnLimits() async throws {
        let parts = rejectedProfiles()
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "~/second-codex"])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        #expect(reading.source == .cliBridge)
        #expect(reading.windows.first?.usedFraction == 0.77)
    }

    @Test func theDefaultProfileIsAnsweredOnlyByTheDefaultCLI() async throws {
        let parts = rejectedProfiles()

        let reading = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        #expect(reading.windows.first?.usedFraction == 0.10)
        #expect(parts.processes.invocations.map(\.executable.path) == ["/usr/local/bin/codex"])
        #expect(parts.processes.invocations.map(\.arguments) == [["app-server"]])
    }

    @Test func theTwoProfilesNeverAnswerForEachOther() async throws {
        let parts = rejectedProfiles()
        let second = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "~/second-codex"])

        let defaultReading = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        let secondReading = try await provider.fetchUsage(for: second, in: parts.environment)

        #expect(defaultReading.windows.first?.usedFraction == 0.10)
        #expect(secondReading.windows.first?.usedFraction == 0.77)
        // The default CLI is only ever started without CODEX_HOME, and the env-started CLI only ever with the second home.
        let direct = parts.processes.invocations.filter { $0.executable.path == "/usr/local/bin/codex" }
        let viaEnv = parts.processes.invocations.filter { $0.executable.path == "/usr/bin/env" }
        #expect(direct.map(\.arguments) == [["app-server"]])
        #expect(viaEnv.map(\.arguments) == [["CODEX_HOME=/Users/tester/second-codex", "/usr/local/bin/codex", "app-server"]])
    }

    @Test func theCLIOverrideIsTheProgramThatEnvStartsForASecondProfile() async throws {
        let parts = rejectedProfiles()
        parts.files.setFile(URL(fileURLWithPath: "/Users/tester/bin/codex"), "")
        let account = CodexTestSupport.account(settings: [
            ProviderSettingKey.homePath: "~/second-codex",
            ProviderSettingKey.cliPath: "~/bin/codex",
        ])

        _ = try await provider.fetchUsage(for: account, in: parts.environment)

        let invocation = try #require(parts.processes.invocations.first)
        #expect(invocation.executable == env)
        #expect(invocation.arguments == ["CODEX_HOME=/Users/tester/second-codex", "/Users/tester/bin/codex", "app-server"])
    }

    @Test func aSecondProfileWhoseCLIIsMissingNeedsLoginAndEnvIsNotStarted() async {
        let parts = rejectedProfiles()
        parts.files.remove(cli)
        let second = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "~/second-codex"])

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: second, in: parts.environment)
        }

        // /usr/bin/env starts without complaint and then exits when the program is missing, so the CLI is checked first.
        // A missing CLI counts as missing, the same answer as for the default home.
        #expect(error as? ProviderError == .needsAuthentication("Codex’s session has expired. Run `codex` to renew it."))
        #expect(parts.processes.invocations.isEmpty)
    }
}
