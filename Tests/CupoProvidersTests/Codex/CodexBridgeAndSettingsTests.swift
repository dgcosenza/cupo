import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The CLI bridge that renews the Codex session, the settings overrides, and offline detection.
@Suite struct CodexBridgeAndSettingsTests {
    private let provider = CodexProvider()
    private let cliURL = URL(fileURLWithPath: "/usr/local/bin/codex")

    /// The environment of `parts`, with its process runner wrapped so the calls can be inspected.
    private func recording(_ parts: TestParts) -> (ProviderEnvironment, CodexRecordingProcessRunner) {
        var environment = parts.environment
        let runner = CodexRecordingProcessRunner(parts.processes)
        environment.processes = runner
        return (environment, runner)
    }

    /// A session that the usage endpoint rejects with `status`, and a CLI that answers with the fixture lines.
    private func rejectedSession(status: Int) -> TestParts {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: status, json: #"{"detail":"Unauthorized"}"#)
        parts.processes.setTool("codex", at: cliURL)
        parts.files.setFile(cliURL, "")
        parts.processes.onConverse(tool: "codex") { _, _ in CodexFixtures.appServerLines }
        return parts
    }

    @Test func unauthorizedStartsTheCLIOnceAndReadsItsReply() async throws {
        let parts = rejectedSession(status: 401)
        let (environment, _) = recording(parts)

        let reading = try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)

        #expect(reading.source == .cliBridge)
        #expect(parts.http.requests.count == 1)
        #expect(parts.processes.invocations.count == 1)
    }

    @Test func forbiddenStartsTheCLIToo() async throws {
        let parts = rejectedSession(status: 403)
        let (environment, _) = recording(parts)

        let reading = try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)

        #expect(reading.source == .cliBridge)
        #expect(parts.processes.invocations.count == 1)
    }

    @Test func bridgeReadingMapsTheCLIWindowsPlanAndFact() async throws {
        let parts = rejectedSession(status: 401)
        let (environment, _) = recording(parts)

        let reading = try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)

        #expect(reading.windows == [
            QuotaWindow(
                id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.22,
                resetsAt: Date(timeIntervalSince1970: 1_791_751_107), duration: 18_000
            ),
            QuotaWindow(
                id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.11,
                resetsAt: Date(timeIntervalSince1970: 1_792_295_866), duration: 604_800
            ),
        ])
        #expect(reading.planName == "Plus")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts == [UsageFact(label: "Limit resets available", value: "2")])
        #expect(reading.dataAsOf == nil)
    }

    @Test func bridgeRunsAppServerWithTheSpecifiedLinesAndThirtySecondTimeout() async throws {
        let parts = rejectedSession(status: 401)
        let (environment, runner) = recording(parts)

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)

        let invocation = try #require(parts.processes.invocations.first)
        #expect(parts.processes.invocations.count == 1)
        #expect(invocation.executable.path == "/usr/local/bin/codex")
        #expect(invocation.arguments == ["app-server"])
        #expect(invocation.stdinLines == CodexTestSupport.expectedStdinLines)
        #expect(runner.recordedTimeouts == [30])
    }

    @Test func completionTestIsTrueOnlyForTheNumericIDOneLine() async throws {
        let parts = rejectedSession(status: 401)
        let (environment, runner) = recording(parts)
        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)

        let isComplete = try #require(runner.lastCompletionTest)
        let lines = CodexFixtures.appServerLines
        #expect(!isComplete(lines[0]))
        #expect(!isComplete(lines[1]))
        #expect(!isComplete(lines[2]))
        #expect(isComplete(lines[3]))
        #expect(!isComplete(#"{"id":"1","result":{}}"#))
        #expect(!isComplete("not json"))
    }

    @Test func bridgeWithoutAnyCLIIsNeedsLogin() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
        let (environment, runner) = recording(parts)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)
        }

        #expect(error as? ProviderError == .needsAuthentication("Codex’s session has expired. Run `codex` to renew it."))
        #expect(parts.processes.invocations.isEmpty)
        #expect(runner.recordedTimeouts.isEmpty)
    }

    @Test func errorMemberOfTheReplyNeedsLogin() async {
        let parts = rejectedSession(status: 401)
        parts.processes.onConverse(tool: "codex") { _, _ in
            [CodexFixtures.appServerLines[0], #"{"id":1,"error":{"code":-32000,"message":"Not signed in"}}"#]
        }
        let (environment, _) = recording(parts)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)
        }

        #expect(error as? ProviderError == .needsAuthentication("Codex could not report its limits. Run `codex login`."))
    }

    @Test func conversationWithoutReplyTimesOut() async {
        let parts = rejectedSession(status: 401)
        parts.processes.onConverse(tool: "codex") { _, _ in
            Array(CodexFixtures.appServerLines.prefix(3))
        }
        let (environment, _) = recording(parts)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)
        }

        #expect(error as? ProviderError == .network("Codex did not answer in time."))
    }

    @Test func stringIDReplyIsNotAnAnswer() async {
        let parts = rejectedSession(status: 401)
        parts.processes.onConverse(tool: "codex") { _, _ in
            [#"{"id":"1","result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":300}}}}"#]
        }
        let (environment, _) = recording(parts)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)
        }

        #expect(error as? ProviderError == .network("Codex did not answer in time."))
    }

    @Test func replyWithoutLimitsIsUnavailable() async {
        let parts = rejectedSession(status: 401)
        parts.processes.onConverse(tool: "codex") { _, _ in
            [#"{"id":1,"result":{"rateLimits":{"planType":"plus"}}}"#]
        }
        let (environment, _) = recording(parts)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)
        }

        #expect(error as? ProviderError == .unavailable("This ChatGPT plan reports no Codex limits."))
    }

    @Test func cliThatCannotBeStartedNeedsLogin() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
        parts.processes.setTool("codex", at: cliURL)
        let (environment, _) = recording(parts)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: environment)
        }

        #expect(error as? ProviderError == .needsAuthentication("Codex’s session has expired. Run `codex` to renew it."))
    }

    @Test func cliPathOverrideIsUsedBeforeTheLocatedTool() async throws {
        let parts = rejectedSession(status: 401)
        let (environment, _) = recording(parts)
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.cliPath: "~/bin/codex"])

        _ = try await provider.fetchUsage(for: account, in: environment)

        let invocation = try #require(parts.processes.invocations.first)
        #expect(invocation.executable.path == "/Users/tester/bin/codex")
    }

    @Test func blankCLIPathOverrideFallsBackToTheLocatedTool() async throws {
        let parts = rejectedSession(status: 401)
        let (environment, _) = recording(parts)
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.cliPath: "   "])

        _ = try await provider.fetchUsage(for: account, in: environment)

        let invocation = try #require(parts.processes.invocations.first)
        #expect(invocation.executable.path == "/usr/local/bin/codex")
    }

    @Test func homePathOverrideReadsOnlyThatDirectory() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        let second = #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"access_token":"FAKE-CODEX-ACCESS-TOKEN-2","account_id":"second-account"}}"#
        CodexTestSupport.writeAuth(parts.files, second, directory: "/Users/tester/second-codex")
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "~/second-codex"])

        _ = try await provider.fetchUsage(for: account, in: parts.environment)

        let request = try #require(parts.http.requests.first)
        #expect(request.headers["Authorization"] == "Bearer FAKE-CODEX-ACCESS-TOKEN-2")
        #expect(request.headers["chatgpt-account-id"] == "second-account")
    }

    @Test func secondProfileIsRenewedByTheCLIStartedWithItsOwnHome() async throws {
        // The CLI reads only the home it is started with, so a second profile is started through /usr/bin/env with
        // CODEX_HOME set to that profile’s home. The default CLI is never started for it.
        let parts = rejectedSession(status: 401)
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT, directory: "/Users/tester/second-codex")
        parts.processes.onConverse(tool: "env") { _, _ in CodexFixtures.appServerLines }
        let (environment, _) = recording(parts)
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "~/second-codex"])

        let reading = try await provider.fetchUsage(for: account, in: environment)

        #expect(reading.source == .cliBridge)
        #expect(parts.processes.invocations.count == 1)
        let invocation = try #require(parts.processes.invocations.first)
        #expect(invocation.executable.path == "/usr/bin/env")
        #expect(invocation.arguments == [
            "CODEX_HOME=/Users/tester/second-codex", "/usr/local/bin/codex", "app-server",
        ])
    }

    @Test func homePathNamingTheDefaultDirectoryStillUsesTheBridge() async throws {
        let parts = rejectedSession(status: 401)
        let (environment, _) = recording(parts)
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "~/.codex/"])

        let reading = try await provider.fetchUsage(for: account, in: environment)

        #expect(reading.source == .cliBridge)
        #expect(parts.processes.invocations.count == 1)
    }

    @Test func absoluteHomePathOverrideIsUsedAsGiven() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authAPIKey, directory: "/Volumes/Work/codex")
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "/Volumes/Work/codex"])

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: account, in: parts.environment)
        }

        #expect(error as? ProviderError == .unavailable("Codex is signed in with an API key. Usage windows exist only for ChatGPT plans."))
    }

    @Test func blankHomePathOverrideUsesTheDefaultDirectory() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)
        let account = CodexTestSupport.account(settings: [ProviderSettingKey.homePath: "  "])

        _ = try await provider.fetchUsage(for: account, in: parts.environment)

        let request = try #require(parts.http.requests.first)
        #expect(request.headers["Authorization"] == "Bearer FAKE-CODEX-ACCESS-TOKEN")
    }

    @Test func detectFindsTheAuthFileWithoutAnyRequestOrProcess() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)

        let result = await provider.detect(in: parts.environment)

        #expect(result == .found("Signed in — credentials found in ~/.codex."))
        #expect(result.isDetected)
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
    }

    @Test func detectReportsAMissingAuthFile() async {
        let parts = TestEnvironment.make()

        let result = await provider.detect(in: parts.environment)

        #expect(result == .notFound("Codex is not signed in on this Mac."))
        #expect(!result.isDetected)
    }
}
