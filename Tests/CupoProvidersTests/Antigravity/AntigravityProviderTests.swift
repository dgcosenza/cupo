import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore
@testable import CupoProviders

/// A runner failure that the specification does not name. It must surface as an unreadable answer.
private struct AntigravityRunnerBrokeDown: Error {}

/// The fetch flow and detection of the Antigravity provider, run against fakes only.
///
/// Antigravity has no renewal procedure: a sign-in failure is reported once and never retried.
@Suite struct AntigravityProviderTests {
    private let provider = AntigravityProvider()

    private func account(settings: [String: String] = [:]) -> AgentAccount {
        AgentAccount(name: "Antigravity", provider: .antigravity, settings: settings)
    }

    /// A scripted `agy` answer: the given stdout and stderr with the given exit code.
    private func answer(_ stdout: String, exit: Int32 = 0, stderr: String = "") -> @Sendable ([String], Data?) throws -> ProcessOutput {
        { _, _ in ProcessOutput(exitCode: exit, stdout: Data(stdout.utf8), stderr: Data(stderr.utf8)) }
    }

    /// The error `fetchUsage` throws, or `nil` when it returns a reading.
    private func thrownError(_ account: AgentAccount, _ environment: ProviderEnvironment) async -> (any Error)? {
        do {
            _ = try await provider.fetchUsage(for: account, in: environment)
            return nil
        } catch {
            return error
        }
    }

    /// The `ProviderError` that `fetchUsage` throws. A reading, or any other error type, is reported as a test issue.
    private func providerError(_ account: AgentAccount, _ environment: ProviderEnvironment) async -> ProviderError? {
        guard let error = await thrownError(account, environment) else {
            Issue.record("fetchUsage returned a reading where an error was expected.")
            return nil
        }
        guard let providerError = error as? ProviderError else {
            Issue.record("fetchUsage threw \(type(of: error)), which is not a ProviderError.")
            return nil
        }
        return providerError
    }

    /// The window with `id` in `reading`.
    private func window(_ reading: ProviderReading, _ id: String) throws -> QuotaWindow {
        try #require(reading.windows.first { $0.id == id })
    }

    // MARK: Happy path

    @Test func fixtureAnswerBecomesTheExpectedReading() async throws {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput))
        let reading = try await provider.fetchUsage(for: account(), in: rig.environment)
        let expected = ProviderReading(
            windows: [
                QuotaWindow(
                    id: "gemini-weekly", kind: .weekly, title: "Weekly", group: "Gemini Models",
                    usedFraction: 1 - 0.006201616488397121,
                    resetsAt: Date(timeIntervalSince1970: 1_792_152_571), duration: 604_800
                ),
                QuotaWindow(
                    id: "gemini-5h", kind: .fiveHour, title: "5-hour window", group: "Gemini Models",
                    usedFraction: 0, resetsAt: nil, duration: 18_000, note: "Starts with your next request"
                ),
                QuotaWindow(
                    id: "3p-weekly", kind: .weekly, title: "Weekly", group: "Claude and GPT models",
                    usedFraction: 1, resetsAt: Date(timeIntervalSince1970: 1_792_258_073), duration: 604_800
                ),
                QuotaWindow(
                    id: "3p-5h", kind: .fiveHour, title: "5-hour window", group: "Claude and GPT models",
                    usedFraction: 0, resetsAt: nil, duration: 18_000, isDisabled: true, note: "Not applicable right now"
                ),
            ],
            facts: [
                UsageFact(label: "Gemini Models", value: "Gemini Flash, Gemini Pro"),
                UsageFact(label: "Claude and GPT models", value: "Claude Opus, Claude Sonnet, GPT-OSS"),
            ],
            source: .cliBridge
        )
        #expect(reading == expected)
        #expect(reading.planName == nil)
        #expect(reading.accountLabel == nil)
    }

    @Test func textAroundTheAnswerIsTolerated() async throws {
        let rig = AntigravityRig(answer: answer("Checking your quota...\n" + AntigravityFixtures.usageOutput + "Done.\n"))
        let reading = try await provider.fetchUsage(for: account(), in: rig.environment)
        #expect(reading.windows.map(\.id) == ["gemini-weekly", "gemini-5h", "3p-weekly", "3p-5h"])
    }

    @Test func theClockAtReadingTimeDecidesWhetherAnUnusedWindowHasStarted() async throws {
        // An hour after the fixture clock the 5-hour reset (21:08:40Z) is four hours away, so the window has started.
        let later = AntigravityFixtures.fixtureNow.addingTimeInterval(3_600)
        let rig = AntigravityRig(now: later, answer: answer(AntigravityFixtures.usageOutput))
        let reading = try await provider.fetchUsage(for: account(), in: rig.environment)
        let fiveHour = try window(reading, "gemini-5h")
        #expect(fiveHour.resetsAt == Date(timeIntervalSince1970: 1_791_752_920))
        #expect(fiveHour.note == nil)
    }

    // MARK: The request

    @Test func theCLIRunsOnceWithTheUsageArgumentsNoStdinAndA45SecondTimeout() async throws {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput))
        _ = try await provider.fetchUsage(for: account(), in: rig.environment)
        let expected = AntigravityRunRecorder.Call(
            executable: AntigravityRig.agyURL,
            arguments: ["-p", "/usage", "--output-format", "json"],
            stdin: nil,
            timeout: 45
        )
        #expect(rig.runs.runs == [expected])
        #expect(rig.parts.http.requests.isEmpty)
    }

    // MARK: Settings overrides

    @Test func cliPathSettingReplacesTheLocatedExecutable() async throws {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput))
        _ = try await provider.fetchUsage(for: account(settings: ["cliPath": "/Users/tester/tools/agy"]), in: rig.environment)
        #expect(rig.runs.runs.map { $0.executable.path } == ["/Users/tester/tools/agy"])
    }

    @Test func cliPathSettingRunsTheCLIEvenWhenNothingIsLocated() async throws {
        let rig = AntigravityRig(located: false, answer: answer(AntigravityFixtures.usageOutput))
        let reading = try await provider.fetchUsage(for: account(settings: ["cliPath": "/Users/tester/tools/agy"]), in: rig.environment)
        #expect(reading.windows.count == 4)
    }

    @Test func cliPathSettingExpandsATildeAgainstTheHomeDirectory() async throws {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput))
        _ = try await provider.fetchUsage(for: account(settings: ["cliPath": "~/tools/agy"]), in: rig.environment)
        #expect(rig.runs.runs.map { $0.executable.path } == ["/Users/tester/tools/agy"])
    }

    @Test func blankCliPathSettingFallsBackToTheLocatedExecutable() async throws {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput))
        _ = try await provider.fetchUsage(for: account(settings: ["cliPath": "   "]), in: rig.environment)
        #expect(rig.runs.runs.map { $0.executable.path } == [AntigravityRig.agyURL.path])
    }

    // MARK: Failure table

    @Test func missingExecutableIsNotInstalledAndNothingRuns() async {
        let rig = AntigravityRig(located: false, answer: answer(AntigravityFixtures.usageOutput))
        let error = await providerError(account(), rig.environment)
        #expect(error == .notInstalled("The Antigravity CLI (agy) was not found on this Mac."))
        #expect(rig.runs.runs.isEmpty)
    }

    @Test func toolThatCannotStartIsNotInstalledWithTheSpecifiedSentence() async {
        let rig = AntigravityRig(answer: { _, _ in
            throw ProviderError.notInstalled("agy is not installed or could not be started.")
        })
        let error = await providerError(account(), rig.environment)
        #expect(error == .notInstalled("The Antigravity CLI (agy) was not found on this Mac."))
    }

    @Test func timeoutIsANetworkFailureWithTheTemporarilyUnavailableSentence() async {
        let rig = AntigravityRig(answer: { _, _ in
            throw ProviderError.network("agy did not finish in time.")
        })
        let error = await providerError(account(), rig.environment)
        #expect(error == .network("Antigravity is temporarily unavailable."))
        #expect(error?.isTransient == true)
    }

    @Test func signInPhraseOnANonzeroExitNeedsAuthentication() async {
        let rig = AntigravityRig(answer: answer("", exit: 1, stderr: "Error: not logged in. Run agy to sign in."))
        let error = await providerError(account(), rig.environment)
        #expect(error == .needsAuthentication("Antigravity is signed out. Open Antigravity or run `agy` to sign in."))
    }

    @Test func failedAnswerNamingLoginNeedsAuthentication() async {
        let rig = AntigravityRig(answer: answer(#"{"status":"FAILED","response":"Login required."}"#))
        let error = await providerError(account(), rig.environment)
        #expect(error == .needsAuthentication("Antigravity is signed out. Open Antigravity or run `agy` to sign in."))
    }

    @Test func answerThatIsNotJSONIsUnreadable() async {
        let rig = AntigravityRig(answer: answer("garbage"))
        let error = await providerError(account(), rig.environment)
        #expect(error == .invalidResponse("The Antigravity CLI returned an answer Cupo could not read."))
    }

    @Test func nonzeroExitWithNoAnswerIsUnreadable() async {
        let rig = AntigravityRig(answer: answer("", exit: 2, stderr: "unexpected crash"))
        let error = await providerError(account(), rig.environment)
        #expect(error == .invalidResponse("The Antigravity CLI returned an answer Cupo could not read."))
    }

    @Test func usableDocumentOnANonzeroExitIsUnreadable() async {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput, exit: 1))
        let error = await providerError(account(), rig.environment)
        #expect(error == .invalidResponse("The Antigravity CLI returned an answer Cupo could not read."))
    }

    @Test func failedStatusWithoutSignInWordsIsUnreadable() async {
        let rig = AntigravityRig(answer: answer(#"{"status":"FAILED","response":"Quota service error."}"#))
        let error = await providerError(account(), rig.environment)
        #expect(error == .invalidResponse("The Antigravity CLI returned an answer Cupo could not read."))
    }

    @Test func answerWithoutQuotaGroupsIsUnreadable() async {
        let rig = AntigravityRig(answer: answer(#"{"status":"SUCCESS","command":{"data":{}}}"#))
        let error = await providerError(account(), rig.environment)
        #expect(error == .invalidResponse("The Antigravity CLI returned an answer Cupo could not read."))
    }

    @Test func answerWithoutAnyQuotaIsUnavailable() async {
        let rig = AntigravityRig(answer: answer(#"{"status":"SUCCESS","command":{"data":{"groups":[]}}}"#))
        let error = await providerError(account(), rig.environment)
        #expect(error == .unavailable("Antigravity reported no quota for this account."))
    }

    @Test func unexpectedRunnerErrorBecomesAnUnreadableAnswer() async {
        let rig = AntigravityRig(answer: { _, _ in throw AntigravityRunnerBrokeDown() })
        let error = await providerError(account(), rig.environment)
        #expect(error == .invalidResponse("The Antigravity CLI returned an answer Cupo could not read."))
    }

    @Test func cancellationIsRethrownUnchangedNotRecordedAsAFailure() async {
        let rig = AntigravityRig(answer: { _, _ in throw CancellationError() })
        let thrown = await thrownError(account(), rig.environment)
        #expect(thrown is CancellationError)
    }

    @Test func signInFailureIsReportedOnceAndNeverRetried() async {
        let rig = AntigravityRig(answer: answer("", exit: 1, stderr: "not logged in"))
        _ = await thrownError(account(), rig.environment)
        #expect(rig.runs.runs.count == 1)
    }

    // MARK: Credentials

    @Test func neverReadsAFileOrTheKeychainEvenWhenSignInMaterialExists() async throws {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput))
        // Sign-in material that a provider reading credentials would use. The provider must leave all of it alone.
        let googleCredentials = TestEnvironment.home.appendingPathComponent(".gemini/oauth_creds.json")
        rig.parts.files.setFile(
            googleCredentials,
            #"{"access_token":"FAKE-GOOGLE-ACCESS-TOKEN","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN","id_token":"FAKE-ID-TOKEN","expiry_date":1783720355616}"#
        )
        rig.parts.keychain.setItem(service: "Antigravity", secret: "FAKE-GOOGLE-ACCESS-TOKEN")
        _ = try await provider.fetchUsage(for: account(), in: rig.environment)
        #expect(rig.files.recordedCalls.isEmpty)
        #expect(rig.parts.keychain.lookupCount == 0)
        #expect(rig.parts.http.requests.isEmpty)

        // Controls: the same recorders do see calls made through the environment, so the empty results above are meaningful.
        _ = rig.environment.files.fileExists(at: googleCredentials)
        _ = try? await rig.parts.keychain.genericPassword(service: "Antigravity", account: nil)
        _ = try? await rig.parts.http.send(HTTPRequest(url: URL(fileURLWithPath: "/control")))
        #expect(rig.files.recordedCalls == ["exists \(googleCredentials.path)"])
        #expect(rig.parts.keychain.lookupCount == 1)
        #expect(rig.parts.http.requests.count == 1)
    }

    @Test func noErrorMessageEverContainsAFakeSecret() async {
        let secrets = ["FAKE-GOOGLE-ACCESS-TOKEN", "FAKE-GOOGLE-REFRESH-TOKEN", "FAKE-ID-TOKEN"]
        let scenarios: [@Sendable ([String], Data?) throws -> ProcessOutput] = [
            answer("FAKE-GOOGLE-ACCESS-TOKEN", exit: 1, stderr: "not logged in with FAKE-GOOGLE-REFRESH-TOKEN"),
            answer(#"{"status":"FAILED","token":"FAKE-ID-TOKEN"}"#),
            answer(#"{"status":"SUCCESS","token":"FAKE-ID-TOKEN","command":{"data":{"groups":[]}}}"#),
            answer("FAKE-GOOGLE-ACCESS-TOKEN, not JSON"),
            { _, _ in throw ProviderError.network("agy did not finish in time.") },
            { _, _ in throw AntigravityRunnerBrokeDown() },
        ]
        for scenario in scenarios {
            let rig = AntigravityRig(answer: scenario)
            rig.parts.keychain.setItem(service: "Antigravity", secret: "FAKE-GOOGLE-ACCESS-TOKEN")
            rig.parts.files.setFile(
                TestEnvironment.home.appendingPathComponent(".gemini/oauth_creds.json"),
                #"{"access_token":"FAKE-GOOGLE-ACCESS-TOKEN","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN","id_token":"FAKE-ID-TOKEN"}"#
            )
            let error = await providerError(account(), rig.environment)
            #expect(error != nil)
            let message = error?.message ?? ""
            for secret in secrets {
                #expect(!message.contains(secret))
            }
        }
    }

    // MARK: Detection

    @Test func detectFindsTheLocatedExecutableWithoutLaunchingIt() async {
        let rig = AntigravityRig(answer: answer(AntigravityFixtures.usageOutput))
        let detection = await provider.detect(in: rig.environment)
        #expect(detection == .found("The Antigravity CLI (agy) is installed on this Mac."))
        #expect(rig.runs.runs.isEmpty)
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func detectReportsAMissingExecutable() async {
        let rig = AntigravityRig(located: false, answer: answer(AntigravityFixtures.usageOutput))
        let detection = await provider.detect(in: rig.environment)
        #expect(detection == .notFound("The Antigravity CLI (agy) was not found on this Mac."))
        #expect(rig.runs.runs.isEmpty)
    }
}
