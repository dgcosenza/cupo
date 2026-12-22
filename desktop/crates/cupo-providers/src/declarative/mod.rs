//! Schema-1 `DeclarativeProvider` embedding all 30 definitions directly from
//! `providers/definitions/*.json` at compile time.

pub mod evaluator;
pub mod format;
pub mod schema;

use async_trait::async_trait;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading, SnapshotSource,
};

use crate::env::{ProviderEnv, SecretString};
use crate::traits::UsageProvider;

pub use evaluator::{DeclarativeEvaluator, DeclarativeResult};
pub use schema::DeclarativeDefinition;

/// One shipped declarative definition and the identity Cupo assigns it.
#[derive(Debug, Clone, Copy)]
pub struct ShippedSpec {
    pub kind: ProviderKind,
    pub definition_id: &'static str,
    pub default_keychain_service: &'static str,
    pub definition_json: &'static str,
}

/// All 30 checked-in Schema-1 declarative provider definitions embedded directly from
/// `providers/definitions/*.json` so binaries are 100% self-contained.
pub const SHIPPED_SPECS: &[ShippedSpec] = &[
    ShippedSpec {
        kind: ProviderKind::Synthetic,
        definition_id: "synthetic",
        default_keychain_service: "Cupo Synthetic API key",
        definition_json: include_str!("../../../../../providers/definitions/synthetic.json"),
    },
    ShippedSpec {
        kind: ProviderKind::DeepInfra,
        definition_id: "deepinfra",
        default_keychain_service: "Cupo DeepInfra API key",
        definition_json: include_str!("../../../../../providers/definitions/deepinfra.json"),
    },
    ShippedSpec {
        kind: ProviderKind::StepFun,
        definition_id: "stepfun",
        default_keychain_service: "Cupo StepFun API key",
        definition_json: include_str!("../../../../../providers/definitions/stepfun.json"),
    },
    ShippedSpec {
        kind: ProviderKind::ResembleAi,
        definition_id: "resemble-ai",
        default_keychain_service: "Cupo Resemble AI API key",
        definition_json: include_str!("../../../../../providers/definitions/resemble-ai.json"),
    },
    ShippedSpec {
        kind: ProviderKind::VercelAiGateway,
        definition_id: "vercel-ai-gateway",
        default_keychain_service: "Cupo Vercel AI Gateway API key",
        definition_json: include_str!(
            "../../../../../providers/definitions/vercel-ai-gateway.json"
        ),
    },
    ShippedSpec {
        kind: ProviderKind::Zai,
        definition_id: "zai",
        default_keychain_service: "Cupo Z.AI API key",
        definition_json: include_str!("../../../../../providers/definitions/zai.json"),
    },
    ShippedSpec {
        kind: ProviderKind::Hyperbolic,
        definition_id: "hyperbolic",
        default_keychain_service: "Cupo Hyperbolic API key",
        definition_json: include_str!("../../../../../providers/definitions/hyperbolic.json"),
    },
    ShippedSpec {
        kind: ProviderKind::XaiPrepaidBalance,
        definition_id: "xai-prepaid-balance",
        default_keychain_service: "Cupo xAI management API key",
        definition_json: include_str!(
            "../../../../../providers/definitions/xai-prepaid-balance.json"
        ),
    },
    ShippedSpec {
        kind: ProviderKind::Novita,
        definition_id: "novita",
        default_keychain_service: "Cupo Novita AI API key",
        definition_json: include_str!("../../../../../providers/definitions/novita.json"),
    },
    ShippedSpec {
        kind: ProviderKind::AnthropicCostReport,
        definition_id: "anthropic-cost-report",
        default_keychain_service: "Cupo Anthropic Admin API key",
        definition_json: include_str!(
            "../../../../../providers/definitions/anthropic-cost-report.json"
        ),
    },
    ShippedSpec {
        kind: ProviderKind::Cartesia,
        definition_id: "cartesia",
        default_keychain_service: "Cupo Cartesia Admin API key",
        definition_json: include_str!("../../../../../providers/definitions/cartesia.json"),
    },
    ShippedSpec {
        kind: ProviderKind::Deepgram,
        definition_id: "deepgram",
        default_keychain_service: "Cupo Deepgram API key",
        definition_json: include_str!("../../../../../providers/definitions/deepgram.json"),
    },
    ShippedSpec {
        kind: ProviderKind::DeeplFree,
        definition_id: "deepl-free",
        default_keychain_service: "Cupo DeepL Free API key",
        definition_json: include_str!("../../../../../providers/definitions/deepl-free.json"),
    },
    ShippedSpec {
        kind: ProviderKind::DeeplPro,
        definition_id: "deepl-pro",
        default_keychain_service: "Cupo DeepL Pro API key",
        definition_json: include_str!("../../../../../providers/definitions/deepl-pro.json"),
    },
    ShippedSpec {
        kind: ProviderKind::DeepseekAccount,
        definition_id: "deepseek",
        default_keychain_service: "Cupo DeepSeek declarative API key",
        definition_json: include_str!("../../../../../providers/definitions/deepseek.json"),
    },
    ShippedSpec {
        kind: ProviderKind::ElevenLabs,
        definition_id: "elevenlabs",
        default_keychain_service: "Cupo ElevenLabs API key",
        definition_json: include_str!("../../../../../providers/definitions/elevenlabs.json"),
    },
    ShippedSpec {
        kind: ProviderKind::FeatherlessCredits,
        definition_id: "featherless-credits",
        default_keychain_service: "Cupo Featherless Admin API key",
        definition_json: include_str!(
            "../../../../../providers/definitions/featherless-credits.json"
        ),
    },
    ShippedSpec {
        kind: ProviderKind::Linkup,
        definition_id: "linkup",
        default_keychain_service: "Cupo Linkup API key",
        definition_json: include_str!("../../../../../providers/definitions/linkup.json"),
    },
    ShippedSpec {
        kind: ProviderKind::MistralSpendLimit,
        definition_id: "mistral-spend-limit",
        default_keychain_service: "Cupo Mistral Admin API key",
        definition_json: include_str!(
            "../../../../../providers/definitions/mistral-spend-limit.json"
        ),
    },
    ShippedSpec {
        kind: ProviderKind::MoonshotCn,
        definition_id: "moonshot-cn",
        default_keychain_service: "Cupo Moonshot China API key",
        definition_json: include_str!("../../../../../providers/definitions/moonshot-cn.json"),
    },
    ShippedSpec {
        kind: ProviderKind::MoonshotInternational,
        definition_id: "moonshot",
        default_keychain_service: "Cupo Moonshot international API key",
        definition_json: include_str!("../../../../../providers/definitions/moonshot.json"),
    },
    ShippedSpec {
        kind: ProviderKind::OpenRouterCredits,
        definition_id: "openrouter-credits",
        default_keychain_service: "Cupo OpenRouter management API key",
        definition_json: include_str!(
            "../../../../../providers/definitions/openrouter-credits.json"
        ),
    },
    ShippedSpec {
        kind: ProviderKind::OpenRouterKey,
        definition_id: "openrouter",
        default_keychain_service: "Cupo OpenRouter key-limit API key",
        definition_json: include_str!("../../../../../providers/definitions/openrouter.json"),
    },
    ShippedSpec {
        kind: ProviderKind::Poe,
        definition_id: "poe",
        default_keychain_service: "Cupo Poe API key",
        definition_json: include_str!("../../../../../providers/definitions/poe.json"),
    },
    ShippedSpec {
        kind: ProviderKind::Requesty,
        definition_id: "requesty",
        default_keychain_service: "Cupo Requesty Admin API key",
        definition_json: include_str!("../../../../../providers/definitions/requesty.json"),
    },
    ShippedSpec {
        kind: ProviderKind::RevAi,
        definition_id: "rev-ai",
        default_keychain_service: "Cupo Rev AI access token",
        definition_json: include_str!("../../../../../providers/definitions/rev-ai.json"),
    },
    ShippedSpec {
        kind: ProviderKind::SiliconFlowAccount,
        definition_id: "siliconflow",
        default_keychain_service: "Cupo SiliconFlow declarative API key",
        definition_json: include_str!("../../../../../providers/definitions/siliconflow.json"),
    },
    ShippedSpec {
        kind: ProviderKind::Tavily,
        definition_id: "tavily",
        default_keychain_service: "Cupo Tavily API key",
        definition_json: include_str!("../../../../../providers/definitions/tavily.json"),
    },
    ShippedSpec {
        kind: ProviderKind::Venice,
        definition_id: "venice",
        default_keychain_service: "Cupo Venice Admin API key",
        definition_json: include_str!("../../../../../providers/definitions/venice.json"),
    },
    ShippedSpec {
        kind: ProviderKind::ZhipuBigModel,
        definition_id: "zhipu-bigmodel",
        default_keychain_service: "Cupo Zhipu API key",
        definition_json: include_str!("../../../../../providers/definitions/zhipu-bigmodel.json"),
    },
];

/// Production `UsageProvider` interpreting one Schema-1 declarative definition.
#[derive(Debug, Clone)]
pub struct DeclarativeProvider {
    pub kind: ProviderKind,
    pub default_keychain_service: String,
    pub definition: DeclarativeDefinition,
}

impl DeclarativeProvider {
    pub fn from_spec(spec: &ShippedSpec) -> Result<Self, ProviderError> {
        let definition = DeclarativeDefinition::parse_str(spec.definition_json)?;
        Ok(Self {
            kind: spec.kind,
            default_keychain_service: spec.default_keychain_service.to_string(),
            definition,
        })
    }

    pub fn shipped_providers() -> Result<Vec<Self>, ProviderError> {
        SHIPPED_SPECS.iter().map(Self::from_spec).collect()
    }

    async fn read_secret(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<SecretString, ProviderError> {
        let service = account
            .setting(ProviderSettingKey::KEYCHAIN_SERVICE)
            .unwrap_or(&self.default_keychain_service);

        if let Some(secret) = env.secrets.get_secret(service, None).await? {
            let trimmed = secret.expose().trim();
            if !trimmed.is_empty() {
                return Ok(SecretString::new(trimmed));
            }
        }
        // Fallback to documented environment variables (e.g. for CLI usage).
        for env_name in &self.definition.credentials.secret.environment_names {
            if let Some(val) = env.env_var(env_name) {
                return Ok(SecretString::new(val.trim()));
            }
        }
        Err(ProviderError::NotInstalled(format!(
            "Add an API key to credential store service \"{service}\" to use this agent."
        )))
    }
}

#[async_trait]
impl UsageProvider for DeclarativeProvider {
    fn kind(&self) -> ProviderKind {
        self.kind
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env
            .secrets
            .has_secret(&self.default_keychain_service, None)
            .await
        {
            return DetectionResult::found("An API key was found in the credential store.");
        }
        for env_name in &self.definition.credentials.secret.environment_names {
            if env.env_var(env_name).is_some() {
                return DetectionResult::found(format!(
                    "An API key was found in environment variable {env_name}."
                ));
            }
        }
        DetectionResult::not_found("No API key was found in the credential store.")
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let secret = self.read_secret(account, env).await?;
        let result = DeclarativeEvaluator::read(
            &self.definition,
            &secret,
            &account.settings,
            env.http.as_ref(),
            env.now(),
        )
        .await?;
        Ok(ProviderReading {
            windows: result.windows,
            plan_name: result.plan_name,
            account_label: None,
            facts: result.facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}
