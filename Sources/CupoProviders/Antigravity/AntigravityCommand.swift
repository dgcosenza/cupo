import Foundation
import CupoCore

/// How Cupo finds the Antigravity CLI and runs its `/usage` query.
enum AntigravityCommand {
    /// The executable searched for when the account has no `cliPath` override.
    static let toolName = "agy"
    /// Print mode answers `/usage` without starting an agent turn, so no quota is spent. Stdin is not used.
    static let arguments = ["-p", "/usage", "--output-format", "json"]
    /// Seconds the CLI gets to answer before the runner kills it.
    static let timeout: TimeInterval = 45

    /// The account’s `cliPath` override, with `~` expanded, or else the located `agy`. Throws `notInstalled` when there is neither.
    static func executable(for account: AgentAccount, in environment: ProviderEnvironment) throws -> URL {
        if let override = account.setting(ProviderSettingKey.cliPath) {
            return environment.expandingTilde(override)
        }
        guard let located = environment.processes.locate(toolName) else {
            throw ProviderError.notInstalled(AntigravityMessages.notInstalled)
        }
        return located
    }

    /// Runs the usage query once and returns what the CLI printed.
    ///
    /// A tool that cannot start is `notInstalled`. A timeout is a transport failure, so it is `network` with the
    /// provider’s temporarily-unavailable sentence. Any other failure is an answer Cupo cannot read, and a cancelled
    /// task is rethrown unchanged so it is not recorded as a provider failure.
    static func run(_ executable: URL, in environment: ProviderEnvironment) async throws -> ProcessOutput {
        do {
            return try await environment.processes.run(
                executable: executable,
                arguments: arguments,
                stdin: nil,
                timeout: timeout
            )
        } catch let error as ProviderError {
            switch error {
            case .notInstalled:
                throw ProviderError.notInstalled(AntigravityMessages.notInstalled)
            case .network:
                throw ProviderError.network(AntigravityMessages.temporarilyUnavailable)
            default:
                throw ProviderError.invalidResponse(AntigravityMessages.unreadable)
            }
        } catch let error as CancellationError {
            throw error
        } catch {
            throw ProviderError.invalidResponse(AntigravityMessages.unreadable)
        }
    }
}
