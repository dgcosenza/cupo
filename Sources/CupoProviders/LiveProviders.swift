import Foundation
import CupoCore

/// The providers shipped with Cupo.
public enum LiveProviders {
    /// A registry containing every built-in provider.
    public static func registry() -> ProviderRegistry {
        ProviderRegistry([
            ClaudeCodeProvider(),
            CodexProvider(),
            AntigravityProvider(),
            GeminiAppProvider(),
            GeminiCLIProvider(),
            GrokBuildProvider(),
            GrokBotProvider(),
            OpenCodeProvider(),
            GitHubCopilotProvider(),
            OpenRouterProvider(),
            DeepSeekProvider(),
            MoonshotProvider(),
            SiliconFlowProvider(),
            ManualProvider(),
        ])
    }

    /// The readers that count tokens in the session logs agents keep on this Mac.
    public static func tokenLogs() -> TokenLogRegistry {
        TokenLogRegistry([ClaudeCodeTokenLog(), CodexTokenLog()])
    }
}
