import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// The renewal runs the `claude` executable the account names in its "Claude executable" setting, and otherwise the one
/// found on this Mac (S2).
@Suite struct ClaudeCodeRenewalExecutableTests {
    private let expiredMessage = "Claude Code’s session has expired. Open Claude Code to renew it."
    private let renewedSecret = ClaudeCodeTestSupport.secret(accessToken: ClaudeCodeTestSupport.renewedAccessToken)
    private let configuredPath = "/opt/tools/claude"

    /// An expired sign-in, a `claude` found at `located`, and a usage endpoint that accepts only the renewed token.
    private func arrange(_ parts: TestParts, located: URL?) {
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        if let located {
            parts.processes.setTool("claude", at: located)
        }
        let keychain = parts.keychain
        let renewed = renewedSecret
        parts.processes.onRun(tool: "claude") { _, _ in
            keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: renewed)
            return ProcessOutput(exitCode: 0)
        }
        ClaudeCodeTestSupport.routeUsage(parts.http) { token in
            token == ClaudeCodeTestSupport.renewedAccessToken
                ? ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain)
                : ClaudeCodeTestSupport.response(401)
        }
    }

    private func claudeRunExecutables(_ parts: TestParts) -> [URL] {
        parts.processes.invocations
            .filter { $0.executable.lastPathComponent == "claude" }
            .map(\.executable)
    }

    @Test func theConfiguredExecutableIsTheOneRunForTheRenewal() async throws {
        let parts = TestEnvironment.make()
        arrange(parts, located: ClaudeCodeTestSupport.claudeExecutable)

        let reading = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.cliPath: configuredPath])

        #expect(reading.windows.count == 2)
        #expect(claudeRunExecutables(parts) == [URL(fileURLWithPath: configuredPath)])
        #expect(parts.processes.invocations.first?.arguments == ClaudeCodeRenewalExpectation.arguments)
    }

    @Test func theExecutableFoundOnThisMacIsRunWhenNoneIsConfigured() async throws {
        let parts = TestEnvironment.make()
        arrange(parts, located: ClaudeCodeTestSupport.claudeExecutable)

        _ = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(claudeRunExecutables(parts) == [ClaudeCodeTestSupport.claudeExecutable])
    }

    @Test func aTildeInTheConfiguredPathIsExpandedAgainstTheHome() async throws {
        let parts = TestEnvironment.make()
        arrange(parts, located: nil)
        let expanded = TestEnvironment.home.appendingPathComponent("bin/claude")

        _ = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.cliPath: "~/bin/claude"])

        #expect(claudeRunExecutables(parts) == [expanded])
    }

    @Test func aBlankConfiguredPathFallsBackToTheExecutableFoundOnThisMac() async throws {
        let parts = TestEnvironment.make()
        arrange(parts, located: ClaudeCodeTestSupport.claudeExecutable)

        _ = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.cliPath: "   "])

        #expect(claudeRunExecutables(parts) == [ClaudeCodeTestSupport.claudeExecutable])
    }

    @Test func aConfiguredExecutableThatCannotBeRunLeavesTheSessionExpired() async throws {
        let parts = TestEnvironment.make()
        arrange(parts, located: ClaudeCodeTestSupport.claudeExecutable)

        let error = await ClaudeCodeTestSupport.thrownError {
            try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.cliPath: "/opt/tools/missing-cli"])
        }

        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
        // Every invocation is listed, so the attempt at the configured path is seen and the located `claude` never runs.
        #expect(parts.processes.invocations.map(\.executable) == [URL(fileURLWithPath: "/opt/tools/missing-cli")])
        #expect(parts.http.requests.isEmpty)
    }
}
