import Foundation
import CupoCore

/// Reads the credit usage of the current Grok Build billing period from the Grok CLI’s billing service. An expired session is renewed only by the official CLI.
public struct GrokBuildProvider: UsageProvider {
    /// The agent kind this provider reads.
    public let kind: ProviderKind = .grokBuild

    /// Creates the provider. It holds no state.
    public init() {}

    /// Checks that `auth.json` exists in the default Grok home. The file is not read, and no request or tool is run.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        let file = GrokBuildCredentials.defaultHomeDirectory(in: environment).appendingPathComponent("auth.json")
        if environment.files.fileExists(at: file) {
            return .found(GrokBuildMessage.detected)
        }
        return .notFound(GrokBuildMessage.notSignedIn)
    }

    /// Reads the account’s billing document and maps it to its billing-period window.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        try await GrokBuildFetch.fetch(for: account, in: environment)
    }
}
