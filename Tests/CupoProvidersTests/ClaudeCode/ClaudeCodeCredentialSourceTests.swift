import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// Where the Claude Code sign-in comes from and how it is read, in the order docs/PROVIDERS.md (P1) gives.
@Suite struct ClaudeCodeCredentialSourceTests {
    private let keychainToken = "FAKE-CLAUDE-KEYCHAIN-TOKEN"
    private let fileToken = "FAKE-CLAUDE-FILE-TOKEN"
    private let signedOutMessage = "Claude Code is signed out. Open Claude Code to sign in."
    private let notSignedInMessage = "Claude Code is not signed in on this Mac."

    /// Answers every usage request with the fixture usage, so a test can inspect which token was sent.
    private func answerUsage(_ parts: TestParts) {
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in
            ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain)
        }
    }

    private func sentTokens(_ parts: TestParts) -> [String] {
        parts.http.requests.map(ClaudeCodeTestSupport.bearerToken)
    }

    @Test func theKeychainIsTheFirstSource() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(accessToken: keychainToken))
        parts.files.setFile(parts.environment.home(".claude", ".credentials.json"),
                            ClaudeCodeTestSupport.secret(accessToken: fileToken))
        answerUsage(parts)

        _ = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(sentTokens(parts) == [keychainToken])
        #expect(parts.keychain.lookupCount == 1)
    }

    @Test func theCredentialsFileIsReadWhenTheKeychainHasNoItem() async throws {
        let parts = TestEnvironment.make()
        parts.files.setFile(parts.environment.home(".claude", ".credentials.json"),
                            ClaudeCodeTestSupport.secret(accessToken: fileToken))
        answerUsage(parts)

        _ = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(sentTokens(parts) == [fileToken])
        #expect(parts.keychain.lookupCount == 1)
    }

    @Test func theCredentialsPathSettingReplacesTheKeychainAndTheDefaultFile() async throws {
        let parts = TestEnvironment.make()
        let customToken = "FAKE-CLAUDE-CUSTOM-PATH-TOKEN"
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(accessToken: keychainToken))
        parts.files.setFile(parts.environment.home(".claude", ".credentials.json"),
                            ClaudeCodeTestSupport.secret(accessToken: fileToken))
        parts.files.setFile(TestEnvironment.home.appendingPathComponent("custom/creds.json"),
                            ClaudeCodeTestSupport.secret(accessToken: customToken))
        answerUsage(parts)

        _ = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.credentialsPath: "~/custom/creds.json"])

        #expect(sentTokens(parts) == [customToken])
        #expect(parts.keychain.lookupCount == 0)
    }

    @Test func aMissingCredentialsPathIsNotSignedInAndNeverFallsBack() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(accessToken: keychainToken))
        answerUsage(parts)

        let error = await ClaudeCodeTestSupport.thrownError {
            try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.credentialsPath: "~/missing.json"])
        }

        #expect((error as? ProviderError) == ProviderError.notInstalled(notSignedInMessage))
        #expect(parts.keychain.lookupCount == 0)
        #expect(parts.http.requests.isEmpty)
    }

    @Test func theKeychainServiceSettingSelectsTheItem() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Work Claude", secret: ClaudeCodeTestSupport.secret(accessToken: "FAKE-CLAUDE-WORK-TOKEN"))
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(accessToken: keychainToken))
        answerUsage(parts)

        _ = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.keychainService: "Work Claude"])

        #expect(sentTokens(parts) == ["FAKE-CLAUDE-WORK-TOKEN"])
    }

    @Test func aBlankKeychainServiceSettingUsesTheDefaultService() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(accessToken: keychainToken))
        answerUsage(parts)

        _ = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.keychainService: "   "])

        #expect(sentTokens(parts) == [keychainToken])
    }

    @Test func aKeychainErrorIsReportedAndTheFileIsNotRead() async throws {
        let parts = TestEnvironment.make()
        let keychainMessage = "The keychain item could not be read. Unlock your keychain and try again."
        parts.keychain.error = .needsAuthentication(keychainMessage)
        parts.files.setFile(parts.environment.home(".claude", ".credentials.json"),
                            ClaudeCodeTestSupport.secret(accessToken: fileToken))
        answerUsage(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(keychainMessage))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func withNoSignInAnywhereTheAccountIsNotInstalled() async throws {
        let parts = TestEnvironment.make()
        answerUsage(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.notInstalled(notSignedInMessage))
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func aSignInWithoutAUsableAccessTokenIsSignedOut() async throws {
        let unusable = [
            #"{"claudeAiOauth":{"refreshToken":"FAKE-CLAUDE-REFRESH-TOKEN","expiresAt":1791762238157,"subscriptionType":"pro"}}"#,
            #"{"claudeAiOauth":{"accessToken":"","expiresAt":1791762238157}}"#,
            #"{"claudeAiOauth":{"accessToken":42}}"#,
            #"{"claudeAiOauth":{"accessToken":"FAKE-CLAUDE-TRUNCATED-TOKEN""#,
            #"["FAKE-CLAUDE-ACCESS-TOKEN"]"#,
            "",
        ]
        for secret in unusable {
            let parts = TestEnvironment.make()
            parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: secret)
            answerUsage(parts)

            let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

            #expect((error as? ProviderError) == ProviderError.needsAuthentication(signedOutMessage))
            #expect(parts.http.requests.isEmpty)
        }
    }

    @Test func anUnreadableCredentialsFileIsSignedOut() async throws {
        let parts = TestEnvironment.make()
        // A directory sits where the file should be: the path exists, but its contents cannot be read.
        let file = parts.environment.home(".claude", ".credentials.json")
        parts.files.setFile(file.appendingPathComponent("inside"), "unreadable")
        answerUsage(parts)

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(signedOutMessage))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func aSignInWithoutAnExpiryIsUsedWithoutRenewal() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: #"{"claudeAiOauth":{"accessToken":"FAKE-CLAUDE-ACCESS-TOKEN","subscriptionType":"pro"}}"#)
        ClaudeCodeTestSupport.installCLI(parts)
        answerUsage(parts)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.count == 2)
        #expect(ClaudeCodeTestSupport.claudeRuns(parts).isEmpty)
    }
}
