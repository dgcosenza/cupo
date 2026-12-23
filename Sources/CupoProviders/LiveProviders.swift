import Foundation
import CupoCore

/// The providers shipped with Cupo.
public enum LiveProviders {
    /// A registry containing every built-in provider.
    public static func registry() -> ProviderRegistry {
        var providers: [any UsageProvider] = [
            ClaudeCodeProvider(),
            CodexProvider(),
            AntigravityProvider(),
            GeminiAppProvider(),
            GeminiCLIProvider(),
            GrokBuildProvider(),
            GrokBotProvider(),
            OpenCodeProvider(),
            GitHubCopilotProvider(),
            MuseCodeProvider(),
            OpenRouterProvider(),
            DeepSeekProvider(),
            MoonshotProvider(),
            SiliconFlowProvider(),
        ]
        providers.append(contentsOf: DeclarativeProvider.shippedProvidersSafe())
        providers.append(ManualProvider())
        return ProviderRegistry(providers)
    }

    /// The readers that count tokens in the session logs agents keep on this Mac.
    public static func tokenLogs() -> TokenLogRegistry {
        TokenLogRegistry([ClaudeCodeTokenLog(), CodexTokenLog()])
    }
}
