import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// The renewal procedure and the single retry after a rejected token, as docs/PROVIDERS.md (P1) specifies them.
/// The fake CLI writes the renewed sign-in into the keychain, the way the real `claude -p /usage` does.
@Suite struct ClaudeCodeRenewalTests {
    private let expiredMessage = "Claude Code’s session has expired. Open Claude Code to renew it."
    private let rejectedMessage = "Claude Code’s session was rejected. Open Claude Code to sign in again."
    private let renewedSecret = ClaudeCodeTestSupport.secret(accessToken: ClaudeCodeTestSupport.renewedAccessToken)
    private let renewedButExpiredSecret = ClaudeCodeTestSupport.secret(
        expiresAt: ClaudeCodeTestSupport.pastExpiry,
        accessToken: ClaudeCodeTestSupport.renewedAccessToken
    )

    /// Answers 200 only for the renewed token, and 401 for every other token.
    private func answerRenewedTokenOnly(_ parts: TestParts) {
        ClaudeCodeTestSupport.routeUsage(parts.http) { token in
            token == ClaudeCodeTestSupport.renewedAccessToken
                ? ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain)
                : ClaudeCodeTestSupport.response(401)
        }
    }

    private func answerUnauthorized(_ parts: TestParts) {
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(401) }
    }

    private func answerUsage(_ parts: TestParts) {
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain) }
    }

    private func sentTokens(_ parts: TestParts) -> [String] {
        parts.http.requests.map(ClaudeCodeTestSupport.bearerToken)
    }

    private func signInInKeychain(_ parts: TestParts, _ secret: String) {
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: secret)
    }

    // MARK: before the request

    @Test func anExpiredSessionIsRenewedByTheCLIBeforeTheRequest() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret)
        answerRenewedTokenOnly(parts)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(ClaudeCodeTestSupport.claudeRuns(parts) == [ClaudeCodeRenewalExpectation.arguments])
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.renewedAccessToken])
    }

    @Test func theCLIIsRunWithTheDocumentedArgumentsAndNoInput() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret)
        answerRenewedTokenOnly(parts)

        _ = try await ClaudeCodeTestSupport.fetch(parts)

        let runs = parts.processes.invocations.filter { $0.executable.lastPathComponent == "claude" }
        #expect(runs.count == 1)
        #expect(runs.first?.executable == ClaudeCodeTestSupport.claudeExecutable)
        #expect(runs.first?.arguments == ClaudeCodeRenewalExpectation.arguments)
        #expect(runs.first?.stdinLines.isEmpty == true)
    }

    @Test func aValidSessionIsNeverRenewed() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret())
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret)
        answerUsage(parts)

        _ = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(ClaudeCodeTestSupport.claudeRuns(parts).isEmpty)
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.fixtureAccessToken])
    }

    @Test func theCLIRunsOnceEvenWhenItLeavesTheSessionExpired() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        ClaudeCodeTestSupport.installCLI(parts)
        answerUsage(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
        #expect(ClaudeCodeTestSupport.claudeRuns(parts) == [ClaudeCodeRenewalExpectation.arguments])
        #expect(parts.http.requests.isEmpty)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aMissingCLIIsSessionExpiredWithoutAnyRequest() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        answerUsage(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.http.requests.isEmpty)
    }

    @Test func aCLIThatExitsWithAFailureStillLeavesTheRenewedSignInUsable() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret, exitCode: 1)
        answerRenewedTokenOnly(parts)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.count == 2)
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.renewedAccessToken])
    }

    @Test func aCLIThatThrowsIsIgnoredAndTheRenewedSignInIsStillRead() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        parts.processes.setTool("claude", at: ClaudeCodeTestSupport.claudeExecutable)
        let keychain = parts.keychain
        let service = ClaudeCodeTestSupport.keychainService
        let renewed = renewedSecret
        parts.processes.onRun(tool: "claude") { _, _ in
            keychain.setItem(service: service, secret: renewed)
            throw ProviderError.network("claude did not finish in time.")
        }
        answerRenewedTokenOnly(parts)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.count == 2)
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.renewedAccessToken])
    }

    @Test func theCLIsOutputNeverReachesAnError() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        parts.processes.setTool("claude", at: ClaudeCodeTestSupport.claudeExecutable)
        parts.processes.onRun(tool: "claude") { _, _ in
            ProcessOutput(
                exitCode: 2,
                stdout: Data("FAKE-CLAUDE-ACCESS-TOKEN".utf8),
                stderr: Data("refresh failed for FAKE-CLAUDE-REFRESH-TOKEN".utf8)
            )
        }
        answerUsage(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
        expectClaudeErrorWithoutSecrets(error)
    }

    // MARK: after a rejected token

    @Test func aRejectedTokenIsRenewedOnceAndRetried() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret())
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret)
        answerRenewedTokenOnly(parts)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.fixtureAccessToken, ClaudeCodeTestSupport.renewedAccessToken])
        #expect(ClaudeCodeTestSupport.claudeRuns(parts) == [ClaudeCodeRenewalExpectation.arguments])
    }

    @Test func aSecondRejectionAfterRenewalIsSessionRejected() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret())
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret)
        answerUnauthorized(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(rejectedMessage))
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.fixtureAccessToken, ClaudeCodeTestSupport.renewedAccessToken])
        #expect(ClaudeCodeTestSupport.claudeRuns(parts) == [ClaudeCodeRenewalExpectation.arguments])
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aRejectionWhereTheRenewalLeavesTheSessionExpiredIsSessionExpired() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret())
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedButExpiredSecret)
        answerUnauthorized(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.fixtureAccessToken])
        #expect(ClaudeCodeTestSupport.claudeRuns(parts) == [ClaudeCodeRenewalExpectation.arguments])
    }

    @Test func aRejectionWithoutTheCLIIsSessionExpired() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret())
        answerUnauthorized(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.fixtureAccessToken])
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func aSessionRenewedBeforeTheRequestIsNotRenewedAgainAfterARejection() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret)
        answerUnauthorized(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(rejectedMessage))
        // The renewal ran once, before the request. The rejected request is retried once with the renewed token.
        #expect(ClaudeCodeTestSupport.claudeRuns(parts) == [ClaudeCodeRenewalExpectation.arguments])
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.renewedAccessToken, ClaudeCodeTestSupport.renewedAccessToken])
    }

    // MARK: where the renewed sign-in is read from

    @Test func renewalRereadsTheCredentialsFileTheAccountPointsAt() async throws {
        let parts = TestEnvironment.make()
        let customFile = TestEnvironment.home.appendingPathComponent("custom/creds.json")
        parts.files.setFile(customFile, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        parts.processes.setTool("claude", at: ClaudeCodeTestSupport.claudeExecutable)
        let files = parts.files
        let renewed = renewedSecret
        parts.processes.onRun(tool: "claude") { _, _ in
            files.setFile(customFile, renewed)
            return ProcessOutput(exitCode: 0)
        }
        answerRenewedTokenOnly(parts)

        let reading = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.credentialsPath: "~/custom/creds.json"])

        #expect(reading.windows.count == 2)
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.renewedAccessToken])
        #expect(parts.keychain.lookupCount == 0)
    }

    @Test func renewalRereadsTheKeychainItemTheAccountNames() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Work Claude", secret: ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        parts.processes.setTool("claude", at: ClaudeCodeTestSupport.claudeExecutable)
        let keychain = parts.keychain
        let renewed = renewedSecret
        parts.processes.onRun(tool: "claude") { _, _ in
            keychain.setItem(service: "Work Claude", secret: renewed)
            return ProcessOutput(exitCode: 0)
        }
        answerRenewedTokenOnly(parts)

        let reading = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.keychainService: "Work Claude"])

        #expect(reading.windows.count == 2)
        #expect(sentTokens(parts) == [ClaudeCodeTestSupport.renewedAccessToken])
    }

    @Test func theCLIIsGivenFortyFiveSecondsToFinish() async throws {
        let parts = TestEnvironment.make()
        signInInKeychain(parts, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        ClaudeCodeTestSupport.installCLI(parts, writing: renewedSecret)
        answerRenewedTokenOnly(parts)
        let recorder = ClaudeCodeRecordingRunner(base: parts.processes)
        let base = parts.environment
        let environment = ProviderEnvironment(
            http: base.http, files: base.files, keychain: base.keychain, processes: recorder,
            homeDirectory: base.homeDirectory, now: base.now, userAgent: base.userAgent
        )

        _ = try await ClaudeCodeProvider().fetchUsage(for: ClaudeCodeTestSupport.account(), in: environment)

        #expect(recorder.timeouts == [45])
    }

    @Test func aRenewalThatRemovesTheSignInReportsNotSignedIn() async throws {
        let parts = TestEnvironment.make()
        let file = TestEnvironment.home.appendingPathComponent("custom/creds.json")
        parts.files.setFile(file, ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        parts.processes.setTool("claude", at: ClaudeCodeTestSupport.claudeExecutable)
        let files = parts.files
        parts.processes.onRun(tool: "claude") { _, _ in
            files.remove(file)
            return ProcessOutput(exitCode: 0)
        }

        let error = await ClaudeCodeTestSupport.thrownError {
            try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.credentialsPath: "~/custom/creds.json"])
        }

        #expect((error as? ProviderError) == ProviderError.notInstalled("Claude Code is not signed in on this Mac."))
        #expect(parts.http.requests.isEmpty)
    }
}
