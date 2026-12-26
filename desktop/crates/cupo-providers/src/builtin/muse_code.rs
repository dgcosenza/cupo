//! Meta Muse Code (`ProviderKind::MuseCode`) multi-layer provider with 100% parity
//! across macOS Swift, Windows 11, and Linux Hyprland (Omarchy/CachyOS):
//! 1. Live HTTP quota via `POST https://api.meta.ai/muse-code/key` (`dca:` device-code token)
//! 2. `muse usage` CLI fallback (JSON or text output) when no token is directly readable
//! 3. Local session log token aggregation from `~/.local/share/muse/sessions/` (or `%LOCALAPPDATA%\muse\sessions`)
//! 4. Manual tracking fallback (5-hour & weekly windows) when unauthenticated, auto-upgrading once signed in.

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::time::Duration;

use async_trait::async_trait;
use chrono::{DateTime, TimeZone, Utc};
use regex::Regex;
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    parse_flex_datetime, AgentAccount, DetectionResult, ProviderError, ProviderKind,
    ProviderReading, QuotaWindow, ReadingState, SnapshotSource, UsageFact, WindowKind,
};
use cupo_core::presentation::{StandardWindow, TokenFormatter, WindowNotes};

use crate::builtin::manual::map_manual_reading;
use crate::env::{HttpRequest, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct MuseCodeProvider;

struct MuseCodeCredential {
    token: SecretString,
    account_label: Option<String>,
    plan_hint: Option<String>,
}

impl MuseCodeCredential {
    fn is_device_code(&self) -> bool {
        self.token.expose().starts_with("dca:")
    }

    fn is_inference_key(&self) -> bool {
        self.token.expose().starts_with("LLM_")
    }
}

impl MuseCodeProvider {
    pub const ENDPOINT_URL: &'static str = "https://api.meta.ai/muse-code/key";
    pub const DEFAULT_KEYCHAIN_SERVICE: &'static str = "ai.meta.dev.credentials";
    pub const CREDENTIAL_FILES: &'static [&'static str] =
        &["auth.json", "credentials.json", "settings.json"];
    pub const ENV_TOKEN_KEYS: &'static [&'static str] =
        &["MUSE_TOKEN", "META_API_KEY", "MODEL_API_KEY"];
    pub const DEFAULT_WINDOW_SECS: f64 = 18_000.0;
    pub const DEFAULT_WEEKLY_SECS: f64 = 7.0 * 86_400.0;
    const MAX_SESSION_FILES: usize = 200;
    const MAX_SESSION_FILE_BYTES: u64 = 16 * 1024 * 1024;
    const MODEL_DISPLAY_LIMIT: usize = 3;

    pub fn normalize_tier(raw: Option<&str>) -> Option<String> {
        let trimmed = raw?.trim();
        if trimmed.is_empty() {
            return None;
        }
        let lower = trimmed.to_ascii_lowercase().replace(['-', ' '], "_");
        match lower.as_str() {
            "everyday_usage" | "everyday" => Some("Everyday".into()),
            "high_usage" | "high" => Some("High".into()),
            "power_usage" | "power" => Some("Power".into()),
            "maximum_usage" | "maximum" | "max_usage" | "max" => Some("Maximum".into()),
            "contributor" | "contributor_usage" | "oss_contributor" => Some("Contributor".into()),
            "free" | "free_usage" | "free_tier" => Some("Free".into()),
            _ => {
                let base = lower.strip_suffix("_usage").unwrap_or(&lower);
                let words: Vec<String> = base
                    .split('_')
                    .filter(|p| !p.is_empty())
                    .map(|p| {
                        let mut chars = p.chars();
                        match chars.next() {
                            Some(first) => {
                                format!("{}{}", first.to_ascii_uppercase(), chars.as_str())
                            }
                            None => String::new(),
                        }
                    })
                    .collect();
                if words.is_empty() {
                    Some(trimmed.to_string())
                } else {
                    Some(words.join(" "))
                }
            }
        }
    }

    fn config_dirs(account: Option<&AgentAccount>, env: &ProviderEnv) -> Vec<PathBuf> {
        if let Some(acc) = account {
            if let Some(override_dir) = acc
                .setting(ProviderSettingKey::CONFIG_DIR)
                .or_else(|| acc.setting(ProviderSettingKey::HOME_PATH))
            {
                return vec![env.expand_tilde(override_dir)];
            }
        }
        let mut dirs = Vec::new();
        let mut seen = BTreeSet::new();
        let mut push_unique = |p: PathBuf| {
            if seen.insert(p.clone()) {
                dirs.push(p);
            }
        };
        if let Some(xdg) = env.env_var("XDG_CONFIG_HOME") {
            push_unique(env.expand_tilde(xdg).join("muse"));
        }
        push_unique(env.home(&[".config", "muse"]));
        if let Some(appdata) = env.env_var("APPDATA") {
            push_unique(PathBuf::from(appdata).join("muse"));
        }
        push_unique(env.home(&[".muse"]));
        dirs
    }

    fn session_dirs(account: Option<&AgentAccount>, env: &ProviderEnv) -> Vec<PathBuf> {
        let mut dirs = Vec::new();
        let mut seen = BTreeSet::new();
        let mut push_unique = |p: PathBuf| {
            if seen.insert(p.clone()) {
                dirs.push(p);
            }
        };
        if let Some(acc) = account {
            if let Some(override_dir) = acc
                .setting(ProviderSettingKey::CONFIG_DIR)
                .or_else(|| acc.setting(ProviderSettingKey::HOME_PATH))
            {
                push_unique(env.expand_tilde(override_dir).join("sessions"));
            }
        }
        if let Some(xdg_data) = env.env_var("XDG_DATA_HOME") {
            push_unique(env.expand_tilde(xdg_data).join("muse").join("sessions"));
        }
        push_unique(env.home(&[".local", "share", "muse", "sessions"]));
        if let Some(local_app_data) = env.env_var("LOCALAPPDATA") {
            push_unique(PathBuf::from(local_app_data).join("muse").join("sessions"));
        }
        dirs
    }

    fn locate_cli(account: Option<&AgentAccount>, env: &ProviderEnv) -> Option<PathBuf> {
        if let Some(acc) = account {
            if let Some(override_bin) = acc
                .setting(ProviderSettingKey::BINARY_PATH)
                .or_else(|| acc.setting(ProviderSettingKey::CLI_PATH))
            {
                let p = env.expand_tilde(override_bin);
                return env.files.exists(&p).then_some(p);
            }
        }
        if let Some(located) = env.processes.locate("muse") {
            return Some(located);
        }
        let mut candidates = vec![
            env.home(&[".local", "bin", "muse"]),
            PathBuf::from("/opt/homebrew/bin/muse"),
            PathBuf::from("/usr/local/bin/muse"),
        ];
        if let Some(local) = env.env_var("LOCALAPPDATA") {
            candidates.push(
                PathBuf::from(local)
                    .join("Programs")
                    .join("muse")
                    .join("muse.exe"),
            );
        }
        candidates.into_iter().find(|p| env.files.exists(p))
    }

    fn has_config_file(env: &ProviderEnv) -> bool {
        for dir in Self::config_dirs(None, env) {
            for name in Self::CREDENTIAL_FILES {
                if env.files.exists(&dir.join(name)) {
                    return true;
                }
            }
        }
        false
    }

    fn has_env_token(env: &ProviderEnv) -> bool {
        Self::ENV_TOKEN_KEYS
            .iter()
            .any(|k| env.env_var(k).is_some())
    }

    async fn resolve_credential(
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Option<MuseCodeCredential> {
        let mut candidates = Vec::new();

        for dir in Self::config_dirs(Some(account), env) {
            for name in Self::CREDENTIAL_FILES {
                let file = dir.join(name);
                if env.files.exists(&file) {
                    if let Ok(bytes) = env.files.read_bytes(&file) {
                        if let Some(cred) = Self::parse_credential_bytes(&bytes) {
                            candidates.push(cred);
                        }
                    }
                }
            }
        }

        let service = account
            .setting(ProviderSettingKey::KEYCHAIN_SERVICE)
            .unwrap_or(Self::DEFAULT_KEYCHAIN_SERVICE);
        if let Ok(Some(secret)) = env.secrets.get_secret(service, None).await {
            if let Some(cred) = Self::parse_credential_bytes(secret.expose().as_bytes()) {
                candidates.push(cred);
            }
        }

        for &key in Self::ENV_TOKEN_KEYS {
            if let Some(val) = env.env_var(key) {
                candidates.push(MuseCodeCredential {
                    token: SecretString::new(val.trim()),
                    account_label: None,
                    plan_hint: None,
                });
            }
        }

        if let Some(pos) = candidates
            .iter()
            .position(MuseCodeCredential::is_device_code)
        {
            return Some(candidates.swap_remove(pos));
        }
        candidates.into_iter().next()
    }

    fn parse_credential_bytes(bytes: &[u8]) -> Option<MuseCodeCredential> {
        let text = String::from_utf8_lossy(bytes).trim().to_string();
        if text.is_empty() {
            return None;
        }
        if text.starts_with('{') {
            if let Ok(root) = serde_json::from_str::<Value>(&text) {
                return Self::extract_credential_json(&root);
            }
        }
        Some(MuseCodeCredential {
            token: SecretString::new(text),
            account_label: None,
            plan_hint: None,
        })
    }

    fn extract_credential_json(root: &Value) -> Option<MuseCodeCredential> {
        const TOKEN_KEYS: &[&str] = &[
            "device_code_token",
            "deviceCodeToken",
            "access_token",
            "accessToken",
            "auth_token",
            "authToken",
            "token",
            "session_token",
            "sessionToken",
            "api_key",
            "apiKey",
            "key",
        ];
        const NESTED_KEYS: &[&str] = &[
            "auth",
            "credentials",
            "oauth",
            "session",
            "muse",
            "meta",
            "default",
            "account",
        ];

        let account_label = Self::find_first_str(
            root,
            &["email", "user_email", "account_email", "username"],
            NESTED_KEYS,
        );
        let plan_hint = Self::find_first_str(
            root,
            &["tier", "plan", "plan_name", "subscription_tier"],
            NESTED_KEYS,
        );

        let mut tokens = Vec::new();
        Self::collect_tokens(root, TOKEN_KEYS, NESTED_KEYS, 0, &mut tokens);

        let chosen = tokens
            .iter()
            .find(|t| t.starts_with("dca:"))
            .or_else(|| tokens.first())?;
        Some(MuseCodeCredential {
            token: SecretString::new(chosen.clone()),
            account_label,
            plan_hint,
        })
    }

    fn collect_tokens(
        val: &Value,
        token_keys: &[&str],
        nested_keys: &[&str],
        depth: usize,
        out: &mut Vec<String>,
    ) {
        if depth > 3 {
            return;
        }
        let Some(obj) = val.as_object() else {
            return;
        };
        for &k in token_keys {
            if let Some(s) = obj.get(k).and_then(non_blank_str) {
                out.push(s.to_string());
            }
        }
        for &n in nested_keys {
            if let Some(child) = obj.get(n) {
                if child.is_object() {
                    Self::collect_tokens(child, token_keys, nested_keys, depth + 1, out);
                }
            }
        }
    }

    fn find_first_str(val: &Value, keys: &[&str], nested: &[&str]) -> Option<String> {
        let obj = val.as_object()?;
        for &k in keys {
            if let Some(s) = obj.get(k).and_then(non_blank_str) {
                return Some(s.to_string());
            }
        }
        for &n in nested {
            if let Some(child) = obj.get(n).and_then(Value::as_object) {
                for &k in keys {
                    if let Some(s) = child.get(k).and_then(non_blank_str) {
                        return Some(s.to_string());
                    }
                }
            }
        }
        None
    }

    async fn fetch_live_api(
        credential: &MuseCodeCredential,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let mut headers = BTreeMap::new();
        headers.insert(
            "Authorization".into(),
            format!("Bearer {}", credential.token.expose()),
        );
        headers.insert("Content-Type".into(), "application/json".into());
        headers.insert("Accept".into(), "application/json".into());
        headers.insert("User-Agent".into(), env.user_agent.clone());

        let req = HttpRequest::post(Self::ENDPOINT_URL, headers, b"{}".to_vec());
        let resp = env.http.send(req).await?;
        let now = env.now();

        match resp.status {
            200..=299 => {
                let root: Value = serde_json::from_slice(&resp.body).map_err(|_| {
                    ProviderError::InvalidResponse(
                        "Meta Muse Code returned a response Cupo could not read.".into(),
                    )
                })?;
                Self::map_api_reading(
                    &root,
                    Some(credential),
                    account.setting(ProviderSettingKey::PLAN_NAME),
                    now,
                    SnapshotSource::LiveApi,
                )
            }
            401 | 403 => {
                if credential.is_inference_key() {
                    Err(ProviderError::NeedsAuthentication(
                        "Meta's quota endpoint requires a `muse login` device-code session (`dca:` token), not a dashboard `LLM_` inference key. Run `muse login` to sign in.".into(),
                    ))
                } else {
                    Err(ProviderError::NeedsAuthentication(
                        "Your Muse Code session has expired or was rejected. Run `muse login` to sign in again.".into(),
                    ))
                }
            }
            429 => Err(ProviderError::RateLimited {
                retry_after: resp.retry_after(now),
            }),
            500..=599 => Err(ProviderError::Network(
                "Meta Muse Code is temporarily unavailable. Try again shortly.".into(),
            )),
            status => Err(ProviderError::InvalidResponse(format!(
                "Meta Muse Code returned an unexpected status ({status})."
            ))),
        }
    }

    fn map_api_reading(
        root: &Value,
        credential: Option<&MuseCodeCredential>,
        configured_plan: Option<&str>,
        now: DateTime<Utc>,
        source: SnapshotSource,
    ) -> Result<ProviderReading, ProviderError> {
        let obj = root.as_object().ok_or_else(|| {
            ProviderError::InvalidResponse(
                "Meta Muse Code returned a response Cupo could not read.".into(),
            )
        })?;

        let auth_status = obj
            .get("auth_status")
            .or_else(|| obj.get("authStatus"))
            .and_then(non_blank_str)
            .map(str::to_ascii_lowercase);
        if let Some(ref st) = auth_status {
            if matches!(
                st.as_str(),
                "unauthenticated" | "expired" | "invalid" | "revoked"
            ) {
                if credential.is_some_and(MuseCodeCredential::is_inference_key) {
                    return Err(ProviderError::NeedsAuthentication(
                        "Meta's quota endpoint requires a `muse login` device-code session (`dca:` token), not a dashboard `LLM_` inference key. Run `muse login` to sign in.".into(),
                    ));
                }
                return Err(ProviderError::NeedsAuthentication(
                    "Your Muse Code session has expired or was rejected. Run `muse login` to sign in again.".into(),
                ));
            }
        }

        let raw_tier = obj
            .get("tier")
            .or_else(|| obj.get("plan"))
            .or_else(|| obj.get("subscription_tier"))
            .or_else(|| root.pointer("/data/tier"))
            .or_else(|| root.pointer("/subscription/tier"))
            .and_then(non_blank_str);
        let plan_name = Self::normalize_tier(raw_tier)
            .or_else(|| Self::normalize_tier(credential.and_then(|c| c.plan_hint.as_deref())))
            .or_else(|| Self::normalize_tier(configured_plan));

        let account_label = obj
            .get("email")
            .or_else(|| obj.get("user_email"))
            .or_else(|| obj.get("account_email"))
            .or_else(|| root.pointer("/user/email"))
            .and_then(non_blank_str)
            .map(str::to_string)
            .or_else(|| credential.and_then(|c| c.account_label.clone()));

        let subs_usage = obj
            .get("subs_usage")
            .or_else(|| root.pointer("/data/subs_usage"))
            .or_else(|| root.pointer("/usage/subs_usage"))
            .filter(|v| !v.is_null());

        let mut windows = Vec::new();
        let mut facts = Vec::new();

        if let Some(subs) = subs_usage.filter(|v| v.as_object().is_some_and(|m| !m.is_empty())) {
            let primary_obj = subs
                .get("five_hour")
                .or_else(|| subs.get("fiveHour"))
                .or_else(|| subs.get("session"))
                .or_else(|| subs.get("short_term"))
                .filter(|v| !v.is_null())
                .unwrap_or(subs);

            if let Some(w) = Self::parse_window(
                primary_obj,
                StandardWindow::FiveHour.id(),
                WindowKind::FiveHour,
                StandardWindow::FiveHour.title(),
                Self::DEFAULT_WINDOW_SECS,
                now,
            ) {
                windows.push(w);
            }

            if let Some(remaining) = subs
                .get("requests_remaining")
                .or_else(|| subs.get("requestsRemaining"))
                .and_then(Value::as_i64)
                .filter(|&n| n >= 0)
            {
                let limit = subs
                    .get("requests_limit")
                    .or_else(|| subs.get("requestsLimit"))
                    .and_then(Value::as_i64)
                    .filter(|&n| n > 0);
                let val = match limit {
                    Some(lim) => format!("{remaining} of {lim}"),
                    None => remaining.to_string(),
                };
                facts.push(UsageFact::new("Requests remaining", val));
            }

            let weekly_obj = subs
                .get("weekly")
                .or_else(|| subs.get("seven_day"))
                .or_else(|| subs.get("sevenDay"))
                .or_else(|| subs.get("weekly_usage"))
                .or_else(|| obj.get("weekly_usage"))
                .or_else(|| obj.get("weekly"))
                .filter(|v| !v.is_null());
            if let Some(w) = weekly_obj.and_then(|v| {
                Self::parse_window(
                    v,
                    StandardWindow::Weekly.id(),
                    WindowKind::Weekly,
                    StandardWindow::Weekly.title(),
                    Self::DEFAULT_WEEKLY_SECS,
                    now,
                )
            }) {
                windows.push(w);
            } else if let Some(w) = Self::parse_flat_weekly(subs, now) {
                windows.push(w);
            }
        } else {
            if let Some(v) = obj.get("five_hour").or_else(|| obj.get("fiveHour")) {
                if let Some(w) = Self::parse_window(
                    v,
                    StandardWindow::FiveHour.id(),
                    WindowKind::FiveHour,
                    StandardWindow::FiveHour.title(),
                    Self::DEFAULT_WINDOW_SECS,
                    now,
                ) {
                    windows.push(w);
                }
            }
            if let Some(v) = obj
                .get("weekly")
                .or_else(|| obj.get("seven_day"))
                .or_else(|| obj.get("weekly_usage"))
            {
                if let Some(w) = Self::parse_window(
                    v,
                    StandardWindow::Weekly.id(),
                    WindowKind::Weekly,
                    StandardWindow::Weekly.title(),
                    Self::DEFAULT_WEEKLY_SECS,
                    now,
                ) {
                    windows.push(w);
                }
            }
            if windows.is_empty() {
                if let Some(list) = obj.get("windows").and_then(Value::as_array) {
                    for entry in list {
                        let hint = entry
                            .get("kind")
                            .or_else(|| entry.get("id"))
                            .and_then(non_blank_str)
                            .unwrap_or("")
                            .to_ascii_lowercase();
                        let is_weekly =
                            hint.contains("week") || hint.contains("7d") || hint.contains("seven");
                        let (def_id, def_kind, def_title, def_dur) = if is_weekly {
                            (
                                StandardWindow::Weekly.id(),
                                WindowKind::Weekly,
                                StandardWindow::Weekly.title(),
                                Self::DEFAULT_WEEKLY_SECS,
                            )
                        } else {
                            (
                                StandardWindow::FiveHour.id(),
                                WindowKind::FiveHour,
                                StandardWindow::FiveHour.title(),
                                Self::DEFAULT_WINDOW_SECS,
                            )
                        };
                        if let Some(w) =
                            Self::parse_window(entry, def_id, def_kind, def_title, def_dur, now)
                        {
                            windows.push(w);
                        }
                    }
                }
            }
            if windows.is_empty() {
                if let Some(w) = Self::parse_window(
                    root,
                    StandardWindow::FiveHour.id(),
                    WindowKind::FiveHour,
                    StandardWindow::FiveHour.title(),
                    Self::DEFAULT_WINDOW_SECS,
                    now,
                ) {
                    windows.push(w);
                }
            }
            if let Some(remaining) = obj
                .get("requests_remaining")
                .or_else(|| obj.get("requestsRemaining"))
                .and_then(Value::as_i64)
                .filter(|&n| n >= 0)
            {
                facts.push(UsageFact::new("Requests remaining", remaining.to_string()));
            }
        }

        // Idle window handling: authenticated (or valid tier) with subs_usage omitted/null/empty.
        if windows.is_empty() {
            let is_auth = matches!(
                auth_status.as_deref(),
                Some("authenticated" | "ok" | "active")
            );
            let has_identity = is_auth || raw_tier.is_some() || obj.contains_key("subs_usage");
            if !has_identity {
                return Err(ProviderError::InvalidResponse(
                    "Meta Muse Code returned a response Cupo could not read.".into(),
                ));
            }
            let mut idle = QuotaWindow::new(
                StandardWindow::FiveHour.id(),
                WindowKind::FiveHour,
                StandardWindow::FiveHour.title(),
                0.0,
            );
            idle.duration = Some(Self::DEFAULT_WINDOW_SECS);
            idle.note = Some("No usage in current 5-hour window".into());
            windows.push(idle);
        }

        Ok(ProviderReading {
            windows,
            plan_name,
            account_label,
            facts,
            source,
            data_as_of: None,
        })
    }

    fn parse_window(
        val: &Value,
        default_id: &str,
        default_kind: WindowKind,
        default_title: &str,
        default_duration: f64,
        now: DateTime<Utc>,
    ) -> Option<QuotaWindow> {
        let obj = val.as_object()?;
        let used_fraction = Self::extract_used_fraction(val)?;

        let duration = obj
            .get("window_seconds")
            .or_else(|| obj.get("windowSeconds"))
            .or_else(|| obj.get("duration_seconds"))
            .or_else(|| obj.get("durationSeconds"))
            .and_then(json_f64)
            .filter(|&d| d.is_finite() && d > 0.0)
            .unwrap_or(default_duration);

        let (kind, id, title) = if default_kind == WindowKind::Weekly
            || (duration - Self::DEFAULT_WEEKLY_SECS).abs() <= 3_600.0
        {
            (
                WindowKind::Weekly,
                StandardWindow::Weekly.id(),
                StandardWindow::Weekly.title(),
            )
        } else if (duration - Self::DEFAULT_WINDOW_SECS).abs() <= 900.0
            || default_kind == WindowKind::FiveHour
        {
            (
                WindowKind::FiveHour,
                StandardWindow::FiveHour.id(),
                StandardWindow::FiveHour.title(),
            )
        } else if (duration - 86_400.0).abs() <= 900.0 {
            (WindowKind::Daily, "daily", "Daily")
        } else {
            (default_kind, default_id, default_title)
        };

        let mut window = QuotaWindow::new(id, kind, title, used_fraction);
        window.duration = Some(duration);
        window.resets_at = Self::extract_reset_date(val, now);
        window.note = obj.get("note").and_then(non_blank_str).map(str::to_string);
        Some(window)
    }

    fn parse_flat_weekly(subs: &Value, now: DateTime<Utc>) -> Option<QuotaWindow> {
        let obj = subs.as_object()?;
        let used_fraction = if let Some(pct) = obj
            .get("weekly_used_percent")
            .or_else(|| obj.get("weeklyUsedPercent"))
            .and_then(json_f64)
        {
            QuotaWindow::clamp(pct / 100.0)
        } else if let (Some(used), Some(limit)) = (
            obj.get("weekly_used").and_then(json_f64),
            obj.get("weekly_limit").and_then(json_f64),
        ) {
            if limit > 0.0 {
                QuotaWindow::clamp(used / limit)
            } else {
                return None;
            }
        } else {
            return None;
        };

        let duration = obj
            .get("weekly_window_seconds")
            .and_then(json_f64)
            .filter(|&d| d.is_finite() && d > 0.0)
            .unwrap_or(Self::DEFAULT_WEEKLY_SECS);
        let resets_at = obj
            .get("weekly_reset_at")
            .or_else(|| obj.get("weekly_resets_at"))
            .or_else(|| obj.get("weeklyResetAt"))
            .and_then(parse_json_date)
            .or_else(|| {
                obj.get("weekly_reset_in_seconds")
                    .or_else(|| obj.get("weeklyResetInSeconds"))
                    .and_then(json_f64)
                    .and_then(|s| Self::safe_future_date(now, s))
            });

        let mut w = QuotaWindow::new(
            StandardWindow::Weekly.id(),
            WindowKind::Weekly,
            StandardWindow::Weekly.title(),
            used_fraction,
        );
        w.duration = Some(duration);
        w.resets_at = resets_at;
        Some(w)
    }

    fn extract_used_fraction(val: &Value) -> Option<f64> {
        let obj = val.as_object()?;
        if let Some(pct) = obj
            .get("used_percent")
            .or_else(|| obj.get("usedPercent"))
            .or_else(|| obj.get("percent_used"))
            .or_else(|| obj.get("utilization"))
            .and_then(json_f64)
        {
            return Some(QuotaWindow::clamp(pct / 100.0));
        }
        if let Some(frac) = obj
            .get("used_fraction")
            .or_else(|| obj.get("usedFraction"))
            .and_then(json_f64)
        {
            return Some(QuotaWindow::clamp(frac));
        }
        if let Some(rem) = obj
            .get("remaining_percent")
            .or_else(|| obj.get("remainingPercent"))
            .and_then(json_f64)
        {
            return Some(QuotaWindow::clamp((100.0 - rem) / 100.0));
        }
        if let (Some(used), Some(limit)) = (
            obj.get("used").and_then(json_f64),
            obj.get("limit").and_then(json_f64),
        ) {
            if limit > 0.0 {
                return Some(QuotaWindow::clamp(used / limit));
            }
        }
        None
    }

    fn extract_reset_date(val: &Value, now: DateTime<Utc>) -> Option<DateTime<Utc>> {
        let obj = val.as_object()?;
        if let Some(dt) = obj
            .get("reset_at")
            .or_else(|| obj.get("resets_at"))
            .or_else(|| obj.get("resetAt"))
            .or_else(|| obj.get("resetsAt"))
            .and_then(parse_json_date)
        {
            return Some(dt);
        }
        obj.get("reset_in_seconds")
            .or_else(|| obj.get("resetInSeconds"))
            .or_else(|| obj.get("resets_in_seconds"))
            .and_then(json_f64)
            .and_then(|s| Self::safe_future_date(now, s))
    }

    /// Maximum relative reset offset accepted (10 years), preventing chrono arithmetic panics on absurd payloads.
    const MAX_RESET_SECS: f64 = 10.0 * 365.0 * 86_400.0;
    const MAX_RESET_SECS_I64: i64 = 10 * 365 * 86_400;

    fn safe_future_date(now: DateTime<Utc>, seconds: f64) -> Option<DateTime<Utc>> {
        if !seconds.is_finite() || !(0.0..=Self::MAX_RESET_SECS).contains(&seconds) {
            return None;
        }
        let millis = (seconds * 1000.0).round() as i64;
        chrono::Duration::try_milliseconds(millis).and_then(|d| now.checked_add_signed(d))
    }

    async fn fetch_cli(
        executable: &Path,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Option<ProviderReading> {
        let out = env
            .processes
            .run(
                executable,
                &["usage"],
                &[("NO_COLOR", "1"), ("TERM", "dumb")],
                Duration::from_secs(15),
            )
            .await
            .ok()?;
        if out.exit_code != 0 {
            return None;
        }
        Self::parse_cli_output(
            &out.stdout_str(),
            account.setting(ProviderSettingKey::PLAN_NAME),
            env.now(),
        )
    }

    pub fn parse_cli_output(
        raw: &str,
        configured_plan: Option<&str>,
        now: DateTime<Utc>,
    ) -> Option<ProviderReading> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return None;
        }

        // 1. JSON payload (whole stdout or one JSON line)
        if trimmed.starts_with('{') {
            if let Ok(val) = serde_json::from_str::<Value>(trimmed) {
                if let Ok(reading) = Self::map_api_reading(
                    &val,
                    None,
                    configured_plan,
                    now,
                    SnapshotSource::CliBridge,
                ) {
                    return Some(reading);
                }
            }
        }
        for line in trimmed.lines() {
            let cand = line.trim();
            if cand.starts_with('{') {
                if let Ok(val) = serde_json::from_str::<Value>(cand) {
                    if let Ok(reading) = Self::map_api_reading(
                        &val,
                        None,
                        configured_plan,
                        now,
                        SnapshotSource::CliBridge,
                    ) {
                        return Some(reading);
                    }
                }
            }
        }

        // 2. Human-readable CLI text
        static ANSI_RE: OnceLock<Regex> = OnceLock::new();
        static PCT_RE: OnceLock<Regex> = OnceLock::new();
        static REQ_RE: OnceLock<Regex> = OnceLock::new();
        static ISO_RE: OnceLock<Regex> = OnceLock::new();
        static DUR_RE: OnceLock<Regex> = OnceLock::new();

        let ansi_re = ANSI_RE
            .get_or_init(|| Regex::new(r"\x1B\[[0-9;]*[A-Za-z]").expect("ansi regex must compile"));
        let pct_re = PCT_RE
            .get_or_init(|| Regex::new(r"(\d+(?:\.\d+)?)\s*%").expect("pct regex must compile"));
        let req_re = REQ_RE.get_or_init(|| {
            Regex::new(r"(\d+)\s*(?:of|/)\s*(\d+)|\b(\d+)\b").expect("req regex must compile")
        });
        let iso_re = ISO_RE.get_or_init(|| {
            Regex::new(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})")
                .expect("iso regex must compile")
        });
        let dur_re = DUR_RE.get_or_init(|| {
            Regex::new(r"(?i)(\d+)\s*(d|day|days|h|hr|hrs|hour|hours|m|min|mins|minute|minutes|s|sec|secs|second|seconds)\b")
                .expect("duration regex must compile")
        });

        let mut plan_name: Option<String> = None;
        let mut windows = Vec::new();
        let mut facts = Vec::new();
        let mut seen_ids = BTreeSet::new();

        for raw_line in trimmed.lines() {
            let line = ansi_re.replace_all(raw_line, "").trim().to_string();
            if line.is_empty() {
                continue;
            }
            let lower = line.to_ascii_lowercase();

            if plan_name.is_none() {
                for prefix in ["tier:", "plan:", "subscription:"] {
                    if let Some(idx) = lower.find(prefix) {
                        let tail = line[idx + prefix.len()..].trim();
                        let seg = tail.split(['|', '·', '(']).next().unwrap_or(tail).trim();
                        plan_name = Self::normalize_tier(Some(seg));
                        break;
                    }
                }
            }

            if lower.contains("requests remaining") || lower.contains("remaining requests") {
                if let Some(caps) = req_re.captures(&line) {
                    if let (Some(a), Some(b)) = (caps.get(1), caps.get(2)) {
                        facts.push(UsageFact::new(
                            "Requests remaining",
                            format!("{} of {}", a.as_str(), b.as_str()),
                        ));
                    } else if let Some(n) = caps.get(3) {
                        facts.push(UsageFact::new("Requests remaining", n.as_str()));
                    }
                }
                continue;
            }

            let is_five_hour = lower.contains("5-hour")
                || lower.contains("5 hour")
                || lower.contains("5h")
                || lower.contains("session");
            let is_weekly = lower.contains("weekly")
                || lower.contains("7-day")
                || lower.contains("7 day")
                || lower.contains("7d");
            if !is_five_hour && !is_weekly {
                continue;
            }

            let Some(pct) = pct_re
                .captures(&line)
                .and_then(|c| c.get(1))
                .and_then(|m| m.as_str().parse::<f64>().ok())
            else {
                continue;
            };
            let is_remaining = lower.contains("remaining") || lower.contains("left");
            let used_fraction = QuotaWindow::clamp(if is_remaining {
                (100.0 - pct) / 100.0
            } else {
                pct / 100.0
            });

            let resets_at = iso_re
                .find(&line)
                .and_then(|m| parse_flex_datetime(m.as_str()))
                .or_else(|| {
                    let slice = lower
                        .find("reset")
                        .map(|i| &line[i..])
                        .unwrap_or(line.as_str());
                    let mut secs = 0i64;
                    for cap in dur_re.captures_iter(slice) {
                        let Ok(val) = cap[1].parse::<i64>() else {
                            continue;
                        };
                        let unit = cap[2].to_ascii_lowercase();
                        if unit.starts_with('d') {
                            secs = secs.saturating_add(val.saturating_mul(86_400));
                        } else if unit.starts_with('h') {
                            secs = secs.saturating_add(val.saturating_mul(3_600));
                        } else if unit.starts_with('m') {
                            secs = secs.saturating_add(val.saturating_mul(60));
                        } else if unit.starts_with('s') {
                            secs = secs.saturating_add(val);
                        }
                    }
                    (secs > 0 && secs <= Self::MAX_RESET_SECS_I64)
                        .then(|| {
                            chrono::Duration::try_seconds(secs)
                                .and_then(|d| now.checked_add_signed(d))
                        })
                        .flatten()
                });

            let (id, kind, title, dur) = if is_weekly && !is_five_hour {
                (
                    StandardWindow::Weekly.id(),
                    WindowKind::Weekly,
                    StandardWindow::Weekly.title(),
                    Self::DEFAULT_WEEKLY_SECS,
                )
            } else {
                (
                    StandardWindow::FiveHour.id(),
                    WindowKind::FiveHour,
                    StandardWindow::FiveHour.title(),
                    Self::DEFAULT_WINDOW_SECS,
                )
            };

            if seen_ids.insert(id) {
                let mut w = QuotaWindow::new(id, kind, title, used_fraction);
                w.duration = Some(dur);
                w.resets_at = resets_at;
                windows.push(w);
            }
        }

        if windows.is_empty() {
            return None;
        }

        Some(ProviderReading {
            windows,
            plan_name: plan_name.or_else(|| Self::normalize_tier(configured_plan)),
            account_label: None,
            facts,
            source: SnapshotSource::CliBridge,
            data_as_of: None,
        })
    }

    fn session_files(account: Option<&AgentAccount>, env: &ProviderEnv) -> Vec<PathBuf> {
        let mut collected = Vec::new();
        let mut seen = BTreeSet::new();
        for dir in Self::session_dirs(account, env) {
            let Ok(children) = env.files.list_dir(&dir) else {
                continue;
            };
            for child in children {
                let ext = child
                    .extension()
                    .and_then(|e| e.to_str())
                    .map(str::to_ascii_lowercase);
                if matches!(ext.as_deref(), Some("json" | "jsonl")) {
                    if seen.insert(child.clone()) {
                        collected.push(child);
                    }
                } else if let Ok(nested) = env.files.list_dir(&child) {
                    for item in nested {
                        let next_ext = item
                            .extension()
                            .and_then(|e| e.to_str())
                            .map(str::to_ascii_lowercase);
                        if matches!(next_ext.as_deref(), Some("json" | "jsonl"))
                            && seen.insert(item.clone())
                        {
                            collected.push(item);
                        }
                    }
                }
                if collected.len() >= Self::MAX_SESSION_FILES {
                    return collected;
                }
            }
        }
        collected
    }

    fn read_local_sessions(account: &AgentAccount, env: &ProviderEnv) -> Option<ProviderReading> {
        let files = Self::session_files(Some(account), env);
        if files.is_empty() {
            return None;
        }

        let now = env.now();
        let five_hour_start = now - chrono::Duration::hours(5);
        let today_start = Utc
            .from_utc_datetime(&now.date_naive().and_hms_opt(0, 0, 0)?)
            .to_utc();
        let week_start = now - chrono::Duration::days(7);

        let mut five_h_tokens: u64 = 0;
        let mut today_tokens: u64 = 0;
        let mut week_tokens: u64 = 0;
        let mut week_reasoning: u64 = 0;
        let mut model_tokens: BTreeMap<String, u64> = BTreeMap::new();
        let mut latest: Option<DateTime<Utc>> = None;
        let mut entry_count: usize = 0;

        for file in files.iter().take(Self::MAX_SESSION_FILES) {
            if env
                .files
                .file_size(file)
                .is_some_and(|sz| sz > Self::MAX_SESSION_FILE_BYTES)
            {
                continue;
            }
            let Ok(bytes) = env.files.read_bytes(file) else {
                continue;
            };
            let mtime = env.files.modified_time(file);
            let is_jsonl = file
                .extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("jsonl"));
            let mut records = Vec::new();
            Self::parse_session_records(&bytes, is_jsonl, mtime, &mut records);

            for rec in records {
                entry_count += 1;
                let stamp = rec.timestamp.or(mtime).unwrap_or(now);
                latest = Some(match latest {
                    Some(cur) if cur >= stamp => cur,
                    _ => stamp,
                });
                if stamp > now + chrono::Duration::seconds(60) {
                    continue;
                }
                if stamp >= five_hour_start {
                    five_h_tokens = five_h_tokens.saturating_add(rec.total_tokens);
                }
                if stamp >= today_start {
                    today_tokens = today_tokens.saturating_add(rec.total_tokens);
                }
                if stamp >= week_start {
                    week_tokens = week_tokens.saturating_add(rec.total_tokens);
                    week_reasoning = week_reasoning.saturating_add(rec.reasoning_tokens);
                    if let Some(model) = rec.model {
                        *model_tokens.entry(model).or_insert(0) += rec.total_tokens;
                    }
                }
            }
        }

        if entry_count == 0 {
            return None;
        }

        let mut facts = vec![
            UsageFact::new(
                "Last 5 hours",
                format!("{} tokens", TokenFormatter::format(five_h_tokens)),
            ),
            UsageFact::new(
                "Today",
                format!("{} tokens", TokenFormatter::format(today_tokens)),
            ),
            UsageFact::new(
                "This week",
                format!("{} tokens", TokenFormatter::format(week_tokens)),
            ),
        ];
        if week_reasoning > 0 {
            facts.push(UsageFact::new(
                "Reasoning tokens",
                format!("{} tokens", TokenFormatter::format(week_reasoning)),
            ));
        }
        let mut sorted_models: Vec<(String, u64)> = model_tokens.into_iter().collect();
        sorted_models.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        let top_models: Vec<String> = sorted_models
            .into_iter()
            .take(Self::MODEL_DISPLAY_LIMIT)
            .map(|(m, _)| m)
            .collect();
        if !top_models.is_empty() {
            facts.push(UsageFact::new("Models", top_models.join(", ")));
        }

        Some(ProviderReading {
            windows: vec![],
            plan_name: Self::normalize_tier(account.setting(ProviderSettingKey::PLAN_NAME)),
            account_label: None,
            facts,
            source: SnapshotSource::LocalCache,
            data_as_of: latest,
        })
    }

    fn parse_session_records(
        bytes: &[u8],
        is_jsonl: bool,
        fallback_date: Option<DateTime<Utc>>,
        out: &mut Vec<SessionTokenRecord>,
    ) {
        if is_jsonl {
            let text = String::from_utf8_lossy(bytes);
            for raw in text.lines() {
                let line = raw.trim();
                if line.is_empty() {
                    continue;
                }
                if let Ok(val) = serde_json::from_str::<Value>(line) {
                    Self::extract_session_records(&val, None, fallback_date, out);
                }
            }
            return;
        }

        if let Ok(root) = serde_json::from_slice::<Value>(bytes) {
            Self::extract_session_records(&root, None, fallback_date, out);
            if !out.is_empty() {
                return;
            }
        }

        let text = String::from_utf8_lossy(bytes);
        for raw in text.lines() {
            let line = raw.trim();
            if line.is_empty() {
                continue;
            }
            if let Ok(val) = serde_json::from_str::<Value>(line) {
                Self::extract_session_records(&val, None, fallback_date, out);
            }
        }
    }

    fn extract_session_records(
        val: &Value,
        parent_model: Option<&str>,
        parent_date: Option<DateTime<Utc>>,
        out: &mut Vec<SessionTokenRecord>,
    ) {
        if let Some(arr) = val.as_array() {
            for item in arr {
                Self::extract_session_records(item, parent_model, parent_date, out);
            }
            return;
        }
        let Some(obj) = val.as_object() else {
            return;
        };

        let model = obj
            .get("model")
            .or_else(|| obj.get("model_id"))
            .or_else(|| obj.get("modelId"))
            .and_then(non_blank_str)
            .or(parent_model);
        let timestamp = [
            "timestamp",
            "created_at",
            "createdAt",
            "time",
            "date",
            "updated_at",
        ]
        .iter()
        .find_map(|k| obj.get(*k).and_then(parse_json_date))
        .or(parent_date);

        if let Some(usage) = obj.get("usage") {
            if let Some(rec) = Self::record_from_usage(usage, model, timestamp) {
                out.push(rec);
            }
        } else if let Some(rec) = Self::record_from_usage(val, model, timestamp) {
            out.push(rec);
        }

        for list_key in ["messages", "turns", "events", "entries", "items"] {
            if let Some(children) = obj.get(list_key).and_then(Value::as_array) {
                for child in children {
                    Self::extract_session_records(child, model, timestamp, out);
                }
            }
        }
    }

    fn record_from_usage(
        usage: &Value,
        model: Option<&str>,
        timestamp: Option<DateTime<Utc>>,
    ) -> Option<SessionTokenRecord> {
        let obj = usage.as_object()?;
        let prompt = obj
            .get("prompt_tokens")
            .or_else(|| obj.get("input_tokens"))
            .and_then(Value::as_u64);
        let completion = obj
            .get("completion_tokens")
            .or_else(|| obj.get("output_tokens"))
            .and_then(Value::as_u64);
        let direct_reasoning = obj
            .get("reasoning_tokens")
            .or_else(|| obj.get("thinking_tokens"))
            .and_then(Value::as_u64);
        let nested_reasoning = usage
            .pointer("/completion_tokens_details/reasoning_tokens")
            .or_else(|| usage.pointer("/output_tokens_details/reasoning_tokens"))
            .and_then(Value::as_u64);
        let explicit_total = obj.get("total_tokens").and_then(Value::as_u64);

        if prompt.is_none()
            && completion.is_none()
            && direct_reasoning.is_none()
            && explicit_total.is_none()
        {
            return None;
        }

        let reasoning = direct_reasoning
            .filter(|&r| r > 0)
            .or(nested_reasoning)
            .unwrap_or(0);
        let computed = prompt
            .unwrap_or(0)
            .saturating_add(completion.unwrap_or(0))
            .saturating_add(direct_reasoning.unwrap_or(0));
        let total = if computed > 0 {
            computed
        } else {
            explicit_total.unwrap_or(0)
        };
        if total == 0 {
            return None;
        }

        Some(SessionTokenRecord {
            timestamp,
            total_tokens: total,
            reasoning_tokens: reasoning,
            model: model.map(str::to_string),
        })
    }

    fn manual_fallback(account: &AgentAccount, now: DateTime<Utc>) -> ProviderReading {
        let configured_plan = Self::normalize_tier(account.setting(ProviderSettingKey::PLAN_NAME));
        if !account.manual_windows.is_empty() {
            if let Ok(mut reading) = map_manual_reading(account, now) {
                reading.plan_name = configured_plan;
                return reading;
            }
        }
        let mut five_h = QuotaWindow::new(
            StandardWindow::FiveHour.id(),
            WindowKind::FiveHour,
            StandardWindow::FiveHour.title(),
            0.0,
        )
        .with_reading(ReadingState::Missing);
        five_h.duration = Some(Self::DEFAULT_WINDOW_SECS);
        five_h.note = Some(WindowNotes::NOT_ENTERED.to_string());

        let mut weekly = QuotaWindow::new(
            StandardWindow::Weekly.id(),
            WindowKind::Weekly,
            StandardWindow::Weekly.title(),
            0.0,
        )
        .with_reading(ReadingState::Missing);
        weekly.duration = Some(Self::DEFAULT_WEEKLY_SECS);
        weekly.note = Some(WindowNotes::NOT_ENTERED.to_string());

        ProviderReading {
            windows: vec![five_h, weekly],
            plan_name: configured_plan,
            account_label: None,
            facts: vec![],
            source: SnapshotSource::Manual,
            data_as_of: None,
        }
    }
}

struct SessionTokenRecord {
    timestamp: Option<DateTime<Utc>>,
    total_tokens: u64,
    reasoning_tokens: u64,
    model: Option<String>,
}

#[async_trait]
impl UsageProvider for MuseCodeProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::MuseCode
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if Self::has_config_file(env) {
            return DetectionResult::found("Credentials found in ~/.config/muse.");
        }
        if env
            .secrets
            .exists(Self::DEFAULT_KEYCHAIN_SERVICE, None)
            .await
        {
            return DetectionResult::found(
                "Signed in — credentials found in the OS credential store.",
            );
        }
        if Self::has_env_token(env) {
            return DetectionResult::found("Muse Code credentials found in environment variables.");
        }
        if Self::locate_cli(None, env).is_some() {
            return DetectionResult::found("The `muse` CLI is installed.");
        }
        if !Self::session_files(None, env).is_empty() {
            return DetectionResult::found("Local Muse Code session logs found.");
        }
        DetectionResult::not_found(
            "Muse Code was not found. Install `muse` and run `muse login`, or add it now to track manually.",
        )
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        // 1. Live HTTP quota endpoint (`POST https://api.meta.ai/muse-code/key`)
        if let Some(credential) = Self::resolve_credential(account, env).await {
            return Self::fetch_live_api(&credential, account, env).await;
        }

        // 2. CLI fallback (`muse usage`) when no token could be read directly
        if let Some(cli) = Self::locate_cli(Some(account), env) {
            if let Some(cli_reading) = Self::fetch_cli(&cli, account, env).await {
                return Ok(cli_reading);
            }
        }

        // 3. Local session log fallback (`~/.local/share/muse/sessions/`)
        if let Some(session_reading) = Self::read_local_sessions(account, env) {
            return Ok(session_reading);
        }

        // 4. Manual tracking fallback when unauthenticated / not installed
        Ok(Self::manual_fallback(account, env.now()))
    }
}
