import Foundation
import CupoCore

/// Reads the GitHub token of the account the GitHub CLI is signed in to, by running `gh auth token`. The token is returned
/// to one request and nowhere else: it is never stored, logged or put into an error.
enum GitHubCopilotToken {
    /// The command-line tool searched for when the account has no `cliPath` override.
    static let toolName = "gh"
    /// The arguments that print the token of the signed-in account.
    static let arguments = ["auth", "token"]
    /// Seconds the command gets before the runner kills it.
    static let timeout: TimeInterval = 10

    /// The token, read from the first line of a successful run. A failed run, an empty answer or an answer that is not one
    /// token means the sign-in needs attention. A tool that cannot be started is not installed.
    static func read(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> String {
        let executable = try executableURL(for: account, in: environment)
        let output: ProcessOutput
        do {
            output = try await environment.processes.run(
                executable: executable, arguments: arguments, stdin: nil, timeout: timeout
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ProviderError {
            throw failure(for: error)
        } catch {
            throw ProviderError.needsAuthentication(ProviderCatalog.gitHubCopilot.signInHint)
        }
        guard output.exitCode == 0, let token = token(in: output) else {
            throw ProviderError.needsAuthentication(ProviderCatalog.gitHubCopilot.signInHint)
        }
        return token
    }

    /// The `cliPath` override with `~` expanded, or else the `gh` found on this Mac. Throws `notInstalled` when there is neither.
    static func executableURL(for account: AgentAccount, in environment: ProviderEnvironment) throws -> URL {
        if let override = account.setting(ProviderSettingKey.cliPath) {
            return environment.expandingTilde(override)
        }
        guard let located = environment.processes.locate(toolName) else {
            throw ProviderError.notInstalled(GitHubCopilotMessage.notInstalled)
        }
        return located
    }

    /// The first line of the output as the token, when that line is one token: non-empty, with no white space inside.
    /// Any text after the first line is not part of the token.
    static func token(in output: ProcessOutput) -> String? {
        let firstLine = output.stdoutString.components(separatedBy: "\n").first ?? ""
        let token = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, token.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return nil
        }
        return token
    }

    /// A run that could not start the tool means it is not installed. Any other failure of the run, a timeout included,
    /// means the sign-in could not be read. Either way the runner’s own message is not shown.
    private static func failure(for error: ProviderError) -> ProviderError {
        if case .notInstalled = error {
            return .notInstalled(GitHubCopilotMessage.notInstalled)
        }
        return .needsAuthentication(ProviderCatalog.gitHubCopilot.signInHint)
    }
}
