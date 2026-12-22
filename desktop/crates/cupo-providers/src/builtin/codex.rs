//! Codex provider: `~/.codex/auth.json` + `GET https://chatgpt.com/backend-api/wham/usage`
//! + `codex app-server` JSON-RPC fallback renewal.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::time::Duration;

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    datetime_from_unix_f64, AgentAccount, DetectionResult, ProviderError, ProviderKind,
    ProviderReading, QuotaWindow, SnapshotSource, UsageFact, WindowKind,
};
use cupo_core::presentation::{StandardWindow, WindowNotes};

use crate::env::{HttpRequest, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct CodexProvider;

enum CodexSignIn {
    ChatGpt {
        access_token: SecretString,
        account_id: Option<String>,
    },
    ApiKeyOnly,
    SignedOut,
}

struct WindowReport {
    used_percent: f64,
    length_seconds: Option<f64>,
    resets_at: Option<DateTime<Utc>>,
}

impl CodexProvider {
    pub const USAGE_URL: &'static str = "https://chatgpt.com/backend-api/wham/usage";
    const NOT_STARTED_TOLERANCE_SECS: f64 = 60.0;

    fn codex_home(account: &AgentAccount, env: &ProviderEnv) -> PathBuf {
        account
            .setting(ProviderSettingKey::HOME_PATH)
            .map(|p| env.expand_tilde(p))
            .unwrap_or_else(|| env.home(&[".codex"]))
    }

    fn load_sign_in(
        home: &std::path::Path,
        env: &ProviderEnv,
    ) -> Result<CodexSignIn, ProviderError> {
        let auth_file = home.join("auth.json");
        if !env.files.exists(&auth_file) {
            return Err(ProviderError::NotInstalled(
                "Run `codex login` to sign in to Codex.".into(),
            ));
        }
        let bytes = env.files.read_bytes(&auth_file).map_err(|_| {
            ProviderError::InvalidResponse("Could not read ~/.codex/auth.json.".into())
        })?;
        let doc: Value = serde_json::from_slice(&bytes).map_err(|_| {
            ProviderError::InvalidResponse("Could not parse ~/.codex/auth.json.".into())
        })?;
        if !doc.is_object() {
            return Err(ProviderError::InvalidResponse(
                "~/.codex/auth.json is not a JSON object.".into(),
            ));
        }
        if let Some(tokens) = doc.get("tokens") {
            if let Some(access) = tokens.get("access_token").and_then(non_blank_str) {
                let account_id = tokens
                    .get("account_id")
                    .and_then(non_blank_str)
                    .map(str::to_string);
                return Ok(CodexSignIn::ChatGpt {
                    access_token: SecretString::new(access),
                    account_id,
                });
            }
        }
        if doc.get("OPENAI_API_KEY").and_then(non_blank_str).is_some() {
            return Ok(CodexSignIn::ApiKeyOnly);
        }
        Ok(CodexSignIn::SignedOut)
    }

    pub fn map_usage_body(
        body: &[u8],
        now: DateTime<Utc>,
    ) -> Result<ProviderReading, ProviderError> {
        let doc: Value = serde_json::from_slice(body).map_err(|_| {
            ProviderError::InvalidResponse("Codex sent a response Cupo could not read.".into())
        })?;
        if !doc.is_object() {
            return Err(ProviderError::InvalidResponse(
                "Codex sent a response Cupo could not read.".into(),
            ));
        }

        let rate_limit = doc.get("rate_limit").unwrap_or(&Value::Null);
        let primary = Self::extract_http_window(rate_limit.get("primary_window"), now);
        let secondary = Self::extract_http_window(rate_limit.get("secondary_window"), now);
        let windows = Self::classify_windows(primary, secondary, now);
        if windows.is_empty() {
            return Err(ProviderError::Unavailable(
                "Codex reported no rate-limit windows for this account.".into(),
            ));
        }

        let mut facts = Vec::new();
        if let Some(avail) = doc
            .get("rate_limit_reset_credits")
            .and_then(|c| c.get("available_count"))
            .and_then(json_f64)
            .filter(|&v| v >= 0.0)
        {
            facts.push(UsageFact::new(
                "Reset credits",
                format!("{} available", avail.round() as i64),
            ));
        }
        if let Some(credits) = doc.get("credits") {
            if credits.get("unlimited").and_then(Value::as_bool) == Some(true) {
                facts.push(UsageFact::new("Credits", "Unlimited"));
            } else if credits.get("has_credits").and_then(Value::as_bool) == Some(true) {
                if let Some(bal) = credits.get("balance") {
                    if let Some(s) = non_blank_str(bal) {
                        facts.push(UsageFact::new("Credits", s));
                    } else if let Some(n) = json_f64(bal) {
                        facts.push(UsageFact::new("Credits", format!("{n}")));
                    }
                }
            }
        }

        Ok(ProviderReading {
            windows,
            plan_name: doc
                .get("plan_type")
                .and_then(non_blank_str)
                .map(capitalize_plan),
            account_label: doc.get("email").and_then(non_blank_str).map(str::to_string),
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }

    fn extract_http_window(val: Option<&Value>, now: DateTime<Utc>) -> Option<WindowReport> {
        let obj = val?;
        let used_percent = obj.get("used_percent").and_then(json_f64)?;
        let resets_at = obj.get("reset_at").and_then(parse_json_date).or_else(|| {
            obj.get("reset_after_seconds")
                .and_then(json_f64)
                .map(|s| now + chrono::Duration::milliseconds((s * 1000.0).round() as i64))
        });
        let length_seconds = obj
            .get("limit_window_seconds")
            .and_then(json_f64)
            .filter(|&v| v > 0.0);
        Some(WindowReport {
            used_percent,
            length_seconds,
            resets_at,
        })
    }

    fn classify_windows(
        primary: Option<WindowReport>,
        secondary: Option<WindowReport>,
        now: DateTime<Utc>,
    ) -> Vec<QuotaWindow> {
        let mut candidates: Vec<(QuotaWindow, bool)> = Vec::new();
        if let Some(p) = primary {
            let stated = p.length_seconds.is_some();
            candidates.push((
                Self::build_window(p, StandardWindow::FiveHour.duration(), now),
                stated,
            ));
        }
        if let Some(s) = secondary {
            let stated = s.length_seconds.is_some();
            candidates.push((
                Self::build_window(s, StandardWindow::Weekly.duration(), now),
                stated,
            ));
        }

        let mut unique: Vec<(QuotaWindow, bool)> = Vec::new();
        for (win, stated) in candidates {
            if let Some(existing) = unique.iter_mut().find(|(w, _)| w.id == win.id) {
                if stated && !existing.1 {
                    *existing = (win, stated);
                }
            } else {
                unique.push((win, stated));
            }
        }
        unique.sort_by_key(|(w, _)| w.kind.sort_rank());
        unique.into_iter().map(|(w, _)| w).collect()
    }

    fn build_window(report: WindowReport, default_len: f64, now: DateTime<Utc>) -> QuotaWindow {
        let len = report.length_seconds.unwrap_or(default_len);
        let used = report.used_percent / 100.0;
        let (id, kind, title) = if (len - StandardWindow::FiveHour.duration()).abs() < 1.0 {
            (
                StandardWindow::FiveHour.id().to_string(),
                WindowKind::FiveHour,
                StandardWindow::FiveHour.title().to_string(),
            )
        } else if (len - StandardWindow::Weekly.duration()).abs() < 1.0 {
            (
                StandardWindow::Weekly.id().to_string(),
                WindowKind::Weekly,
                StandardWindow::Weekly.title().to_string(),
            )
        } else if (len - StandardWindow::Daily.duration()).abs() < 1.0 {
            (
                StandardWindow::Daily.id().to_string(),
                WindowKind::Daily,
                StandardWindow::Daily.title().to_string(),
            )
        } else {
            let title = if (len % 86_400.0).abs() < 1.0 {
                format!("{}-day window", (len / 86_400.0).round() as i64)
            } else {
                format!("{}-hour window", (len / 3600.0).round() as i64)
            };
            (
                format!("window_{}", len.round() as i64),
                WindowKind::Custom,
                title,
            )
        };

        let mut w = QuotaWindow::new(id, kind, title, used);
        w.duration = Some(len);
        w.resets_at = report.resets_at;

        if report.used_percent <= 0.0 {
            if let Some(r) = w.resets_at {
                let delta = (r - now).num_milliseconds() as f64 / 1000.0;
                if (delta - len).abs() <= Self::NOT_STARTED_TOLERANCE_SECS {
                    w.resets_at = None;
                    w.note = Some(WindowNotes::NOT_STARTED.to_string());
                }
            }
        }
        w
    }

    async fn read_via_cli_bridge(
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let cli = account
            .setting(ProviderSettingKey::CLI_PATH)
            .map(|p| env.expand_tilde(p))
            .or_else(|| env.processes.locate("codex"))
            .ok_or_else(|| {
                ProviderError::NeedsAuthentication(
                    "Your Codex session expired. Run `codex login` to sign in again.".into(),
                )
            })?;

        let home = Self::codex_home(account, env);
        let default_home = env.home(&[".codex"]);
        let home_str = home.to_string_lossy().to_string();
        let env_overrides: Vec<(&str, &str)> = if home != default_home {
            vec![("CODEX_HOME", home_str.as_str())]
        } else {
            vec![]
        };

        let request_lines = vec![
            r#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"clientInfo":{"name":"cupo","title":"Cupo","version":"1.0"}}}"#.to_string(),
            r#"{"jsonrpc":"2.0","method":"initialized"}"#.to_string(),
            r#"{"jsonrpc":"2.0","id":1,"method":"account/rateLimits/read"}"#.to_string(),
        ];

        let lines = env
            .processes
            .converse(
                &cli,
                &["app-server"],
                &env_overrides,
                &request_lines,
                Duration::from_secs(30),
                Box::new(|line| {
                    serde_json::from_str::<Value>(line)
                        .ok()
                        .and_then(|v| v.get("id").and_then(Value::as_i64))
                        == Some(1)
                }),
            )
            .await
            .map_err(|err| match err {
                ProviderError::NotInstalled(_) => ProviderError::NeedsAuthentication(
                    "Your Codex session expired. Run `codex login` to sign in again.".into(),
                ),
                other => other,
            })?;

        let reply = lines
            .iter()
            .filter_map(|l| serde_json::from_str::<Value>(l).ok())
            .find(|v| v.get("id").and_then(Value::as_i64) == Some(1))
            .ok_or_else(|| ProviderError::Network("The Codex CLI did not reply in time.".into()))?;

        Self::map_app_server_reply(&reply, env.now())
    }

    pub fn map_app_server_reply(
        reply: &Value,
        now: DateTime<Utc>,
    ) -> Result<ProviderReading, ProviderError> {
        if let Some(err) = reply.get("error") {
            if !err.is_null() {
                return Err(ProviderError::NeedsAuthentication(
                    "Run `codex login` to sign in again.".into(),
                ));
            }
        }
        let result = reply
            .get("result")
            .and_then(Value::as_object)
            .ok_or_else(|| {
                ProviderError::InvalidResponse("Codex CLI returned an unreadable reply.".into())
            })?;
        let limits = result.get("rateLimits").unwrap_or(&Value::Null);
        let extract = |v: Option<&Value>| -> Option<WindowReport> {
            let obj = v?;
            let used_percent = obj.get("usedPercent").and_then(json_f64)?;
            let length_seconds = obj
                .get("windowDurationMins")
                .and_then(json_f64)
                .filter(|&m| m > 0.0)
                .map(|m| m * 60.0);
            let resets_at = obj
                .get("resetsAt")
                .and_then(json_f64)
                .and_then(datetime_from_unix_f64);
            Some(WindowReport {
                used_percent,
                length_seconds,
                resets_at,
            })
        };
        let windows = Self::classify_windows(
            extract(limits.get("primary")),
            extract(limits.get("secondary")),
            now,
        );
        if windows.is_empty() {
            return Err(ProviderError::Unavailable(
                "Codex reported no rate-limit windows for this account.".into(),
            ));
        }

        let mut facts = Vec::new();
        if let Some(avail) = result
            .get("rateLimitResetCredits")
            .and_then(|c| c.get("availableCount"))
            .and_then(json_f64)
            .filter(|&v| v >= 0.0)
        {
            facts.push(UsageFact::new(
                "Reset credits",
                format!("{} available", avail.round() as i64),
            ));
        }

        Ok(ProviderReading {
            windows,
            plan_name: limits
                .get("planType")
                .and_then(non_blank_str)
                .map(capitalize_plan),
            account_label: None,
            facts,
            source: SnapshotSource::CliBridge,
            data_as_of: None,
        })
    }
}

fn capitalize_plan(raw: &str) -> String {
    let mut chars = raw.chars();
    match chars.next() {
        None => String::new(),
        Some(first) => first.to_uppercase().to_string() + chars.as_str(),
    }
}

#[async_trait]
impl UsageProvider for CodexProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::Codex
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env.files.exists(&env.home(&[".codex", "auth.json"])) {
            DetectionResult::found("Signed in — credentials found in ~/.codex.")
        } else {
            DetectionResult::not_found("Run `codex login` to sign in to Codex.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let home = Self::codex_home(account, env);
        match Self::load_sign_in(&home, env)? {
            CodexSignIn::ApiKeyOnly => Err(ProviderError::Unavailable(
                "Codex is signed in with an API key, which has no ChatGPT usage windows.".into(),
            )),
            CodexSignIn::SignedOut => Err(ProviderError::NeedsAuthentication(
                "Run `codex login` to sign in again.".into(),
            )),
            CodexSignIn::ChatGpt {
                access_token,
                account_id,
            } => {
                let mut headers = BTreeMap::new();
                headers.insert(
                    "Authorization".to_string(),
                    format!("Bearer {}", access_token.expose()),
                );
                headers.insert("Accept".to_string(), "application/json".to_string());
                headers.insert("User-Agent".to_string(), env.user_agent.clone());
                if let Some(aid) = account_id {
                    headers.insert("chatgpt-account-id".to_string(), aid);
                }
                let resp = env
                    .http
                    .send(HttpRequest::get(Self::USAGE_URL, headers))
                    .await?;
                match resp.status {
                    200 => Self::map_usage_body(&resp.body, env.now()),
                    401 | 403 => Self::read_via_cli_bridge(account, env).await,
                    429 => Err(ProviderError::RateLimited {
                        retry_after: resp.retry_after(env.now()),
                    }),
                    503 => {
                        if let Some(ra) = resp.retry_after(env.now()) {
                            Err(ProviderError::RateLimited {
                                retry_after: Some(ra),
                            })
                        } else {
                            Err(ProviderError::Network(
                                "ChatGPT's usage endpoint is temporarily unavailable.".into(),
                            ))
                        }
                    }
                    500..=599 => Err(ProviderError::Network(
                        "ChatGPT's usage endpoint is temporarily unavailable.".into(),
                    )),
                    other => Err(ProviderError::InvalidResponse(format!(
                        "Codex returned unexpected HTTP status {other}."
                    ))),
                }
            }
        }
    }
}
