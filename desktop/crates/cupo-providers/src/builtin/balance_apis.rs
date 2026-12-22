//! Handwritten balance/credit API providers: OpenRouter, DeepSeek, Moonshot, SiliconFlow.

use std::collections::BTreeMap;

use async_trait::async_trait;
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading, QuotaWindow,
    SnapshotSource, UsageFact, WindowKind,
};

use crate::env::{HttpRequest, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, MoneyFormat};
use crate::traits::UsageProvider;

async fn read_api_key(
    account: &AgentAccount,
    default_service: &str,
    env_vars: &[&str],
    env: &ProviderEnv,
) -> Result<SecretString, ProviderError> {
    let service = account
        .setting(ProviderSettingKey::KEYCHAIN_SERVICE)
        .unwrap_or(default_service);
    if let Some(sec) = env.secrets.get_secret(service, None).await? {
        let trimmed = sec.expose().trim();
        if !trimmed.is_empty() {
            return Ok(SecretString::new(trimmed));
        }
    }
    for &name in env_vars {
        if let Some(val) = env.env_var(name) {
            return Ok(SecretString::new(val.trim()));
        }
    }
    Err(ProviderError::NotInstalled(format!(
        "Add an API key to credential store service \"{service}\" to use this agent."
    )))
}

async fn detect_api_key(
    default_service: &str,
    env_vars: &[&str],
    env: &ProviderEnv,
) -> DetectionResult {
    if env.secrets.has_secret(default_service, None).await {
        return DetectionResult::found("An API key was found in the credential store.");
    }
    for &name in env_vars {
        if env.env_var(name).is_some() {
            return DetectionResult::found(format!(
                "An API key was found in environment variable {name}."
            ));
        }
    }
    DetectionResult::not_found("No API key was found in the credential store.")
}

fn bearer_headers(key: &SecretString, user_agent: &str) -> BTreeMap<String, String> {
    let mut headers = BTreeMap::new();
    headers.insert(
        "Authorization".to_string(),
        format!("Bearer {}", key.expose()),
    );
    headers.insert("Accept".to_string(), "application/json".to_string());
    headers.insert("User-Agent".to_string(), user_agent.to_string());
    headers
}

// MARK: - OpenRouter

pub struct OpenRouterProvider;

impl OpenRouterProvider {
    pub const DEFAULT_SERVICE: &'static str = "Cupo OpenRouter API key";
    pub const KEY_URL: &'static str = "https://openrouter.ai/api/v1/key";
    pub const CREDITS_URL: &'static str = "https://openrouter.ai/api/v1/credits";
}

#[async_trait]
impl UsageProvider for OpenRouterProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::OpenRouter
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        detect_api_key(Self::DEFAULT_SERVICE, &["OPENROUTER_API_KEY"], env).await
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let key =
            read_api_key(account, Self::DEFAULT_SERVICE, &["OPENROUTER_API_KEY"], env).await?;
        let resp = env
            .http
            .send(HttpRequest::get(
                Self::KEY_URL,
                bearer_headers(&key, &env.user_agent),
            ))
            .await?;

        match resp.status {
            200 => {}
            401 => {
                return Err(ProviderError::NeedsAuthentication(
                    "OpenRouter rejected the API key.".into(),
                ))
            }
            403 => {
                return Err(ProviderError::Unavailable(
                    "This OpenRouter API key cannot read usage.".into(),
                ))
            }
            429 => {
                return Err(ProviderError::RateLimited {
                    retry_after: resp.retry_after(env.now()),
                })
            }
            500..=599 => {
                return Err(ProviderError::Network(
                    "OpenRouter is temporarily unavailable.".into(),
                ))
            }
            other => {
                return Err(ProviderError::InvalidResponse(format!(
                    "OpenRouter returned unexpected HTTP status {other}."
                )))
            }
        }

        let parsed: Value = serde_json::from_slice(&resp.body).map_err(|_| {
            ProviderError::InvalidResponse("OpenRouter sent a response Cupo could not read.".into())
        })?;
        let data = parsed
            .get("data")
            .filter(|v| v.is_object())
            .ok_or_else(|| {
                ProviderError::InvalidResponse(
                    "OpenRouter sent a response Cupo could not read.".into(),
                )
            })?;

        let mut windows = Vec::new();
        if let Some(limit) = data.get("limit").and_then(json_f64).filter(|&l| l > 0.0) {
            let remaining = data.get("limit_remaining").and_then(json_f64);
            let usage = data.get("usage").and_then(json_f64);
            let used_fraction = if let Some(r) = remaining {
                QuotaWindow::clamp(1.0 - r / limit)
            } else if let Some(u) = usage {
                QuotaWindow::clamp(u / limit)
            } else {
                0.0
            };
            let (kind, dur) = match data
                .get("limit_reset")
                .and_then(Value::as_str)
                .map(str::to_ascii_lowercase)
                .as_deref()
            {
                Some("daily") => (WindowKind::Daily, 86_400.0),
                Some("weekly") => (WindowKind::Weekly, 604_800.0),
                _ => (WindowKind::Monthly, 2_592_000.0),
            };
            let note = remaining.map(|r| {
                let clamped = r.clamp(0.0, limit);
                format!(
                    "{} of {} USD left",
                    compact_amount(clamped),
                    compact_amount(limit)
                )
            });
            let mut w = QuotaWindow::new("key-limit", kind, "Key limit", used_fraction);
            w.duration = Some(dur);
            w.note = note;
            windows.push(w);
        }

        let mut facts = Vec::new();
        if let Some(m) = data.get("usage_monthly").and_then(json_f64) {
            facts.push(UsageFact::new(
                "Used this month (UTC)",
                MoneyFormat::dollars(m),
            ));
        }
        if let Some(u) = data.get("usage").and_then(json_f64) {
            facts.push(UsageFact::new("Used in total", MoneyFormat::dollars(u)));
        }
        if let Some(reset) = data.get("limit_reset").and_then(non_blank_str) {
            let mut chars = reset.chars();
            let cap = match chars.next() {
                None => String::new(),
                Some(f) => f.to_uppercase().to_string() + &chars.as_str().to_lowercase(),
            };
            facts.push(UsageFact::new("Limit reset", cap));
        }

        // Best-effort credits request (never fails the reading).
        if let Ok(cred_resp) = env
            .http
            .send(HttpRequest::get(
                Self::CREDITS_URL,
                bearer_headers(&key, &env.user_agent),
            ))
            .await
        {
            if cred_resp.status == 200 {
                if let Ok(cval) = serde_json::from_slice::<Value>(&cred_resp.body) {
                    if let Some(cdata) = cval.get("data") {
                        if let (Some(total), Some(usage)) = (
                            cdata.get("total_credits").and_then(json_f64),
                            cdata.get("total_usage").and_then(json_f64),
                        ) {
                            facts.push(UsageFact::new(
                                "Balance",
                                MoneyFormat::dollars(total - usage),
                            ));
                        }
                    }
                }
            }
        }

        Ok(ProviderReading {
            windows,
            plan_name: None,
            account_label: data
                .get("label")
                .and_then(non_blank_str)
                .map(str::to_string),
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}

fn compact_amount(v: f64) -> String {
    if !v.is_finite() {
        return "0".to_string();
    }
    if v.fract() == 0.0 && v.abs() < 1e15 {
        format!("{}", v as i64)
    } else {
        format!("{v}")
    }
}

// MARK: - DeepSeek

pub struct DeepSeekProvider;

impl DeepSeekProvider {
    pub const DEFAULT_SERVICE: &'static str = "Cupo DeepSeek API key";
    pub const ENDPOINT: &'static str = "https://api.deepseek.com/user/balance";
}

#[async_trait]
impl UsageProvider for DeepSeekProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::DeepSeek
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        detect_api_key(Self::DEFAULT_SERVICE, &["DEEPSEEK_API_KEY"], env).await
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let key = read_api_key(account, Self::DEFAULT_SERVICE, &["DEEPSEEK_API_KEY"], env).await?;
        let resp = env
            .http
            .send(HttpRequest::get(
                Self::ENDPOINT,
                bearer_headers(&key, &env.user_agent),
            ))
            .await?;

        match resp.status {
            200 => {}
            401 => {
                return Err(ProviderError::NeedsAuthentication(
                    "DeepSeek rejected the API key.".into(),
                ))
            }
            403 => {
                return Err(ProviderError::Unavailable(
                    "DeepSeek balance is not available for this key.".into(),
                ))
            }
            429 => {
                return Err(ProviderError::RateLimited {
                    retry_after: resp.retry_after(env.now()),
                })
            }
            500..=599 => {
                return Err(ProviderError::Network(
                    "DeepSeek is temporarily unavailable.".into(),
                ))
            }
            other => {
                return Err(ProviderError::InvalidResponse(format!(
                    "DeepSeek returned unexpected HTTP status {other}."
                )))
            }
        }

        let parsed: Value = serde_json::from_slice(&resp.body).map_err(|_| {
            ProviderError::InvalidResponse("DeepSeek sent a response Cupo could not read.".into())
        })?;
        let infos = parsed
            .get("balance_infos")
            .and_then(Value::as_array)
            .ok_or_else(|| {
                ProviderError::InvalidResponse(
                    "DeepSeek sent a response Cupo could not read.".into(),
                )
            })?;
        if parsed.get("is_available").and_then(Value::as_bool) == Some(false) {
            return Err(ProviderError::Unavailable(
                "This DeepSeek account currently has no available balance.".into(),
            ));
        }

        let mut facts = Vec::new();
        for info in infos {
            let Some(currency) = info.get("currency").and_then(non_blank_str) else {
                continue;
            };
            if let Some(total) = info.get("total_balance").and_then(json_f64) {
                facts.push(UsageFact::new(
                    "Balance",
                    MoneyFormat::money(total, currency),
                ));
            }
            if let Some(topped) = info.get("topped_up_balance").and_then(json_f64) {
                facts.push(UsageFact::new(
                    "Topped up",
                    MoneyFormat::money(topped, currency),
                ));
            }
            if let Some(granted) = info.get("granted_balance").and_then(json_f64) {
                facts.push(UsageFact::new(
                    "Granted, not expired",
                    MoneyFormat::money(granted, currency),
                ));
            }
        }
        if facts.is_empty() {
            facts.push(UsageFact::new("Balance", "No balance reported"));
        }

        Ok(ProviderReading {
            windows: vec![],
            plan_name: None,
            account_label: None,
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}

// MARK: - Moonshot

pub struct MoonshotProvider;

impl MoonshotProvider {
    pub const DEFAULT_SERVICE: &'static str = "Cupo Moonshot API key";
    pub const ENDPOINT: &'static str = "https://api.moonshot.ai/v1/users/me/balance";
}

#[async_trait]
impl UsageProvider for MoonshotProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::Moonshot
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        detect_api_key(Self::DEFAULT_SERVICE, &["MOONSHOT_API_KEY"], env).await
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let key = read_api_key(account, Self::DEFAULT_SERVICE, &["MOONSHOT_API_KEY"], env).await?;
        let resp = env
            .http
            .send(HttpRequest::get(
                Self::ENDPOINT,
                bearer_headers(&key, &env.user_agent),
            ))
            .await?;

        match resp.status {
            200 => {}
            401 => {
                return Err(ProviderError::NeedsAuthentication(
                    "Moonshot rejected the API key.".into(),
                ))
            }
            403 => {
                return Err(ProviderError::Unavailable(
                    "Moonshot balance is unavailable for this account.".into(),
                ))
            }
            429 => {
                return Err(ProviderError::RateLimited {
                    retry_after: resp.retry_after(env.now()),
                })
            }
            500..=599 => {
                return Err(ProviderError::Network(
                    "Moonshot is temporarily unavailable.".into(),
                ))
            }
            other => {
                return Err(ProviderError::InvalidResponse(format!(
                    "Moonshot returned unexpected HTTP status {other}."
                )))
            }
        }

        let doc: Value = serde_json::from_slice(&resp.body).map_err(|_| {
            ProviderError::InvalidResponse("Moonshot sent a response Cupo could not read.".into())
        })?;
        let data = doc.get("data").and_then(Value::as_object).ok_or_else(|| {
            ProviderError::InvalidResponse("Moonshot sent a response Cupo could not read.".into())
        })?;
        let available = data.get("available_balance").and_then(json_f64);
        let voucher = data.get("voucher_balance").and_then(json_f64);
        let cash = data.get("cash_balance").and_then(json_f64);
        if available.is_none() && voucher.is_none() && cash.is_none() {
            return Err(ProviderError::InvalidResponse(
                "Moonshot sent a response Cupo could not read.".into(),
            ));
        }

        let mut facts = Vec::new();
        if let Some(v) = available {
            facts.push(UsageFact::new("Available balance", MoneyFormat::amount(v)));
        }
        if let Some(v) = voucher {
            facts.push(UsageFact::new("Voucher balance", MoneyFormat::amount(v)));
        }
        if let Some(v) = cash {
            facts.push(UsageFact::new("Cash balance", MoneyFormat::amount(v)));
        }

        let mut windows = Vec::new();
        if let Some(avail) = available {
            if avail <= 0.0 {
                let mut w = QuotaWindow::new("balance", WindowKind::Custom, "Balance", 1.0);
                w.note = Some("The available balance is not positive.".to_string());
                windows.push(w);
            }
        }

        Ok(ProviderReading {
            windows,
            plan_name: None,
            account_label: None,
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}

// MARK: - SiliconFlow

pub struct SiliconFlowProvider;

impl SiliconFlowProvider {
    pub const DEFAULT_SERVICE: &'static str = "Cupo SiliconFlow API key";
    pub const ENDPOINT: &'static str = "https://api.siliconflow.com/v1/user/info";
}

#[async_trait]
impl UsageProvider for SiliconFlowProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::SiliconFlow
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        detect_api_key(Self::DEFAULT_SERVICE, &["SILICONFLOW_API_KEY"], env).await
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let key = read_api_key(
            account,
            Self::DEFAULT_SERVICE,
            &["SILICONFLOW_API_KEY"],
            env,
        )
        .await?;
        let resp = env
            .http
            .send(HttpRequest::get(
                Self::ENDPOINT,
                bearer_headers(&key, &env.user_agent),
            ))
            .await?;

        match resp.status {
            200 => {}
            401 => {
                return Err(ProviderError::NeedsAuthentication(
                    "SiliconFlow rejected the API key.".into(),
                ))
            }
            403 => {
                return Err(ProviderError::Unavailable(
                    "SiliconFlow account info is unavailable.".into(),
                ))
            }
            429 => {
                return Err(ProviderError::RateLimited {
                    retry_after: resp.retry_after(env.now()),
                })
            }
            500..=599 => {
                return Err(ProviderError::Network(
                    "SiliconFlow is temporarily unavailable.".into(),
                ))
            }
            other => {
                return Err(ProviderError::InvalidResponse(format!(
                    "SiliconFlow returned unexpected HTTP status {other}."
                )))
            }
        }

        let doc: Value = serde_json::from_slice(&resp.body).map_err(|_| {
            ProviderError::InvalidResponse(
                "SiliconFlow sent a response Cupo could not read.".into(),
            )
        })?;
        let data = doc.get("data").and_then(Value::as_object).ok_or_else(|| {
            ProviderError::InvalidResponse(
                "SiliconFlow sent a response Cupo could not read.".into(),
            )
        })?;
        let balance = data.get("balance").and_then(json_f64);
        let charge = data.get("chargeBalance").and_then(json_f64);
        let total = data.get("totalBalance").and_then(json_f64);
        let status = data.get("status").and_then(Value::as_str);

        if balance.is_none() && charge.is_none() && total.is_none() && status.is_none() {
            return Err(ProviderError::InvalidResponse(
                "SiliconFlow sent a response Cupo could not read.".into(),
            ));
        }

        let mut facts = Vec::new();
        if let Some(v) = balance {
            facts.push(UsageFact::new("Balance", MoneyFormat::amount(v)));
        }
        if let Some(v) = charge {
            facts.push(UsageFact::new("Charge balance", MoneyFormat::amount(v)));
        }
        if let Some(v) = total {
            facts.push(UsageFact::new("Total balance", MoneyFormat::amount(v)));
        }
        if let Some(s) = status {
            facts.push(UsageFact::new("Status", s));
        }

        let is_normal = status
            .map(|s| s.trim().eq_ignore_ascii_case("normal"))
            .unwrap_or(false);
        let mut windows = Vec::new();
        if !is_normal {
            let mut w =
                QuotaWindow::new("account_status", WindowKind::Custom, "Account status", 1.0);
            w.note = Some("The account status is not normal.".to_string());
            windows.push(w);
        }

        Ok(ProviderReading {
            windows,
            plan_name: None,
            account_label: None,
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}
