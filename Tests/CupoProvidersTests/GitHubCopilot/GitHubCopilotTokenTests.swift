import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// How the token is read from the GitHub CLI: the command and its timeout, the executable that runs, the answers that
/// are not a token, and every failure of the command.
@Suite struct GitHubCopilotTokenTests {
    private let signInHint = "Install the GitHub CLI and run `gh auth login`."
    private let notInstalled = "The GitHub CLI is not installed on this Mac."
    private let account = AgentAccount(name: "GitHub Copilot", provider: .gitHubCopilot)

    /// The token read for `account` in `rig`, or the error that the read throws.
    private func outcome(_ rig: GitHubCopilotRig, account: AgentAccount? = nil) async -> Result<String, any Error> {
        do {
            return .success(try await GitHubCopilotToken.read(for: account ?? self.account, in: rig.environment))
        } catch {
            return .failure(error)
        }
    }

    /// The token that reading it returns in `rig`. A test fails when the read throws.
    private func token(_ rig: GitHubCopilotRig, account: AgentAccount? = nil) async throws -> String {
        try await GitHubCopilotToken.read(for: account ?? self.account, in: rig.environment)
    }

    /// The provider error that reading the token throws in `rig`, or `nil` when it returns a token.
    private func failure(_ rig: GitHubCopilotRig, account: AgentAccount? = nil) async -> ProviderError? {
        switch await outcome(rig, account: account) {
        case .success:
            return nil
        case .failure(let error):
            return error as? ProviderError
        }
    }

    // MARK: The command

    @Test func theTokenIsReadWithAuthTokenFromTheLocatedCLI() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        let read = try await token(rig)
        #expect(read == GitHubCopilotFixtures.authToken)
        let invocation = try #require(rig.parts.processes.invocations.first)
        #expect(invocation.executable == GitHubCopilotRig.cliURL)
        #expect(invocation.arguments == ["auth", "token"])
    }

    @Test func theLocatedCLIRunsAuthTokenWithATenSecondTimeout() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        _ = try await token(rig)
        #expect(rig.runner.timeouts == [10])
    }

    @Test func aCliPathOverrideIsRunInsteadOfTheLocatedCLI() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        let overridden = URL(fileURLWithPath: "/usr/local/bin/gh-custom")
        rig.parts.processes.onRun(tool: "gh-custom") { _, _ in
            ProcessOutput(exitCode: 0, stdout: Data((GitHubCopilotFixtures.authToken + "\n").utf8))
        }
        var configured = account
        configured.settings[ProviderSettingKey.cliPath] = overridden.path
        let read = try await token(rig, account: configured)
        #expect(read == GitHubCopilotFixtures.authToken)
        let invocation = try #require(rig.parts.processes.invocations.first)
        #expect(invocation.executable == overridden)
    }

    @Test func aCliPathOverrideIsExpandedFromTheHomeFolder() async throws {
        let rig = GitHubCopilotRig()
        rig.parts.processes.onRun(tool: "gh") { _, _ in
            ProcessOutput(exitCode: 0, stdout: Data((GitHubCopilotFixtures.authToken + "\n").utf8))
        }
        var configured = account
        configured.settings[ProviderSettingKey.cliPath] = "~/bin/gh"
        _ = try await token(rig, account: configured)
        let invocation = try #require(rig.parts.processes.invocations.first)
        #expect(invocation.executable == URL(fileURLWithPath: "/Users/tester/bin/gh"))
    }

    @Test func aBlankCliPathOverrideIsIgnored() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        var configured = account
        configured.settings[ProviderSettingKey.cliPath] = "   "
        _ = try await token(rig, account: configured)
        let invocation = try #require(rig.parts.processes.invocations.first)
        #expect(invocation.executable == GitHubCopilotRig.cliURL)
    }

    @Test func aMissingCLIIsNotInstalledAndNothingElseRuns() async {
        let rig = GitHubCopilotRig()
        let error = await failure(rig)
        #expect(error == .notInstalled(notInstalled))
        #expect(rig.parts.processes.invocations.isEmpty)
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func aCliPathThatCannotStartIsNotInstalled() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        var configured = account
        configured.settings[ProviderSettingKey.cliPath] = "/usr/local/bin/missing-gh"
        let error = await failure(rig, account: configured)
        #expect(error == .notInstalled(notInstalled))
    }

    // MARK: Answers that are not a token

    @Test func theTokenIsTheFirstLineOfTheOutput() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: GitHubCopilotFixtures.authToken + "\n")
        let read = try await token(rig)
        #expect(read == GitHubCopilotFixtures.authToken)
    }

    @Test func linesAfterTheFirstAreNotPartOfTheToken() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: GitHubCopilotFixtures.authToken + "\nan unexpected second line\n")
        let read = try await token(rig)
        #expect(read == GitHubCopilotFixtures.authToken)
    }

    @Test func aWindowsLineEndingAndSurroundingSpacesAreRemoved() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: "  " + GitHubCopilotFixtures.authToken + "  \r\n")
        let read = try await token(rig)
        #expect(read == GitHubCopilotFixtures.authToken)
    }

    @Test func aBlankFirstLineIsNeedsAuthenticationEvenWhenALaterLineHoldsAToken() async {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: "\n" + GitHubCopilotFixtures.authToken + "\n")
        let error = await failure(rig)
        #expect(error == .needsAuthentication(signInHint))
    }

    @Test func anEmptyOutputIsNeedsAuthenticationWithTheSignInHint() async {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: "")
        let error = await failure(rig)
        #expect(error == .needsAuthentication(signInHint))
    }

    @Test func anInvalidAnswerFromTheCommandIsNeedsAuthentication() async {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: "You are not logged in to any GitHub hosts.\n")
        let error = await failure(rig)
        #expect(error == .needsAuthentication(signInHint))
    }

    @Test func aNonZeroExitIsNeedsAuthenticationEvenWhenTheOutputHoldsAToken() async {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: GitHubCopilotFixtures.authToken + "\n", exitCode: 1)
        let error = await failure(rig)
        #expect(error == .needsAuthentication(signInHint))
    }

    @Test func aFirstLineWithSpacesInsideIsNotAToken() {
        let output = ProcessOutput(exitCode: 0, stdout: Data("two words\n".utf8))
        #expect(GitHubCopilotToken.token(in: output) == nil)
        let blank = ProcessOutput(exitCode: 0, stdout: Data("\n\n".utf8))
        #expect(GitHubCopilotToken.token(in: blank) == nil)
    }

    // MARK: Failures of the run

    @Test func aTimedOutCommandIsNeedsAuthentication() async {
        let rig = GitHubCopilotRig()
        rig.parts.processes.setTool("gh", at: GitHubCopilotRig.cliURL)
        rig.parts.processes.onRun(tool: "gh") { _, _ in
            throw ProviderError.network("The command did not finish in time.")
        }
        let error = await failure(rig)
        #expect(error == .needsAuthentication(signInHint))
    }

    @Test func anUnforeseenErrorFromTheCommandIsNeedsAuthentication() async {
        let rig = GitHubCopilotRig()
        rig.parts.processes.setTool("gh", at: GitHubCopilotRig.cliURL)
        rig.parts.processes.onRun(tool: "gh") { _, _ in
            throw UnforeseenFailure()
        }
        let error = await failure(rig)
        #expect(error == .needsAuthentication(signInHint))
    }

    @Test func aCancelledTaskIsRethrownUnchanged() async {
        let rig = GitHubCopilotRig()
        rig.parts.processes.setTool("gh", at: GitHubCopilotRig.cliURL)
        rig.parts.processes.onRun(tool: "gh") { _, _ in
            throw CancellationError()
        }
        let result = await outcome(rig)
        guard case .failure(let error) = result else {
            Issue.record("A cancelled read returned a token.")
            return
        }
        let isCancellation = error is CancellationError
        #expect(isCancellation)
    }
}

/// An error that no provider expects a command to throw.
private struct UnforeseenFailure: Error {}
