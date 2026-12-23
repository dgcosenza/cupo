//! Static provider catalog (45 providers) and hand-tracked agent template catalog (11 templates).

use std::sync::OnceLock;

use serde::{Deserialize, Serialize};

use crate::models::{ProviderKind, WindowKind};

/// One user-editable override of a provider's data source.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderSettingField {
    pub key: &'static str,
    pub label: &'static str,
    pub placeholder: &'static str,
    pub help: &'static str,
}

/// Optional vendor mark rendered as a vector icon.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AgentMark {
    #[serde(rename = "xAI")]
    Xai,
    #[serde(rename = "metaMuse")]
    MetaMuse,
}

/// Setting keys understood by built-in and declarative providers.
pub struct ProviderSettingKey;

impl ProviderSettingKey {
    pub const HOME_PATH: &'static str = "homePath";
    pub const CLI_PATH: &'static str = "cliPath";
    pub const KEYCHAIN_SERVICE: &'static str = "keychainService";
    pub const CREDENTIALS_PATH: &'static str = "credentialsPath";
    pub const SUPPORT_PATH: &'static str = "supportPath";
    pub const DATABASE_PATH: &'static str = "databasePath";
    pub const KEYS_FILE_PATH: &'static str = "keysFilePath";
    pub const DAILY_TOKEN_BUDGET: &'static str = "dailyTokenBudget";
    pub const WEEKLY_TOKEN_BUDGET: &'static str = "weeklyTokenBudget";
    pub const TEMPLATE_ID: &'static str = "templateID";
    pub const TEAM_ID: &'static str = "teamId";
    pub const PROJECT_ID: &'static str = "projectId";
    pub const CONFIG_DIR: &'static str = "configDir";
    pub const BINARY_PATH: &'static str = "binaryPath";
    pub const PLAN_NAME: &'static str = "planName";
}

/// Static description of a provider.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderDescriptor {
    pub kind: ProviderKind,
    pub display_name: &'static str,
    pub vendor: &'static str,
    pub summary: &'static str,
    pub window_summary: &'static str,
    pub fallback_symbol: &'static str,
    pub mark: Option<AgentMark>,
    pub tint_hex: &'static str,
    pub data_source_note: &'static str,
    pub sign_in_hint: &'static str,
    pub usage_page_url: Option<&'static str>,
    pub settings_fields: Vec<ProviderSettingField>,
    pub windows_note: &'static str,
    pub is_manually_tracked: bool,
    pub definition_id: Option<&'static str>,
}

fn keychain_field(placeholder: &'static str, help: &'static str) -> ProviderSettingField {
    ProviderSettingField {
        key: ProviderSettingKey::KEYCHAIN_SERVICE,
        label: "Credential store key",
        placeholder,
        help,
    }
}

/// Complete provider catalog matching macOS `ProviderCatalog` + `DeclarativeCatalogAdditions`.
pub struct ProviderCatalog;

impl ProviderCatalog {
    pub fn all() -> &'static [ProviderDescriptor] {
        static ALL: OnceLock<Vec<ProviderDescriptor>> = OnceLock::new();
        ALL.get_or_init(build_catalog)
    }

    pub fn descriptor(kind: ProviderKind) -> &'static ProviderDescriptor {
        Self::all()
            .iter()
            .find(|d| d.kind == kind)
            .expect("ProviderCatalog covers every ProviderKind")
    }
}

#[allow(clippy::too_many_lines)]
fn build_catalog() -> Vec<ProviderDescriptor> {
    let mut list = vec![
        ProviderDescriptor {
            kind: ProviderKind::ClaudeCode,
            display_name: "Claude Code",
            vendor: "Anthropic",
            summary: "5-hour session and weekly limits of your Claude plan.",
            window_summary: "5-hour · Weekly",
            fallback_symbol: "staroflife.fill",
            mark: None,
            tint_hex: "#D97757",
            data_source_note: "Reads the Claude Code sign-in from the credential store or ~/.claude/.credentials.json and asks api.anthropic.com for your current usage. The token is used in memory only and is never stored or logged.",
            sign_in_hint: "Open Claude Code (or run `claude`) to sign in again.",
            usage_page_url: Some("https://claude.ai/settings/usage"),
            settings_fields: vec![
                keychain_field("Claude Code-credentials", "Name of the credential entry that holds the Claude Code sign-in."),
                ProviderSettingField {
                    key: ProviderSettingKey::CREDENTIALS_PATH,
                    label: "Credentials file",
                    placeholder: "~/.claude/.credentials.json",
                    help: "Optional path to a .credentials.json file to read instead of the credential store.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::CLI_PATH,
                    label: "Claude executable",
                    placeholder: "Detected automatically",
                    help: "Path to the `claude` executable used to renew an expired session.",
                },
            ],
            windows_note: "The 5-hour window starts with your first request after the previous one has ended, and resets five hours later. The weekly limit resets at a fixed time each week.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::Codex,
            display_name: "Codex",
            vendor: "OpenAI",
            summary: "5-hour and weekly limits of your ChatGPT plan in Codex.",
            window_summary: "5-hour · Weekly",
            fallback_symbol: "chevron.left.forwardslash.chevron.right",
            mark: None,
            tint_hex: "#10A37F",
            data_source_note: "Reads the Codex sign-in from ~/.codex/auth.json and asks chatgpt.com for your Codex rate limits. If the session has expired, Cupo asks the Codex CLI itself for the numbers so the CLI renews its own session.",
            sign_in_hint: "Run `codex login` to sign in again.",
            usage_page_url: Some("https://chatgpt.com/codex/settings/usage"),
            settings_fields: vec![
                ProviderSettingField {
                    key: ProviderSettingKey::HOME_PATH,
                    label: "Codex home",
                    placeholder: "~/.codex",
                    help: "Directory that contains auth.json. Use this to track a second Codex profile.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::CLI_PATH,
                    label: "Codex executable",
                    placeholder: "Detected automatically",
                    help: "Path to the `codex` executable used when the stored session has expired.",
                },
            ],
            windows_note: "The 5-hour window starts with your first request after the previous one has ended, and resets five hours later. The weekly limit runs for seven days from its own start.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::Antigravity,
            display_name: "Antigravity",
            vendor: "Google",
            summary: "5-hour and weekly limits for Google's Gemini agents and for the Claude and GPT agents it also runs.",
            window_summary: "5-hour · Weekly — Gemini agents, Claude and GPT agents",
            fallback_symbol: "atom",
            mark: None,
            tint_hex: "#6C5CE7",
            data_source_note: "Runs the official Antigravity CLI (`agy -p \"/usage\" --output-format json`), which reports your quota without starting an agent turn or spending quota.",
            sign_in_hint: "Open Antigravity or run `agy` to sign in again.",
            usage_page_url: None,
            settings_fields: vec![ProviderSettingField {
                key: ProviderSettingKey::CLI_PATH,
                label: "Antigravity CLI",
                placeholder: "Detected automatically",
                help: "Path to the `agy` executable.",
            }],
            windows_note: "Antigravity runs Google's own agents and third-party agents and limits them separately.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::GeminiApp,
            display_name: "Gemini",
            vendor: "Google",
            summary: "Auto-detects live Gemini quota via Google OAuth / Code Assist or Antigravity CLI, falling back to manual entry only when unauthenticated.",
            window_summary: "5-hour · Daily · Weekly",
            fallback_symbol: "sparkle",
            mark: None,
            tint_hex: "#4E8DF5",
            data_source_note: "Automatically reads live Gemini quota from ~/.gemini/oauth_creds.json (Google Cloud Code Assist) or the Antigravity CLI (`agy`) in memory only. Falls back to manual entry only when no authenticated Google/Gemini session is present.",
            sign_in_hint: "Run `gemini` or `agy` to sign in with Google, or enter your usage manually.",
            usage_page_url: Some("https://gemini.google.com/usage"),
            settings_fields: vec![
                ProviderSettingField {
                    key: ProviderSettingKey::HOME_PATH,
                    label: "Gemini home",
                    placeholder: "~/.gemini",
                    help: "Optional directory containing oauth_creds.json for automatic Google Code Assist quota.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::CLI_PATH,
                    label: "Gemini / Antigravity CLI",
                    placeholder: "Detected automatically",
                    help: "Optional path to `gemini` or `agy` executable for automatic quota detection.",
                },
            ],
            windows_note: "Shows live per-model daily quota from Google Code Assist or 5-hour/weekly Gemini windows from Antigravity, with manual tracking available when unauthenticated.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::GeminiCli,
            display_name: "Gemini CLI",
            vendor: "Google",
            summary: "Per-model quota of Gemini CLI when signed in with a Google account.",
            window_summary: "Per-model quota",
            fallback_symbol: "terminal.fill",
            mark: None,
            tint_hex: "#1A73E8",
            data_source_note: "Reads the Gemini CLI sign-in from ~/.gemini/oauth_creds.json, renews the short-lived Google access token in memory, and asks Google's Code Assist service for your per-model quota.",
            sign_in_hint: "Run `gemini` and sign in with Google.",
            usage_page_url: None,
            settings_fields: vec![
                ProviderSettingField {
                    key: ProviderSettingKey::HOME_PATH,
                    label: "Gemini home",
                    placeholder: "~/.gemini",
                    help: "Directory that contains oauth_creds.json.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::CLI_PATH,
                    label: "Gemini executable",
                    placeholder: "Detected automatically",
                    help: "Path to the `gemini` executable.",
                },
            ],
            windows_note: "Each model has its own request quota. Models that share a quota are shown together.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::GrokBuild,
            display_name: "Grok Build",
            vendor: "xAI",
            summary: "Weekly credit usage of your Grok plan.",
            window_summary: "Weekly",
            fallback_symbol: "hammer.fill",
            mark: Some(AgentMark::Xai),
            tint_hex: "#475569",
            data_source_note: "Reads the Grok CLI sign-in from ~/.grok/auth.json and asks cli-chat-proxy.grok.com for your weekly credit usage.",
            sign_in_hint: "Run `grok login` to sign in again.",
            usage_page_url: None,
            settings_fields: vec![
                ProviderSettingField {
                    key: ProviderSettingKey::HOME_PATH,
                    label: "Grok home",
                    placeholder: "~/.grok",
                    help: "Directory that contains auth.json.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::CLI_PATH,
                    label: "Grok executable",
                    placeholder: "Detected automatically",
                    help: "Path to the `grok` executable used to renew an expired session.",
                },
            ],
            windows_note: "Grok meters usage as credits over a weekly period that all Grok products draw from.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::GrokBot,
            display_name: "Grok Bot",
            vendor: "xAI",
            summary: "Weekly usage as last reported by the Grok Bot app.",
            window_summary: "Weekly",
            fallback_symbol: "cpu",
            mark: None,
            tint_hex: "#0F766E",
            data_source_note: "Reads the local weekly-usage cache kept by the Grok Bot app. No network request is made.",
            sign_in_hint: "Open Grok Bot and sign in.",
            usage_page_url: None,
            settings_fields: vec![ProviderSettingField {
                key: ProviderSettingKey::SUPPORT_PATH,
                label: "Grok Bot data folder",
                placeholder: "Grok Bot support directory",
                help: "Folder where the Grok Bot app stores its data.",
            }],
            windows_note: "Grok Bot reports one weekly allowance and the time it resets.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::OpenCode,
            display_name: "OpenCode",
            vendor: "OpenCode",
            summary: "Tokens and cost recorded by OpenCode, the allowance of its OpenRouter key, and your own budgets.",
            window_summary: "Usage · Provider allowance · Budgets",
            fallback_symbol: "curlybraces",
            mark: None,
            tint_hex: "#6B7280",
            data_source_note: "Reads token counts and cost from OpenCode's SQLite database read-only, plus optional OpenRouter allowance.",
            sign_in_hint: "Run `opencode` once so that it creates its database.",
            usage_page_url: None,
            settings_fields: vec![
                ProviderSettingField {
                    key: ProviderSettingKey::DAILY_TOKEN_BUDGET,
                    label: "Daily token budget",
                    placeholder: "None",
                    help: "Optional token budget per day, such as 5M or 250k.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::WEEKLY_TOKEN_BUDGET,
                    label: "Weekly token budget",
                    placeholder: "None",
                    help: "Optional token budget per week, such as 100M.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::DATABASE_PATH,
                    label: "OpenCode database",
                    placeholder: "~/.local/share/opencode/opencode.db",
                    help: "Path to OpenCode's SQLite database file.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::KEYS_FILE_PATH,
                    label: "Provider keys file",
                    placeholder: "~/.config/opencode/keys.env",
                    help: "Optional env-style file holding OPENROUTER_API_KEY.",
                },
            ],
            windows_note: "OpenCode sets no usage windows of its own; Cupo reports local totals, optional OpenRouter allowance, and your budgets.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::GitHubCopilot,
            display_name: "GitHub Copilot",
            vendor: "GitHub",
            summary: "Monthly allowances for chat, completions and premium requests.",
            window_summary: "Monthly",
            fallback_symbol: "chevron.left.forwardslash.chevron.right",
            mark: None,
            tint_hex: "#6E40C9",
            data_source_note: "Asks the GitHub CLI (`gh auth token`) for your token and queries api.github.com in memory only.",
            sign_in_hint: "Install the GitHub CLI and run `gh auth login`.",
            usage_page_url: Some("https://github.com/settings/copilot"),
            settings_fields: vec![ProviderSettingField {
                key: ProviderSettingKey::CLI_PATH,
                label: "GitHub CLI",
                placeholder: "gh",
                help: "Path to the `gh` command.",
            }],
            windows_note: "Copilot's allowances renew at the start of each month (UTC).",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::MuseCode,
            display_name: "Muse Code",
            vendor: "Meta",
            summary: "5-hour and weekly limits of your Meta Muse Code plan.",
            window_summary: "5-hour · Weekly",
            fallback_symbol: "sparkles",
            mark: Some(AgentMark::MetaMuse),
            tint_hex: "#0668E1",
            data_source_note: "Reads your `muse login` device-code session from ~/.config/muse (or %APPDATA%\\muse), the OS credential store (`ai.meta.dev.credentials`), or environment variables and queries api.meta.ai in memory only. Falls back to `muse usage`, local session logs, or manual tracking when signed out.",
            sign_in_hint: "Run `muse login` to sign in with a device-code session (`dca:` token), or track usage manually until signed in.",
            usage_page_url: Some("https://dev.meta.ai"),
            settings_fields: vec![
                ProviderSettingField {
                    key: ProviderSettingKey::CONFIG_DIR,
                    label: "Muse config directory",
                    placeholder: "~/.config/muse",
                    help: "Optional directory containing auth.json, credentials.json, or settings.json.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::BINARY_PATH,
                    label: "Muse executable",
                    placeholder: "Detected automatically",
                    help: "Optional path to the `muse` CLI executable.",
                },
                ProviderSettingField {
                    key: ProviderSettingKey::PLAN_NAME,
                    label: "Plan (optional)",
                    placeholder: "Everyday, High, Power, Maximum, Contributor, Free",
                    help: "Optional plan name shown during manual tracking; live sign-in overrides this automatically.",
                },
            ],
            windows_note: "Muse Code meters usage over a rolling 5-hour window and optional weekly limits. When signed out, you can track usage manually and Cupo upgrades automatically as soon as you run `muse login`.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::OpenRouter,
            display_name: "OpenRouter",
            vendor: "OpenRouter",
            summary: "Experimental. Spending limit, usage and credit of an OpenRouter API key.",
            window_summary: "Key limit",
            fallback_symbol: "key",
            mark: None,
            tint_hex: "#6366F1",
            data_source_note: "Experimental. Reads an OpenRouter API key from the OS credential store and queries openrouter.ai in memory only.",
            sign_in_hint: "Save an OpenRouter API key in the credential store to use this agent.",
            usage_page_url: Some("https://openrouter.ai/settings/credits"),
            settings_fields: vec![keychain_field("Cupo OpenRouter API key", "Credential store entry holding your OpenRouter API key.")],
            windows_note: "The key's spending limit becomes a window when set; credit and usage are shown as facts.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::DeepSeek,
            display_name: "DeepSeek",
            vendor: "DeepSeek",
            summary: "Experimental. Balance of a DeepSeek API account.",
            window_summary: "Balance",
            fallback_symbol: "cpu",
            mark: None,
            tint_hex: "#2563EB",
            data_source_note: "Experimental. Reads a DeepSeek API key from the OS credential store and asks api.deepseek.com for the account balance.",
            sign_in_hint: "Save a DeepSeek API key in the credential store to use this agent.",
            usage_page_url: Some("https://platform.deepseek.com/"),
            settings_fields: vec![keychain_field("Cupo DeepSeek API key", "Credential store entry holding your DeepSeek API key.")],
            windows_note: "Account balance is shown as facts.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::Moonshot,
            display_name: "Moonshot AI",
            vendor: "Moonshot AI",
            summary: "Experimental. Balance of your Moonshot AI (Kimi platform) account.",
            window_summary: "Balance",
            fallback_symbol: "moon.stars.fill",
            mark: None,
            tint_hex: "#1E293B",
            data_source_note: "Experimental. Reads a Moonshot API key from the OS credential store and asks api.moonshot.ai for your account balance.",
            sign_in_hint: "Add a Moonshot API key to the credential store.",
            usage_page_url: Some("https://platform.moonshot.ai/"),
            settings_fields: vec![keychain_field("Cupo Moonshot API key", "Credential store entry holding your Moonshot API key.")],
            windows_note: "Shows available, voucher and cash balances and flags attention when available balance is not positive.",
            is_manually_tracked: false,
            definition_id: None,
        },
        ProviderDescriptor {
            kind: ProviderKind::SiliconFlow,
            display_name: "SiliconFlow",
            vendor: "SiliconFlow",
            summary: "Experimental. Balance and account status of your SiliconFlow account.",
            window_summary: "Balance",
            fallback_symbol: "drop.fill",
            mark: None,
            tint_hex: "#7C3AED",
            data_source_note: "Experimental. Reads a SiliconFlow API key from the OS credential store and asks api.siliconflow.com for account info.",
            sign_in_hint: "Add a SiliconFlow API key to the credential store.",
            usage_page_url: Some("https://cloud.siliconflow.com/"),
            settings_fields: vec![keychain_field("Cupo SiliconFlow API key", "Credential store entry holding your SiliconFlow API key.")],
            windows_note: "Shows balance facts and flags attention when account status is not normal.",
            is_manually_tracked: false,
            definition_id: None,
        },
    ];

    type ExtraSettingSpec<'a> = (&'a str, &'a str, &'a str, &'a str);
    type DeclarativeRow<'a> = (
        ProviderKind,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        Option<&'a str>,
        &'a str,
        Option<ExtraSettingSpec<'a>>,
    );

    // 30 shipped declarative providers in exact macOS catalog order.
    let declarative_specs: &[DeclarativeRow<'static>] = &[
        (ProviderKind::Synthetic, "synthetic", "Synthetic", "Synthetic", "Experimental. Subscription quota and renewal time reported by the Synthetic API.", "Quota", "square.stack.3d.up", "#374151", None, "Cupo Synthetic API key", None),
        (ProviderKind::DeepInfra, "deepinfra", "DeepInfra balance", "DeepInfra", "Experimental. Funds ready to spend and recent usage on a DeepInfra account.", "Balance", "creditcard", "#0F6FFF", None, "Cupo DeepInfra API key", None),
        (ProviderKind::StepFun, "stepfun", "StepFun", "StepFun", "Experimental. Available balance and account totals on a StepFun account.", "Balance", "creditcard", "#374151", None, "Cupo StepFun API key", None),
        (ProviderKind::ResembleAi, "resemble-ai", "Resemble AI", "Resemble AI", "Experimental. Wallet balances of a Resemble AI team account, in dollars.", "Balance", "speaker.wave.2", "#9A3412", None, "Cupo Resemble AI API key", None),
        (ProviderKind::VercelAiGateway, "vercel-ai-gateway", "Vercel AI Gateway", "Vercel", "Experimental. AI Gateway credits left and used for a Vercel team.", "Credits", "triangle", "#111111", Some("https://vercel.com/dashboard"), "Cupo Vercel AI Gateway API key", None),
        (ProviderKind::Zai, "zai", "Z.AI GLM Coding Plan", "Z.AI", "Experimental. Token usage of a personal GLM Coding Plan in the current five-hour window.", "5-hour", "sparkles", "#4F46E5", None, "Cupo Z.AI API key", None),
        (ProviderKind::Hyperbolic, "hyperbolic", "Hyperbolic credit balance", "Hyperbolic", "Experimental. Credit balance of a Hyperbolic account, in dollars.", "Balance", "creditcard", "#0EA5E9", None, "Cupo Hyperbolic API key", None),
        (ProviderKind::XaiPrepaidBalance, "xai-prepaid-balance", "xAI prepaid credit", "xAI", "Experimental. Prepaid API credit left on one xAI team, read with a management key.", "Balance", "creditcard", "#111111", Some("https://console.x.ai/team/default/billing"), "Cupo xAI management API key", Some((ProviderSettingKey::TEAM_ID, "Team ID", "team-id", "The ID of the xAI team whose prepaid credit is read."))),
        (ProviderKind::Novita, "novita", "Novita AI balance", "Novita AI", "Experimental. Credit balance, top-up balance, credit limit and amount owed on a Novita AI account.", "Balance", "creditcard", "#4F46E5", None, "Cupo Novita AI API key", None),
        (ProviderKind::AnthropicCostReport, "anthropic-cost-report", "Anthropic API cost this month", "Anthropic", "Experimental. What the organization's Claude API usage cost in the current UTC month, from the Admin API cost report.", "Balance", "dollarsign.circle", "#CC785C", Some("https://platform.claude.com/cost"), "Cupo Anthropic Admin API key", None),
        (ProviderKind::Cartesia, "cartesia", "Cartesia", "Cartesia", "Experimental. Credits consumed through the Cartesia API in the current UTC month, from the admin usage endpoint.", "Balance", "waveform", "#4C1D95", Some("https://play.cartesia.ai/usage"), "Cupo Cartesia Admin API key", None),
        (ProviderKind::Deepgram, "deepgram", "Deepgram", "Deepgram", "Experimental. First outstanding balance of one Deepgram project.", "Balance", "mic", "#1F2937", Some("https://console.deepgram.com"), "Cupo Deepgram API key", Some((ProviderSettingKey::PROJECT_ID, "Project ID", "project_id of the project", "The project_id of the Deepgram project whose balance is shown."))),
        (ProviderKind::DeeplFree, "deepl-free", "DeepL API Free", "DeepL", "Experimental. Characters translated in the current monthly usage period, against the character limit of the DeepL API Free plan.", "Monthly", "translate", "#1F3A5A", Some("https://www.deepl.com/your-account/usage"), "Cupo DeepL Free API key", None),
        (ProviderKind::DeeplPro, "deepl-pro", "DeepL API Pro", "DeepL", "Experimental. Characters used in the current billing period of the DeepL API Pro plan.", "Balance", "translate", "#1F3A5A", Some("https://www.deepl.com/your-account/usage"), "Cupo DeepL Pro API key", None),
        (ProviderKind::DeepseekAccount, "deepseek", "DeepSeek API balance", "DeepSeek", "Experimental. Balance of the DeepSeek API account: total, topped up and granted (not expired).", "Balance", "cpu", "#2563EB", Some("https://platform.deepseek.com/"), "Cupo DeepSeek declarative API key", None),
        (ProviderKind::ElevenLabs, "elevenlabs", "ElevenLabs", "ElevenLabs", "Experimental. Characters used against this subscription's character limit.", "Characters", "waveform", "#111827", None, "Cupo ElevenLabs API key", None),
        (ProviderKind::FeatherlessCredits, "featherless-credits", "Featherless AI credits", "Featherless AI", "Experimental. Credit balance of a Featherless AI account, and the part reserved for requests in flight.", "Balance", "creditcard", "#7C3AED", None, "Cupo Featherless Admin API key", None),
        (ProviderKind::Linkup, "linkup", "Linkup", "Linkup", "Experimental. Prepaid balance left on the account.", "Balance", "link", "#3730A3", Some("https://app.linkup.so/organization/billing"), "Cupo Linkup API key", None),
        (ProviderKind::MistralSpendLimit, "mistral-spend-limit", "Mistral AI monthly spending limit", "Mistral AI", "Experimental. Monthly spending limit of a Mistral AI organization and the usage counted against it.", "Monthly", "gauge", "#FA520F", Some("https://admin.mistral.ai/organization/billing"), "Cupo Mistral Admin API key", None),
        (ProviderKind::MoonshotCn, "moonshot-cn", "Moonshot (Kimi API, China platform)", "Moonshot AI", "Experimental. Available, voucher and cash balance on the China platform of the Kimi API.", "Balance", "moon", "#0F172A", Some("https://platform.kimi.com/"), "Cupo Moonshot China API key", None),
        (ProviderKind::MoonshotInternational, "moonshot", "Moonshot (Kimi API, international)", "Moonshot AI", "Experimental. Available, voucher and cash balance on the international Kimi API platform.", "Balance", "moon", "#0F172A", Some("https://platform.kimi.ai/"), "Cupo Moonshot international API key", None),
        (ProviderKind::OpenRouterCredits, "openrouter-credits", "OpenRouter credits", "OpenRouter", "Experimental. Credits bought and used on the OpenRouter account. Needs a management key.", "Credits", "dollarsign.circle", "#6366F1", Some("https://openrouter.ai/settings/credits"), "Cupo OpenRouter management API key", None),
        (ProviderKind::OpenRouterKey, "openrouter", "OpenRouter key", "OpenRouter", "Experimental. Spending limit and usage of this one OpenRouter API key.", "Key limit", "key", "#6366F1", Some("https://openrouter.ai/settings/credits"), "Cupo OpenRouter key-limit API key", None),
        (ProviderKind::Poe, "poe", "Poe", "Quora", "Experimental. Points you can spend right now, plan and add-on points together.", "Balance", "bubble.left.and.bubble.right", "#5B21B6", None, "Cupo Poe API key", None),
        (ProviderKind::Requesty, "requesty", "Requesty", "Requesty", "Experimental. Prepaid USD balance of the organization, read with an admin key.", "Balance", "arrow.triangle.branch", "#4F46E5", Some("https://app.requesty.ai/settings/billing"), "Cupo Requesty Admin API key", None),
        (ProviderKind::RevAi, "rev-ai", "Rev AI", "Rev AI", "Experimental. Free, purchased and total balances of the developer account, in US dollars.", "Balance", "mic", "#0B5563", None, "Cupo Rev AI access token", None),
        (ProviderKind::SiliconFlowAccount, "siliconflow", "SiliconFlow API balance", "SiliconFlow", "Experimental. Account balance on SiliconFlow (api.siliconflow.com).", "Balance", "cube", "#7C3AED", Some("https://cloud.siliconflow.com/"), "Cupo SiliconFlow declarative API key", None),
        (ProviderKind::Tavily, "tavily", "Tavily", "Tavily", "Experimental. API credits used this billing period, for the plan and for this key.", "Monthly", "magnifyingglass", "#0F766E", Some("https://app.tavily.com"), "Cupo Tavily API key", None),
        (ProviderKind::Venice, "venice", "Venice AI", "Venice AI", "Experimental. DIEM left in the current epoch, which refreshes at 00:00 UTC, and the USD balance of the account.", "Daily", "sparkles", "#1D4ED8", Some("https://venice.ai/settings/api"), "Cupo Venice Admin API key", None),
        (ProviderKind::ZhipuBigModel, "zhipu-bigmodel", "Zhipu BigModel Coding Plan", "Zhipu AI", "Experimental. Token usage of a personal GLM Coding Plan in the current five-hour window, on the BigModel platform.", "5-hour", "brain", "#0F766E", None, "Cupo Zhipu API key", None),
    ];

    for &(
        kind,
        def_id,
        name,
        vendor,
        summary,
        win_summary,
        symbol,
        tint,
        usage_url,
        kc_placeholder,
        extra,
    ) in declarative_specs
    {
        let mut fields = vec![keychain_field(
            kc_placeholder,
            "Name of the credential store item holding your API key.",
        )];
        if let Some((k, l, p, h)) = extra {
            fields.push(ProviderSettingField {
                key: k,
                label: l,
                placeholder: p,
                help: h,
            });
        }
        list.push(ProviderDescriptor {
            kind,
            display_name: name,
            vendor,
            summary,
            window_summary: win_summary,
            fallback_symbol: symbol,
            mark: None,
            tint_hex: tint,
            data_source_note: "Experimental. Reads an API key from the OS credential store and queries the documented HTTPS endpoint in memory only.",
            sign_in_hint: "Add an API key to the OS credential store.",
            usage_page_url: usage_url,
            settings_fields: fields,
            windows_note: "Reported via schema-1 declarative provider definition.",
            is_manually_tracked: false,
            definition_id: Some(def_id),
        });
    }

    list.push(ProviderDescriptor {
        kind: ProviderKind::Manual,
        display_name: "Custom Agent",
        vendor: "Manual entry",
        summary: "Track any other agent by entering its windows yourself.",
        window_summary: "You define the windows",
        fallback_symbol: "slider.horizontal.3",
        mark: None,
        tint_hex: "#8E8E93",
        data_source_note: "Nothing is read or sent. You enter the usage and Cupo keeps track of the reset schedule.",
        sign_in_hint: "",
        usage_page_url: None,
        settings_fields: vec![],
        windows_note: "You choose how long each window lasts and when it resets. Cupo starts a fresh window at each reset.",
        is_manually_tracked: true,
        definition_id: None,
    });

    list
}

/// One default usage window of an `AgentTemplate`.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TemplateWindow {
    pub title: &'static str,
    pub kind: WindowKind,
    pub period_seconds: f64,
    pub follows_calendar_month: bool,
}

impl TemplateWindow {
    pub const fn monthly(title: &'static str) -> Self {
        Self {
            title,
            kind: WindowKind::Monthly,
            period_seconds: 30.0 * 86_400.0,
            follows_calendar_month: true,
        }
    }

    pub const fn daily(title: &'static str) -> Self {
        Self {
            title,
            kind: WindowKind::Daily,
            period_seconds: 86_400.0,
            follows_calendar_month: false,
        }
    }

    pub const fn weekly(title: &'static str) -> Self {
        Self {
            title,
            kind: WindowKind::Weekly,
            period_seconds: 7.0 * 86_400.0,
            follows_calendar_month: false,
        }
    }

    pub const fn hours(hours: f64, title: &'static str) -> Self {
        Self {
            title,
            kind: WindowKind::Custom,
            period_seconds: hours * 3600.0,
            follows_calendar_month: false,
        }
    }
}

/// A well-known AI tool that Cupo recognizes cross-platform and tracks by hand.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentTemplate {
    pub id: &'static str,
    pub display_name: &'static str,
    pub vendor: &'static str,
    pub summary: &'static str,
    pub fallback_symbol: &'static str,
    pub tint_hex: &'static str,
    /// macOS app bundle names (e.g., `Cursor.app`).
    pub app_names: &'static [&'static str],
    /// Linux desktop IDs / Flatpak IDs / XDG config dirs.
    pub linux_desktop_ids: &'static [&'static str],
    /// Windows LocalAppData/AppData relative paths.
    pub windows_app_paths: &'static [&'static str],
    /// CLI executables searched on PATH.
    pub commands: &'static [&'static str],
    /// Home-relative config folders/files.
    pub home_paths: &'static [&'static str],
    pub windows: &'static [TemplateWindow],
    pub plan_note: &'static str,
    pub usage_page_url: Option<&'static str>,
}

/// All 11 hand-tracked agent templates matching macOS `AgentTemplateCatalog`.
pub struct AgentTemplateCatalog;

impl AgentTemplateCatalog {
    pub const ALL: &'static [AgentTemplate] = &[
        AgentTemplate {
            id: "cursor",
            display_name: "Cursor",
            vendor: "Anysphere",
            summary: "Included usage per billing month, tracked by hand.",
            fallback_symbol: "cursorarrow.rays",
            tint_hex: "#6B7280",
            app_names: &["Cursor.app"],
            linux_desktop_ids: &["cursor.desktop", "com.cursor.Cursor"],
            windows_app_paths: &["Programs\\cursor\\Cursor.exe", "Cursor"],
            commands: &["cursor-agent", "cursor"],
            home_paths: &[".cursor", ".config/Cursor"],
            windows: &[TemplateWindow::monthly("Included usage")],
            plan_note: "Cursor's included usage renews on your billing date. Set the reset date to that day; the dashboard shows it.",
            usage_page_url: Some("https://cursor.com/dashboard"),
        },
        AgentTemplate {
            id: "windsurf",
            display_name: "Windsurf",
            vendor: "Windsurf",
            summary: "Prompt credits per billing month, tracked by hand.",
            fallback_symbol: "wind",
            tint_hex: "#0EA5A4",
            app_names: &["Windsurf.app"],
            linux_desktop_ids: &["windsurf.desktop"],
            windows_app_paths: &["Programs\\Windsurf\\Windsurf.exe", "Windsurf"],
            commands: &["windsurf"],
            home_paths: &[".codeium/windsurf", ".config/Windsurf"],
            windows: &[TemplateWindow::monthly("Prompt credits")],
            plan_note: "Windsurf's prompt credits renew on your billing date. Set the reset date to that day.",
            usage_page_url: None,
        },
        AgentTemplate {
            id: "chatgpt",
            display_name: "ChatGPT",
            vendor: "OpenAI",
            summary: "Chat message limits, tracked by hand. Codex is read automatically as its own agent.",
            fallback_symbol: "bubble.left.and.text.bubble.right",
            tint_hex: "#10A37F",
            app_names: &["ChatGPT.app"],
            linux_desktop_ids: &["chatgpt.desktop"],
            windows_app_paths: &["Packages\\OpenAI.ChatGPT-Desktop"],
            commands: &[],
            home_paths: &[],
            windows: &[TemplateWindow::hours(3.0, "3-hour window"), TemplateWindow::weekly("Weekly")],
            plan_note: "ChatGPT counts messages per model over a rolling window of a few hours, and some models per week.",
            usage_page_url: None,
        },
        AgentTemplate {
            id: "qwen-code",
            display_name: "Qwen Code",
            vendor: "Alibaba Cloud",
            summary: "Requests per day, tracked by hand.",
            fallback_symbol: "terminal",
            tint_hex: "#615CED",
            app_names: &[],
            linux_desktop_ids: &[],
            windows_app_paths: &[],
            commands: &["qwen"],
            home_paths: &[".qwen"],
            windows: &[TemplateWindow::daily("Daily requests")],
            plan_note: "Qwen Code counts requests per day. Set the reset time to the one your account shows.",
            usage_page_url: None,
        },
        AgentTemplate {
            id: "kimi",
            display_name: "Kimi",
            vendor: "Moonshot AI",
            summary: "Chat and API usage, tracked by hand.",
            fallback_symbol: "moon",
            tint_hex: "#0F172A",
            app_names: &["Kimi.app", "Moonshot.app"],
            linux_desktop_ids: &["kimi.desktop"],
            windows_app_paths: &["Kimi"],
            commands: &["kimi"],
            home_paths: &[".kimi"],
            windows: &[TemplateWindow::daily("Daily requests")],
            plan_note: "Kimi plans differ and may include API and personal chat limits. Set the windows that apply to your plan.",
            usage_page_url: Some("https://platform.kimi.ai/"),
        },
        AgentTemplate {
            id: "perplexity",
            display_name: "Perplexity",
            vendor: "Perplexity",
            summary: "Pro searches per day, tracked by hand.",
            fallback_symbol: "magnifyingglass",
            tint_hex: "#20808D",
            app_names: &["Perplexity.app"],
            linux_desktop_ids: &["perplexity.desktop"],
            windows_app_paths: &["Perplexity"],
            commands: &[],
            home_paths: &[],
            windows: &[TemplateWindow::daily("Pro searches")],
            plan_note: "Perplexity counts Pro searches per day. Set the reset time to the one your account shows.",
            usage_page_url: None,
        },
        AgentTemplate {
            id: "kiro",
            display_name: "Kiro",
            vendor: "Amazon Web Services",
            summary: "Credits per billing month, tracked by hand.",
            fallback_symbol: "sparkle",
            tint_hex: "#7C3AED",
            app_names: &["Kiro.app"],
            linux_desktop_ids: &["kiro.desktop", "dev.kiro.desktop"],
            windows_app_paths: &["Programs\\Kiro\\Kiro.exe"],
            commands: &["kiro-cli", "kiro"],
            home_paths: &[".kiro", ".config/Kiro"],
            windows: &[TemplateWindow::monthly("Credits")],
            plan_note: "Kiro's credits renew on your billing date. Set the reset date to that day.",
            usage_page_url: None,
        },
        AgentTemplate {
            id: "augment",
            display_name: "Augment Code",
            vendor: "Augment",
            summary: "Credits per billing month, tracked by hand.",
            fallback_symbol: "plus.forwardslash.minus",
            tint_hex: "#16A34A",
            app_names: &[],
            linux_desktop_ids: &[],
            windows_app_paths: &[],
            commands: &["auggie"],
            home_paths: &[".augment"],
            windows: &[TemplateWindow::monthly("Credits")],
            plan_note: "Augment's credits renew on your billing date. Set the reset date to that day.",
            usage_page_url: None,
        },
        AgentTemplate {
            id: "factory-droid",
            display_name: "Factory Droid",
            vendor: "Factory",
            summary: "Tokens per billing month, tracked by hand.",
            fallback_symbol: "gearshape.2",
            tint_hex: "#F97316",
            app_names: &[],
            linux_desktop_ids: &[],
            windows_app_paths: &[],
            commands: &["droid"],
            home_paths: &[".factory"],
            windows: &[TemplateWindow::monthly("Standard tokens")],
            plan_note: "Factory's included tokens renew on your billing date. Set the reset date to that day.",
            usage_page_url: None,
        },
        AgentTemplate {
            id: "groq",
            display_name: "Groq",
            vendor: "Groq",
            summary: "Daily usage, tracked by hand. Groq has no public balance API.",
            fallback_symbol: "bolt.fill",
            tint_hex: "#F55036",
            app_names: &[],
            linux_desktop_ids: &[],
            windows_app_paths: &[],
            commands: &[],
            home_paths: &[],
            windows: &[TemplateWindow::daily("Daily usage")],
            plan_note: "Groq has no public balance API, so this agent is tracked by hand.",
            usage_page_url: Some("https://console.groq.com/settings/limits"),
        },
        AgentTemplate {
            id: "mistral",
            display_name: "Mistral",
            vendor: "Mistral AI",
            summary: "Monthly usage, tracked by hand.",
            fallback_symbol: "wind",
            tint_hex: "#FF7000",
            app_names: &[],
            linux_desktop_ids: &[],
            windows_app_paths: &[],
            commands: &[],
            home_paths: &[],
            windows: &[TemplateWindow::monthly("Monthly usage")],
            plan_note: "Mistral has no public balance API, so this agent is tracked by hand.",
            usage_page_url: Some("https://console.mistral.ai/"),
        },
    ];

    pub const fn all() -> &'static [AgentTemplate] {
        Self::ALL
    }

    pub fn template(id: &str) -> Option<&'static AgentTemplate> {
        Self::ALL.iter().find(|t| t.id == id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalog_covers_all_45_providers_and_11_templates() {
        assert_eq!(ProviderCatalog::all().len(), 45);
        for &kind in ProviderKind::ALL {
            let desc = ProviderCatalog::descriptor(kind);
            assert_eq!(desc.kind, kind);
        }
        let declarative_count = ProviderCatalog::all()
            .iter()
            .filter(|d| d.definition_id.is_some())
            .count();
        assert_eq!(declarative_count, 30);
        assert_eq!(AgentTemplateCatalog::all().len(), 11);
    }
}
