import Foundation
import CupoCore

/// Asks the official Codex CLI for the rate limits. The CLI renews its own session while it answers, so Cupo never
/// refreshes a token itself. Used only after the usage endpoint rejects the session with HTTP 401 or 403.
enum CodexCLIBridge {
    /// Seconds the CLI gets to answer before the bridge gives up.
    static let timeout: TimeInterval = 30
    /// Starts a program with a changed environment. Found at its fixed system path, never through the search path.
    static let envExecutable = URL(fileURLWithPath: "/usr/bin/env")

    /// The reading the CLI gives, or the error that says why it could not give one.
    static func reading(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let cli = try executableURL(for: account, in: environment)
        let launch = invocation(for: account, cli: cli, in: environment)
        // /usr/bin/env starts without complaint and then exits when the program it names is missing, so a missing CLI
        // is checked here. It counts as missing, the same answer the default home gets from a CLI that cannot be started.
        if launch.executable == envExecutable, !environment.files.fileExists(at: cli) {
            throw ProviderError.needsAuthentication(CodexMessage.sessionExpired)
        }
        // The app server renews and saves the profile it was started with. One renewal at a time per profile keeps two
        // runs from rotating the same refresh token and signing the person out.
        let profile = secondProfileHome(for: account, in: environment)?.standardizedFileURL.path
            ?? environment.home(".codex").standardizedFileURL.path
        let lines: [String]
        do {
            lines = try await CredentialRenewalGate.shared.withLock("codex:" + profile) {
                try await environment.processes.converse(
                    executable: launch.executable,
                    arguments: launch.arguments,
                    stdinLines: CodexAppServerMapper.requestLines,
                    timeout: timeout,
                    isComplete: { CodexAppServerMapper.isReplyLine($0) }
                )
            }
        } catch ProviderError.notInstalled(_) {
            // A CLI that cannot be started cannot renew the session either, so it counts as missing.
            throw ProviderError.needsAuthentication(CodexMessage.sessionExpired)
        }
        guard let reply = CodexAppServerMapper.reply(in: lines) else {
            throw ProviderError.network(CodexMessage.bridgeSilent)
        }
        return try CodexAppServerMapper.reading(from: reply, now: environment.now())
    }

    /// The program and arguments that start the CLI for `account`.
    ///
    /// The CLI reads only the home it is started with, so the two kinds of profile are started differently. The default
    /// home runs `cli` directly. A second profile runs `/usr/bin/env` with `CODEX_HOME` set to that profile’s home, which
    /// makes the CLI read and renew that profile for this one run. Neither form can serve the other profile.
    static func invocation(
        for account: AgentAccount,
        cli: URL,
        in environment: ProviderEnvironment
    ) -> (executable: URL, arguments: [String]) {
        guard let home = secondProfileHome(for: account, in: environment) else {
            return (cli, ["app-server"])
        }
        return (envExecutable, ["CODEX_HOME=\(home.path)", cli.standardizedFileURL.path, "app-server"])
    }

    /// The absolute home of a second profile, or `nil` when the account uses the default home. A `homePath` that names the
    /// default directory, written any other way, still counts as the default.
    private static func secondProfileHome(for account: AgentAccount, in environment: ProviderEnvironment) -> URL? {
        guard let override = account.setting(ProviderSettingKey.homePath) else {
            return nil
        }
        let home = environment.expandingTilde(override).standardizedFileURL
        return home.path == environment.home(".codex").standardizedFileURL.path ? nil : home
    }

    /// The `cliPath` override when it is set, otherwise the `codex` executable found on this Mac.
    private static func executableURL(for account: AgentAccount, in environment: ProviderEnvironment) throws -> URL {
        if let path = account.setting(ProviderSettingKey.cliPath) {
            return environment.expandingTilde(path)
        }
        guard let located = environment.processes.locate("codex") else {
            throw ProviderError.needsAuthentication(CodexMessage.sessionExpired)
        }
        return located
    }
}
