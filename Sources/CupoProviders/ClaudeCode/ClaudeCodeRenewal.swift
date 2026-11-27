import Foundation
import CupoCore

/// Renews an expired Claude Code session the way the official CLI does: by running it, since the CLI owns the
/// refresh token. Cupo never calls Anthropic’s token endpoint, because the refresh token rotates and a second
/// client would sign the user out of Claude Code.
enum ClaudeCodeRenewal {
    /// What the CLI is asked to do. Answering `/usage` in print mode is a local command: it starts no
    /// agent turn and spends no quota, but it makes the CLI renew its own session and save it, which
    /// `claude auth status` does not do. `--max-turns 1` bounds the cost should a future CLI treat the text
    /// as a prompt, and `--no-session-persistence` keeps the run out of the user’s session history.
    static let arguments = ["-p", "/usage", "--output-format", "json", "--max-turns", "1", "--no-session-persistence"]

    /// Seconds the CLI is given to finish.
    static let timeout: TimeInterval = 45

    /// Runs the CLI once, then re-reads the sign-in. Throws `ProviderError` only.
    static func renew(account: AgentAccount, in environment: ProviderEnvironment) async throws -> ClaudeCodeSignIn {
        guard let claude = executable(for: account, in: environment) else {
            throw ClaudeCodeFailure.sessionExpired
        }
        // The CLI renews and saves the one sign-in it owns. Another renewal of the same sign-in must wait, or the
        // rotating refresh token of the first run could be replaced before the second reads it.
        let key = "claude:" + (account.setting(ProviderSettingKey.credentialsPath) ?? "default")
        return try await CredentialRenewalGate.shared.withLock(key) {
            do {
                // The CLI’s output, exit status and failures are ignored: only the sign-in it leaves behind matters.
                _ = try await environment.processes.run(
                    executable: claude,
                    arguments: arguments,
                    stdin: nil,
                    timeout: timeout
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Deliberately ignored; the re-read below decides whether the session is usable.
            }
            let renewed = try await ClaudeCodeCredentialStore.load(for: account, in: environment)
            guard !renewed.session.isExpired(at: environment.now()) else {
                throw ClaudeCodeFailure.sessionExpired
            }
            return renewed
        }
    }

    /// The `claude` executable this account names through its "Claude executable" setting, or the one found on this Mac.
    /// `nil` when neither exists.
    static func executable(for account: AgentAccount, in environment: ProviderEnvironment) -> URL? {
        if let configured = account.setting(ProviderSettingKey.cliPath) {
            return environment.expandingTilde(configured)
        }
        return environment.processes.locate("claude")
    }
}
