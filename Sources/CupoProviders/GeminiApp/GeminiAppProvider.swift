import Foundation
import CupoCore

/// The chat limits of the Gemini app. Google offers no way for another app to read them, so nothing is read or sent:
/// the user enters the windows from Gemini’s Usage Limits page, and they are reported with the same schedule as a
/// custom agent.
public struct GeminiAppProvider: UsageProvider {
    public let kind: ProviderKind = .geminiApp

    /// Creates the provider. It holds no state, so one instance serves every account.
    public init() {}

    /// Found when the Gemini app is installed in `/Applications` or in `~/Applications`. Offline: the app is not opened.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        let copies = [
            URL(fileURLWithPath: "/Applications/Gemini.app"),
            environment.home("Applications", "Gemini.app"),
        ]
        guard copies.contains(where: { environment.files.fileExists(at: $0) }) else {
            return .notFound(String(localized: "The Gemini app was not found on this Mac."))
        }
        return .found(String(localized: "The Gemini app is installed on this Mac."))
    }

    /// The windows entered for this agent, at the current time. Throws `ProviderError.unavailable` when none was added.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        try ManualUsageMapper.reading(for: account, now: environment.now())
    }
}
