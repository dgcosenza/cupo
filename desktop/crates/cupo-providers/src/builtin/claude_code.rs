//! Claude Code provider: OS credential store / `~/.claude/.credentials.json`,
//! `GET https://api.anthropic.com/api/oauth/usage`, `claude -p /usage` renewal.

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

use crate::env::{HttpRequest, HttpResponse, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct ClaudeCodeProvider;

struct ClaudeSession {
    access_token: SecretString,
    expires_at: Option<DateTime<Utc>>,
    subscription_type: Option<String>,
    rate_limit_tier: Option<String>,
}

impl ClaudeSession {
    const RENEWAL_MARGIN_SECS: i64 = 60;

    fn is_expired(&self, now: DateTime<Utc>) -> bool {
        self.expires_at
            .is_some_and(|exp| exp <= now + chrono::Duration::seconds(Self::RENEWAL_MARGIN_SECS))
    }

    fn plan_name(&self) -> Option<String> {
        let sub = self
            .subscription_type
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let tier = self
            .rate_limit_tier
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        if let Some(sub) = sub {
            let pretty = title_case(sub);
            if let Some(t) = tier {
                if let Some(mult) = extract_tier_multiplier(t) {
                    return Some(format!("{pretty} ({mult})"));
                }
            }
            return Some(pretty);
        }
        None
    }
}

fn extract_tier_multiplier(tier: &str) -> Option<String> {
    let lower = tier.to_ascii_lowercase();
    for token in lower.split(['_', '-', ' ']) {
        if token.ends_with('x')
            && token.len() >= 2
            && token[..token.len() - 1].bytes().all(|b| b.is_ascii_digit())
        {
            return Some(token.to_string());
        }
    }
    None
}

fn title_case(s: &str) -> String {
    s.split(['_', '-', ' '])
        .filter(|w| !w.is_empty())
        .map(|w| {
            let mut chars = w.chars();
            match chars.next() {
                None => String::new(),
                Some(first) => first.to_uppercase().to_string() + &chars.as_str().to_lowercase(),
            }
        })
        .collect::<Vec<_>>()
        .join(" ")
}

impl ClaudeCodeProvider {
    pub const USAGE_URL: &'static str = "https://api.anthropic.com/api/oauth/usage";
    pub const BETA_HEADER: &'static str = "oauth-2025-04-20";
    pub const DEFAULT_KEYCHAIN_SERVICE: &'static str = "Claude Code-credentials";
    const RENEWAL_ARGS: &'static [&'static str] = &[
        "-p",
        "/usage",
        "--output-format",
        "json",
        "--max-turns",
        "1",
        "--no-session-persistence",
    ];

    fn default_credentials_file(env: &ProviderEnv) -> PathBuf {
        env.home(&[".claude", ".credentials.json"])
    }

    fn parse_credentials(bytes: &[u8]) -> Result<ClaudeSession, ProviderError> {
        let root: Value = serde_json::from_slice(bytes).map_err(|_| {
            ProviderError::NeedsAuthentication(
                "Open Claude Code (or run `claude`) to sign in again.".into(),
            )
        })?;
        let oauth = root.get("claudeAiOauth").unwrap_or(&Value::Null);
        let token = oauth
            .get("accessToken")
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| {
                ProviderError::NeedsAuthentication(
                    "Open Claude Code (or run `claude`) to sign in again.".into(),
                )
            })?;
        let expires_at = oauth
            .get("expiresAt")
            .and_then(json_f64)
            .and_then(|ms| datetime_from_unix_f64(ms / 1000.0));
        Ok(ClaudeSession {
            access_token: SecretString::new(token),
            expires_at,
            subscription_type: oauth
                .get("subscriptionType")
                .and_then(Value::as_str)
                .map(str::to_string),
            rate_limit_tier: oauth
                .get("rateLimitTier")
                .and_then(Value::as_str)
                .map(str::to_string),
        })
    }

    async fn load_session(
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ClaudeSession, ProviderError> {
        if let Some(path) = account.setting(ProviderSettingKey::CREDENTIALS_PATH) {
            let expanded = env.expand_tilde(path);
            if !env.files.exists(&expanded) {
                return Err(ProviderError::NotInstalled(
                    "Claude Code credentials were not found.".into(),
                ));
            }
            let bytes = env.files.read_bytes(&expanded).unwrap_or_default();
            return Self::parse_credentials(&bytes);
        }

        let service = account
            .setting(ProviderSettingKey::KEYCHAIN_SERVICE)
            .unwrap_or(Self::DEFAULT_KEYCHAIN_SERVICE);
        if let Some(secret) = env.secrets.get_secret(service, None).await? {
            return Self::parse_credentials(secret.expose().as_bytes());
        }

        let file = Self::default_credentials_file(env);
        if !env.files.exists(&file) {
            return Err(ProviderError::NotInstalled(
                "Claude Code credentials were not found.".into(),
            ));
        }
        let bytes = env.files.read_bytes(&file).unwrap_or_default();
        Self::parse_credentials(&bytes)
    }

    async fn renew_session(
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ClaudeSession, ProviderError> {
        let cli = account
            .setting(ProviderSettingKey::CLI_PATH)
            .map(|p| env.expand_tilde(p))
            .or_else(|| env.processes.locate("claude"))
            .ok_or_else(|| {
                ProviderError::NeedsAuthentication(
                    "Your Claude Code session expired. Run `claude` to sign in again.".into(),
                )
            })?;
        let _ = env
            .processes
            .run(&cli, Self::RENEWAL_ARGS, &[], Duration::from_secs(45))
            .await;
        let renewed = Self::load_session(account, env).await?;
        if renewed.is_expired(env.now()) {
            return Err(ProviderError::NeedsAuthentication(
                "Your Claude Code session expired. Run `claude` to sign in again.".into(),
            ));
        }
        Ok(renewed)
    }

    async fn send_usage_request(
        token: &SecretString,
        env: &ProviderEnv,
    ) -> Result<HttpResponse, ProviderError> {
        let mut headers = BTreeMap::new();
        headers.insert(
            "Authorization".to_string(),
            format!("Bearer {}", token.expose()),
        );
        headers.insert("anthropic-beta".to_string(), Self::BETA_HEADER.to_string());
        headers.insert("User-Agent".to_string(), env.user_agent.clone());
        headers.insert("Accept".to_string(), "application/json".to_string());
        env.http
            .send(HttpRequest::get(Self::USAGE_URL, headers))
            .await
    }

    pub fn map_usage_body(
        body: &[u8],
        plan_name: Option<String>,
    ) -> Result<ProviderReading, ProviderError> {
        let root: Value = serde_json::from_slice(body).map_err(|_| {
            ProviderError::InvalidResponse(
                "Claude Code sent a response Cupo could not read.".into(),
            )
        })?;
        if !root.is_object() {
            return Err(ProviderError::InvalidResponse(
                "Claude Code sent a response Cupo could not read.".into(),
            ));
        }

        let windows = Self::extract_windows(&root);
        if windows.is_empty() {
            return Err(ProviderError::Unavailable(
                "Claude Code reported no usage limits for this account.".into(),
            ));
        }

        let mut facts = Vec::new();
        if let Some(rows) = root
            .get("seven_day_breakdown")
            .and_then(|b| b.get("rows"))
            .and_then(Value::as_array)
        {
            let shares: Vec<String> = rows.iter().filter_map(Self::product_share).collect();
            if !shares.is_empty() {
                facts.push(UsageFact::new(
                    "Weekly usage by product",
                    shares.join(" · "),
                ));
            }
        }
        if let Some(extra) = root.get("extra_usage") {
            if extra.get("is_enabled").and_then(Value::as_bool) == Some(true) {
                let value = match extra.get("utilization").and_then(json_f64) {
                    Some(u) if u >= 0.0 => {
                        format!("{}% of the monthly limit used", u.round() as i64)
                    }
                    _ => "Enabled".to_string(),
                };
                facts.push(UsageFact::new("Extra usage", value));
            }
        }

        Ok(ProviderReading {
            windows,
            plan_name,
            account_label: None,
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }

    fn extract_windows(root: &Value) -> Vec<QuotaWindow> {
        // 1. Prefer `limits` array when present and yields at least one window.
        if let Some(arr) = root.get("limits").and_then(Value::as_array) {
            let mut from_limits: Vec<QuotaWindow> = Vec::new();
            for entry in arr {
                if let Some(w) = Self::limit_window(entry, root) {
                    if !from_limits.iter().any(|existing| existing.id == w.id) {
                        from_limits.push(w);
                    }
                }
            }
            if !from_limits.is_empty() {
                return from_limits;
            }
        }

        // 2. Fall back to top-level named fields.
        let mut windows = Vec::new();
        if let Some(w) = Self::named_standard(root.get("five_hour"), StandardWindow::FiveHour) {
            windows.push(w);
        }
        if let Some(w) = Self::named_standard(root.get("seven_day"), StandardWindow::Weekly) {
            windows.push(w);
        }
        if let Some(w) =
            Self::model_window(root.get("seven_day_opus"), "weekly_opus", "Weekly · Opus")
        {
            windows.push(w);
        }
        if let Some(w) = Self::model_window(
            root.get("seven_day_sonnet"),
            "weekly_sonnet",
            "Weekly · Sonnet",
        ) {
            windows.push(w);
        }
        windows
    }

    fn limit_window(entry: &Value, root: &Value) -> Option<QuotaWindow> {
        let percent = entry.get("percent").and_then(json_f64)?;
        let kind = entry.get("kind").and_then(Value::as_str).unwrap_or("");
        if kind == "session" {
            let resets = entry
                .get("resets_at")
                .filter(|v| !v.is_null())
                .or_else(|| root.get("five_hour").and_then(|f| f.get("resets_at")));
            return Some(Self::make_window(
                StandardWindow::FiveHour.id(),
                StandardWindow::FiveHour.kind(),
                StandardWindow::FiveHour.title(),
                percent,
                resets,
                StandardWindow::FiveHour.duration(),
            ));
        }
        if kind == "weekly_all" {
            let resets = entry
                .get("resets_at")
                .filter(|v| !v.is_null())
                .or_else(|| root.get("seven_day").and_then(|f| f.get("resets_at")));
            return Some(Self::make_window(
                StandardWindow::Weekly.id(),
                StandardWindow::Weekly.kind(),
                StandardWindow::Weekly.title(),
                percent,
                resets,
                StandardWindow::Weekly.duration(),
            ));
        }
        if entry.get("group").and_then(Value::as_str) != Some("weekly") {
            return None;
        }
        let key = entry.get("scope").and_then(non_blank_str).unwrap_or(kind);
        if key.is_empty() {
            return None;
        }
        Some(Self::make_window(
            &format!("weekly_{key}"),
            WindowKind::Weekly,
            &format!("Weekly · {}", title_case(key)),
            percent,
            entry.get("resets_at"),
            StandardWindow::Weekly.duration(),
        ))
    }

    fn named_standard(field: Option<&Value>, std_win: StandardWindow) -> Option<QuotaWindow> {
        let obj = field?;
        let percent = obj.get("utilization").and_then(json_f64)?;
        Some(Self::make_window(
            std_win.id(),
            std_win.kind(),
            std_win.title(),
            percent,
            obj.get("resets_at"),
            std_win.duration(),
        ))
    }

    fn model_window(field: Option<&Value>, id: &str, title: &str) -> Option<QuotaWindow> {
        let obj = field?;
        let percent = obj.get("utilization").and_then(json_f64)?;
        Some(Self::make_window(
            id,
            WindowKind::Weekly,
            title,
            percent,
            obj.get("resets_at"),
            StandardWindow::Weekly.duration(),
        ))
    }

    fn make_window(
        id: &str,
        kind: WindowKind,
        title: &str,
        percent: f64,
        resets_field: Option<&Value>,
        duration: f64,
    ) -> QuotaWindow {
        let parsed_date = resets_field.and_then(parse_json_date);
        let is_explicit_null = resets_field.is_some_and(Value::is_null);
        let not_started = is_explicit_null && percent == 0.0;
        let mut w = QuotaWindow::new(id, kind, title, percent / 100.0);
        w.resets_at = parsed_date;
        w.duration = Some(duration);
        if not_started {
            w.note = Some(WindowNotes::NOT_STARTED.to_string());
        }
        w
    }

    fn product_share(row: &Value) -> Option<String> {
        let percent = row.get("percent").and_then(json_f64)?;
        if !percent.is_finite() || percent <= 0.0 {
            return None;
        }
        let name = row
            .get("display_name")
            .and_then(non_blank_str)
            .map(str::to_string)
            .or_else(|| row.get("key").and_then(non_blank_str).map(title_case))?;
        let whole = percent.round().min(100.0);
        if whole < 1.0 {
            Some(format!("{name} <1%"))
        } else {
            Some(format!("{name} {}%", whole as i64))
        }
    }
}

#[async_trait]
impl UsageProvider for ClaudeCodeProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::ClaudeCode
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env
            .secrets
            .has_secret(Self::DEFAULT_KEYCHAIN_SERVICE, None)
            .await
        {
            return DetectionResult::found(
                "Signed in — credentials found in the credential store.",
            );
        }
        if env.files.exists(&Self::default_credentials_file(env)) {
            return DetectionResult::found("Signed in — credentials found in ~/.claude.");
        }
        DetectionResult::not_found("Claude Code credentials were not found.")
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let mut renewed = false;
        let mut session = Self::load_session(account, env).await?;
        if session.is_expired(env.now()) {
            renewed = true;
            session = Self::renew_session(account, env).await?;
        }

        let mut response = Self::send_usage_request(&session.access_token, env).await?;
        if response.status == 401 {
            if !renewed {
                session = Self::renew_session(account, env).await?;
                response = Self::send_usage_request(&session.access_token, env).await?;
            }
            if response.status == 401 {
                return Err(ProviderError::NeedsAuthentication(
                    "Your Claude Code session was rejected. Run `claude` to sign in again.".into(),
                ));
            }
        }

        match response.status {
            200 => Self::map_usage_body(&response.body, session.plan_name()),
            403 => Err(ProviderError::Unavailable(
                "This Claude account does not have access to usage reporting.".into(),
            )),
            429 => Err(ProviderError::RateLimited {
                retry_after: response.retry_after(env.now()),
            }),
            503 => {
                if let Some(ra) = response.retry_after(env.now()) {
                    Err(ProviderError::RateLimited {
                        retry_after: Some(ra),
                    })
                } else {
                    Err(ProviderError::Network(
                        "Anthropic's usage endpoint is temporarily unavailable.".into(),
                    ))
                }
            }
            500..=599 => Err(ProviderError::Network(
                "Anthropic's usage endpoint is temporarily unavailable.".into(),
            )),
            other => Err(ProviderError::InvalidResponse(format!(
                "Claude Code returned unexpected HTTP status {other}."
            ))),
        }
    }
}
