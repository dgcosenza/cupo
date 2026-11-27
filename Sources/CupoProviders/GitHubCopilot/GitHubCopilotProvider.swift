import Foundation
import CupoCore

/// GitHub Copilot's monthly allowances, read from GitHub with the sign-in of the GitHub CLI (`gh`). Cupo asks `gh` for the
/// token of the account it is signed in to, uses it for one request and keeps it nowhere else.
public struct GitHubCopilotProvider: UsageProvider {
    /// The agent kind this provider reads: `gitHubCopilot`.
    public let kind: ProviderKind = .gitHubCopilot

    /// Creates the provider. It holds no state, so one instance serves every account.
    public init() {}

    /// Found when the GitHub CLI is installed. Nothing is run and nothing is requested: the check only looks for `gh`.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        if environment.processes.locate(GitHubCopilotToken.toolName) != nil {
            return .found(GitHubCopilotMessage.detected)
        }
        return .notFound(GitHubCopilotMessage.notInstalled)
    }

    /// Reads the account’s allowances. Throws `ProviderError` for every failure; a cancelled task is rethrown unchanged.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        do {
            let token = try await GitHubCopilotToken.read(for: account, in: environment)
            let response = try await GitHubCopilotRequest.send(token: token, in: environment)
            return try GitHubCopilotRequest.reading(for: response, now: environment.now())
        } catch let error as ProviderError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Each stage promises to throw only ProviderError or cancellation; this keeps the promise if one breaks it.
            throw ProviderError.invalidResponse(GitHubCopilotMessage.unreadable)
        }
    }
}
