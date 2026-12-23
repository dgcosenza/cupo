//! Built-in providers registry (`LiveProviders`).

pub mod antigravity;
pub mod balance_apis;
pub mod claude_code;
pub mod codex;
pub mod gemini_cli;
pub mod github_copilot;
pub mod grok_build;
pub mod manual;
pub mod muse_code;
pub mod opencode;

use std::sync::Arc;

use cupo_core::tokens::TokenLogRegistry;

use crate::declarative::DeclarativeProvider;
use crate::traits::{ProviderRegistry, UsageProvider};

pub use antigravity::AntigravityProvider;
pub use balance_apis::{
    DeepSeekProvider, MoonshotProvider, OpenRouterProvider, SiliconFlowProvider,
};
pub use claude_code::ClaudeCodeProvider;
pub use codex::CodexProvider;
pub use gemini_cli::GeminiCliProvider;
pub use github_copilot::GitHubCopilotProvider;
pub use grok_build::{GrokBotProvider, GrokBuildProvider};
pub use manual::{GeminiAppProvider, ManualProvider};
pub use muse_code::MuseCodeProvider;
pub use opencode::OpenCodeProvider;

/// Shipped providers & token-log readers (45 total providers: 15 handwritten + 30 declarative).
pub struct LiveProviders;

impl LiveProviders {
    pub fn registry() -> ProviderRegistry {
        let mut providers: Vec<Arc<dyn UsageProvider>> = vec![
            Arc::new(ClaudeCodeProvider),
            Arc::new(CodexProvider),
            Arc::new(AntigravityProvider),
            Arc::new(GeminiAppProvider),
            Arc::new(GeminiCliProvider),
            Arc::new(GrokBuildProvider),
            Arc::new(GrokBotProvider),
            Arc::new(OpenCodeProvider),
            Arc::new(GitHubCopilotProvider),
            Arc::new(MuseCodeProvider),
            Arc::new(OpenRouterProvider),
            Arc::new(DeepSeekProvider),
            Arc::new(MoonshotProvider),
            Arc::new(SiliconFlowProvider),
        ];

        if let Ok(decl) = DeclarativeProvider::shipped_providers() {
            for p in decl {
                providers.push(Arc::new(p));
            }
        }

        providers.push(Arc::new(ManualProvider));
        ProviderRegistry::new(providers)
    }

    pub fn token_logs() -> TokenLogRegistry {
        TokenLogRegistry::builtin()
    }
}
