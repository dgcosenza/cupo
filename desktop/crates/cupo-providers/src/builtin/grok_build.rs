//! Grok Build (`~/.grok/auth.json` + `https://cli-chat-proxy.grok.com/v1/billing?format=credits` +
//! `grok models` renewal) and Grok Bot (local cache reader).

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Duration;

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading, QuotaWindow,
    SnapshotSource, UsageFact, WindowKind,
};
use cupo_core::presentation::StandardWindow;

use crate::env::{HttpRequest, HttpResponse, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct GrokBuildProvider;

struct GrokSession {
    key: SecretString,
    expires_at: Option<DateTime<Utc>>,
    email: Option<String>,
}

impl GrokSession {
    const EXPIRY_MARGIN_SECS: i64 = 60;

    fn is_expired(&self, now: DateTime<Utc>) -> bool {
        self.expires_at
            .is_some_and(|exp| exp <= now + chrono::Duration::seconds(Self::EXPIRY_MARGIN_SECS))
    }
}

impl GrokBuildProvider {
    pub const BILLING_URL: &'static str = "https://cli-chat-proxy.grok.com/v1/billing?format=credits";

    fn grok_home(account: &AgentAccount, env: &ProviderEnv) -> PathBuf {
        account
            .setting(ProviderSettingKey::HOME_PATH)
            .map(|p| env.expand_tilde(p))
            .unwrap_or_else(|| env.home(&[".grok"]))
    }

    fn read_session(home: &Path, env: &ProviderEnv) -> Result<GrokSession, ProviderError> {
        let file = home.join("auth.json");
        if !env.files.exists(&file) {
            return Err(ProviderError::NotInstalled(
                "Run `grok login` to sign in to Grok Build.".into(),
            ));
        }
        let bytes = env.files.read_bytes(&file).map_err(|_| {
            ProviderError::InvalidResponse("Could not read ~/.grok/auth.json.".into())
        })?;
        let root: Value = serde_json::from_slice(&bytes).map_err(|_| {
            ProviderError::InvalidResponse("Could not parse ~/.grok/auth.json.".into())
        })?;
        let entries = root.as_object().ok_or_else(|| {
            ProviderError::InvalidResponse("~/.grok/auth.json is not a JSON object.".into())
        })?;

        let mut keys: Vec<&String> = entries.keys().collect();
        keys.sort();
        let mut best: Option<GrokSession> = None;

        for k in keys {
            let entry = &entries[k];
            let Some(token) = entry
                .get("key")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let cand = GrokSession {
                key: SecretString::new(token),
                expires_at: entry.get("expires_at").and_then(parse_json_date),
                email: entry
                    .get("email")
                    .and_then(Value::as_str)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string),
            };
            let take = match &best {
                None => true,
                Some(cur) => match (cand.expires_at, cur.expires_at) {
                    (Some(c), Some(b)) => c > b,
                    (Some(_), None) => true,
                    _ => false,
                },
            };
            if take {
                best = Some(cand);
            }
        }

        best.ok_or_else(|| {
            ProviderError::NeedsAuthentication("Run `grok login` to sign in again.".into())
        })
    }

    async fn renew_session(
        account: &AgentAccount,
        home: &Path,
        env: &ProviderEnv,
    ) -> Result<GrokSession, ProviderError> {
        let cli = account
            .setting(ProviderSettingKey::CLI_PATH)
            .map(|p| env.expand_tilde(p))
            .or_else(|| env.processes.locate("grok"))
            .ok_or_else(|| {
                ProviderError::NeedsAuthentication("Run `grok login` to sign in again.".into())
            })?;
        let _ = env
            .processes
            .run(&cli, &["models"], &[], Duration::from_secs(30))
            .await;
        let renewed = Self::read_session(home, env)?;
        if renewed.is_expired(env.now()) {
            return Err(ProviderError::NeedsAuthentication(
                "Run `grok login` to sign in again.".into(),
            ));
        }
        Ok(renewed)
    }

    async fn send_billing(
        key: &SecretString,
        env: &ProviderEnv,
    ) -> Result<HttpResponse, ProviderError> {
        let mut headers = BTreeMap::new();
        headers.insert(
            "Authorization".to_string(),
            format!("Bearer {}", key.expose()),
        );
        headers.insert("Accept".to_string(), "application/json".to_string());
        headers.insert("User-Agent".to_string(), env.user_agent.clone());
        env.http.send(HttpRequest::get(Self::BILLING_URL, headers)).await
    }

    pub fn map_billing_body(
        body: &[u8],
        plan_name: Option<String>,
        account_label: Option<String>,
    ) -> Result<ProviderReading, ProviderError> {
        let root: Value = serde_json::from_slice(body).map_err(|_| {
            ProviderError::InvalidResponse("Grok Build returned an unreadable response.".into())
        })?;
        if !root.is_object() {
            return Err(ProviderError::InvalidResponse(
                "Grok Build returned an unreadable response.".into(),
            ));
        }
        let config = root.get("config").unwrap_or(&Value::Null);
        let pct_val = config.get("creditUsagePercent").unwrap_or(&Value::Null);
        if pct_val.is_null() {
            return Err(ProviderError::Unavailable(
                "Grok Build reported no credit usage for this account.".into(),
            ));
        }
        let percent = json_f64(pct_val).ok_or_else(|| {
            ProviderError::InvalidResponse("Grok Build returned an unreadable credit value.".into())
        })?;

        let period = config.get("currentPeriod").unwrap_or(&Value::Null);
        let start = period
            .get("start")
            .and_then(parse_json_date)
            .or_else(|| config.get("billingPeriodStart").and_then(parse_json_date));
        let end = period
            .get("end")
            .and_then(parse_json_date)
            .or_else(|| config.get("billingPeriodEnd").and_then(parse_json_date));
        let measured = match (start, end) {
            (Some(s), Some(e)) if e > s => Some((e - s).num_milliseconds() as f64 / 1000.0),
            _ => None,
        };
        let period_type = period
            .get("type")
            .and_then(Value::as_str)
            .map(str::to_ascii_lowercase);
        let std_win = match period_type.as_deref() {
            Some("daily") => StandardWindow::Daily,
            Some("monthly") => StandardWindow::Monthly,
            _ => StandardWindow::Weekly,
        };

        let mut w = QuotaWindow::new(std_win.id(), std_win.kind(), std_win.title(), percent / 100.0);
        w.resets_at = end;
        w.duration = Some(measured.unwrap_or_else(|| std_win.duration()));

        let mut facts = Vec::new();
        if let Some(products) = config.get("productUsage").and_then(Value::as_array) {
            let parts: Vec<String> = products
                .iter()
                .filter_map(|p| {
                    let name = p.get("product").and_then(non_blank_str)?;
                    let pct = p.get("percent").and_then(json_f64).filter(|&v| v > 0.0)?;
                    Some(format!("{name} {}%", pct.round() as i64))
                })
                .collect();
            if !parts.is_empty() {
                facts.push(UsageFact::new("Usage by product", parts.join(" · ")));
            }
        }

        let resolved_plan = plan_name.or_else(|| {
            config
                .get("planName")
                .or_else(|| root.get("plan"))
                .and_then(non_blank_str)
                .map(str::to_string)
        });

        Ok(ProviderReading {
            windows: vec![w],
            plan_name: resolved_plan,
            account_label,
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}

#[async_trait]
impl UsageProvider for GrokBuildProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GrokBuild
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env.files.exists(&env.home(&[".grok", "auth.json"])) {
            DetectionResult::found("Signed in — credentials found in ~/.grok.")
        } else {
            DetectionResult::not_found("Run `grok login` to sign in to Grok Build.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let home = Self::grok_home(account, env);
        let mut renewed = false;
        let mut session = Self::read_session(&home, env)?;
        if session.is_expired(env.now()) {
            renewed = true;
            session = Self::renew_session(account, &home, env).await?;
        }

        let mut resp = Self::send_billing(&session.key, env).await?;
        if resp.status == 401 {
            if !renewed {
                session = Self::renew_session(account, &home, env).await?;
                resp = Self::send_billing(&session.key, env).await?;
            }
            if resp.status == 401 {
                return Err(ProviderError::NeedsAuthentication(
                    "Run `grok login` to sign in again.".into(),
                ));
            }
        }

        match resp.status {
            200 => Self::map_billing_body(&resp.body, None, session.email),
            403 => Err(ProviderError::Unavailable(
                "This Grok account does not expose billing credit usage.".into(),
            )),
            429 => Err(ProviderError::RateLimited {
                retry_after: resp.retry_after(env.now()),
            }),
            500..=599 => Err(ProviderError::Network(
                "Grok billing service is temporarily unavailable.".into(),
            )),
            other => Err(ProviderError::InvalidResponse(format!(
                "Grok Build returned unexpected HTTP status {other}."
            ))),
        }
    }
}

/// Grok Bot local cache reader (reads local app support cache, zero network traffic).
pub struct GrokBotProvider;

impl GrokBotProvider {
    fn default_support_dir(env: &ProviderEnv) -> PathBuf {
        #[cfg(target_os = "macos")]
        {
            env.home(&["Library", "Application Support", "Grok Bot"])
        }
        #[cfg(target_os = "windows")]
        {
            if let Some(appdata) = env.env_var("APPDATA") {
                PathBuf::from(appdata).join("Grok Bot")
            } else {
                env.home(&["AppData", "Roaming", "Grok Bot"])
            }
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            env.home(&[".config", "Grok Bot"])
        }
    }
}

#[async_trait]
impl UsageProvider for GrokBotProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GrokBot
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        let dir = Self::default_support_dir(env);
        if env.files.exists(&dir) {
            DetectionResult::found("Grok Bot data folder is present.")
        } else {
            DetectionResult::not_found("Grok Bot was not found on this machine.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let dir = account
            .setting(ProviderSettingKey::SUPPORT_PATH)
            .map(|p| env.expand_tilde(p))
            .unwrap_or_else(|| Self::default_support_dir(env));
        if !env.files.exists(&dir) {
            return Err(ProviderError::NotInstalled(
                "Grok Bot data folder was not found.".into(),
            ));
        }

        let cache_file = dir.join("usage-cache.json");
        let bytes = env.files.read_bytes(&cache_file).map_err(|_| {
            ProviderError::Unavailable(
                "Open Grok Bot so it updates its local usage cache.".into(),
            )
        })?;
        let doc: Value = serde_json::from_slice(&bytes).map_err(|_| {
            ProviderError::InvalidResponse("Could not parse Grok Bot usage cache.".into())
        })?;
        let used_pct = doc
            .get("usedPercent")
            .or_else(|| doc.get("creditUsagePercent"))
            .and_then(json_f64)
            .ok_or_else(|| {
                ProviderError::Unavailable("No weekly usage cached by Grok Bot yet.".into())
            })?;
        let mut w = QuotaWindow::new(
            StandardWindow::Weekly.id(),
            WindowKind::Weekly,
            StandardWindow::Weekly.title(),
            used_pct / 100.0,
        );
        w.resets_at = doc.get("resetsAt").and_then(parse_json_date);
        w.duration = Some(StandardWindow::Weekly.duration());

        Ok(ProviderReading {
            windows: vec![w],
            plan_name: doc
                .get("planName")
                .and_then(non_blank_str)
                .map(str::to_string),
            account_label: None,
            facts: vec![],
            source: SnapshotSource::LocalCache,
            data_as_of: doc.get("updatedAt").and_then(parse_json_date),
        })
    }
}
