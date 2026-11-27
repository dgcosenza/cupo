import Foundation
import CupoCore

/// The renewal procedure: the official CLI renews its own session, and Cupo reads the result from disk.
///
/// Cupo never refreshes the session itself. The refresh token rotates, so a refresh from Cupo would sign the user out of Grok Build.
enum GrokBuildRenewal {
    /// The CLI’s executable name, searched for when the account has no `cliPath` override.
    static let toolName = "grok"
    /// The CLI subcommand that renews the session as a side effect. Its output is never used.
    static let arguments = ["models"]
    /// Seconds the CLI gets before the runner kills it.
    static let timeout: TimeInterval = 30

    /// Runs the CLI once and returns the session that it left in `auth.json`.
    /// Throws `needsAuthentication` when the CLI cannot be found, or when the session is still expired afterwards.
    static func renew(account: AgentAccount, home: URL, in environment: ProviderEnvironment) async throws -> GrokBuildSession {
        guard let executable = toolURL(for: account, in: environment) else {
            throw ProviderError.needsAuthentication(GrokBuildMessage.sessionExpired)
        }
        // One auth.json, one renewal at a time: the CLI rotates the refresh token when it runs.
        let key = "grok:" + home.standardizedFileURL.path
        return try await CredentialRenewalGate.shared.withLock(key) {
            do {
                // The output, the exit code and any failure are not used: the session on disk alone shows whether it renewed.
                _ = try await environment.processes.run(executable: executable, arguments: arguments, stdin: nil, timeout: timeout)
            } catch let error as CancellationError {
                // A cancelled task is not a failed renewal, so the cancellation is passed on.
                throw error
            } catch {
                // Ignored on purpose, see above.
            }
            if let session = try? GrokBuildCredentials.readSession(home: home, in: environment),
               !GrokBuildCredentials.isExpired(session, at: environment.now()) {
                return session
            }
            throw ProviderError.needsAuthentication(GrokBuildMessage.sessionExpired)
        }
    }

    /// The `cliPath` override with `~` expanded, or else the located `grok`. `nil` when neither is available.
    static func toolURL(for account: AgentAccount, in environment: ProviderEnvironment) -> URL? {
        if let override = account.setting(ProviderSettingKey.cliPath) {
            return environment.expandingTilde(override)
        }
        return environment.processes.locate(toolName)
    }
}
