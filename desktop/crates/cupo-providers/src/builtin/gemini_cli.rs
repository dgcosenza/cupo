//! Gemini CLI provider: `~/.gemini/oauth_creds.json` + in-memory Google OAuth refresh
//! + `https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist` & `:retrieveUserQuota`.

use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    datetime_from_unix_f64, AgentAccount, DetectionResult, ProviderError, ProviderKind,
    ProviderReading, QuotaWindow, SnapshotSource, WindowKind,
};
use cupo_core::presentation::StandardWindow;

use crate::env::{HttpRequest, HttpResponse, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct GeminiCliProvider;

impl GeminiCliProvider {
    const TOKEN_ENDPOINT: &'static str = "https://oauth2.googleapis.com/token";
    const CODE_ASSIST_BASE: &'static str = "https://cloudcode-pa.googleapis.com/v1internal:";
    const LOAD_BODY: &'static [u8] =
        br#"{"metadata":{"ideType":"IDE_UNSPECIFIED","platform":"PLATFORM_UNSPECIFIED","pluginType":"GEMINI"}}"#;
    const DAILY_HORIZON_SECS: f64 = 26.0 * 3600.0;

    fn gemini_home(account: &AgentAccount, env: &ProviderEnv) -> PathBuf {
        account
            .setting(ProviderSettingKey::HOME_PATH)
            .map(|p| env.expand_tilde(p))
            .unwrap_or_else(|| env.home(&[".gemini"]))
    }

    fn read_json_object(path: &Path, env: &ProviderEnv) -> Option<Value> {
        let bytes = env.files.read_bytes(path).ok()?;
        let val: Value = serde_json::from_slice(&bytes).ok()?;
        if val.is_object() {
            Some(val)
        } else {
            None
        }
    }

    fn discover_oauth_client(
        cli_path: Option<&str>,
        env: &ProviderEnv,
    ) -> Option<(String, String)> {
        let exe = cli_path
            .map(|p| env.expand_tilde(p))
            .or_else(|| env.processes.locate("gemini"))?;
        let resolved = env.files.canonicalize(&exe).unwrap_or(exe);
        let dir = resolved.parent()?;

        if let Ok(entries) = env.files.list_dir(dir) {
            for child in entries {
                if child.extension().and_then(|e| e.to_str()) == Some("js") {
                    if let Some(pair) = Self::extract_oauth_client(&child, env) {
                        return Some(pair);
                    }
                }
            }
        }
        let fallback = dir
            .parent()?
            .join("node_modules")
            .join("@google")
            .join("gemini-cli-core")
            .join("dist")
            .join("src")
            .join("code_assist")
            .join("oauth2.js");
        Self::extract_oauth_client(&fallback, env)
    }

    fn extract_oauth_client(path: &Path, env: &ProviderEnv) -> Option<(String, String)> {
        let bytes = env.files.read_bytes(path).ok()?;
        let id = extract_quoted_after(&bytes, b"OAUTH_CLIENT_ID = \"")?;
        let secret = extract_quoted_after(&bytes, b"OAUTH_CLIENT_SECRET = \"")?;
        Some((id, secret))
    }

    async fn renew_access_token(
        refresh_token: Option<&str>,
        cli_path: Option<&str>,
        env: &ProviderEnv,
    ) -> Result<SecretString, ProviderError> {
        let rt = refresh_token.filter(|s| !s.is_empty()).ok_or_else(|| {
            ProviderError::NeedsAuthentication("Run `gemini` and sign in with Google.".into())
        })?;
        let (client_id, client_secret) =
            Self::discover_oauth_client(cli_path, env).ok_or_else(|| {
                ProviderError::NeedsAuthentication("Run `gemini` and sign in with Google.".into())
            })?;

        let form = form_encode(&[
            ("grant_type", "refresh_token"),
            ("client_id", &client_id),
            ("client_secret", &client_secret),
            ("refresh_token", rt),
        ]);
        let mut headers = BTreeMap::new();
        headers.insert("Accept".to_string(), "application/json".to_string());
        headers.insert(
            "Content-Type".to_string(),
            "application/x-www-form-urlencoded".to_string(),
        );
        headers.insert("User-Agent".to_string(), env.user_agent.clone());

        let resp = env
            .http
            .send(HttpRequest::post(
                Self::TOKEN_ENDPOINT,
                headers,
                form.into_bytes(),
            ))
            .await?;

        if resp.status == 400 || resp.status == 401 || resp.status == 403 {
            return Err(ProviderError::NeedsAuthentication(
                "Your Gemini CLI sign-in expired. Run `gemini` to sign in again.".into(),
            ));
        }
        if resp.status != 200 {
            return Err(Self::map_error(&resp, env.now()));
        }
        let doc: Value = serde_json::from_slice(&resp.body).map_err(|_| {
            ProviderError::InvalidResponse("Google OAuth returned an unreadable response.".into())
        })?;
        let token = doc
            .get("access_token")
            .and_then(non_blank_str)
            .ok_or_else(|| {
                ProviderError::InvalidResponse(
                    "Google OAuth response did not include an access token.".into(),
                )
            })?;
        Ok(SecretString::new(token))
    }

    async fn post_code_assist(
        method: &str,
        body: Vec<u8>,
        access_token: &SecretString,
        env: &ProviderEnv,
    ) -> Result<HttpResponse, ProviderError> {
        let url = format!("{}{}", Self::CODE_ASSIST_BASE, method);
        let mut headers = BTreeMap::new();
        headers.insert("Accept".to_string(), "application/json".to_string());
        headers.insert(
            "Authorization".to_string(),
            format!("Bearer {}", access_token.expose()),
        );
        headers.insert("Content-Type".to_string(), "application/json".to_string());
        headers.insert("User-Agent".to_string(), env.user_agent.clone());
        env.http.send(HttpRequest::post(url, headers, body)).await
    }

    fn parse_payload(resp: &HttpResponse, now: DateTime<Utc>) -> Result<Value, ProviderError> {
        if resp.status != 200 {
            return Err(Self::map_error(resp, now));
        }
        let val: Value = serde_json::from_slice(&resp.body).map_err(|_| {
            ProviderError::InvalidResponse("Gemini CLI service returned an unreadable response.".into())
        })?;
        if !val.is_object() {
            return Err(ProviderError::InvalidResponse(
                "Gemini CLI service returned an unreadable response.".into(),
            ));
        }
        Ok(val)
    }

    fn map_error(resp: &HttpResponse, now: DateTime<Utc>) -> ProviderError {
        match resp.status {
            401 => ProviderError::NeedsAuthentication(
                "Your Gemini CLI sign-in expired. Run `gemini` to sign in again.".into(),
            ),
            403 => ProviderError::Unavailable(
                "This Google account does not have Gemini Code Assist access.".into(),
            ),
            429 => ProviderError::RateLimited {
                retry_after: resp.retry_after(now),
            },
            503 => {
                if let Some(ra) = resp.retry_after(now) {
                    ProviderError::RateLimited {
                        retry_after: Some(ra),
                    }
                } else {
                    ProviderError::Network(
                        "Google Code Assist is temporarily unavailable.".into(),
                    )
                }
            }
            500..=599 => ProviderError::Network(
                "Google Code Assist is temporarily unavailable.".into(),
            ),
            other => ProviderError::InvalidResponse(format!(
                "Google Code Assist returned unexpected HTTP status {other}."
            )),
        }
    }

    pub fn map_quota_windows(payload: &Value, now: DateTime<Utc>) -> Vec<QuotaWindow> {
        #[derive(PartialEq, Eq, Hash, Clone)]
        struct Key {
            rem_bps: i64,
            resets_ms: Option<i64>,
        }
        struct Group {
            resets_at: Option<DateTime<Utc>>,
            used_fraction: f64,
            models: Vec<String>,
            leading: String,
        }

        let mut groups: Vec<Group> = Vec::new();
        let mut index_map: std::collections::HashMap<Key, usize> = std::collections::HashMap::new();

        for bucket in payload
            .get("buckets")
            .and_then(Value::as_array)
            .map(Vec::as_slice)
            .unwrap_or(&[])
        {
            let Some(model) = bucket.get("modelId").and_then(non_blank_str) else {
                continue;
            };
            let resets_at = bucket.get("resetTime").and_then(parse_json_date);
            let reported = bucket.get("remainingFraction").and_then(json_f64);
            if reported.is_none() && resets_at.is_none() {
                continue;
            }
            let remaining = QuotaWindow::clamp(reported.unwrap_or(0.0));
            let key = Key {
                rem_bps: (remaining * 10_000.0).round() as i64,
                resets_ms: resets_at.map(|d| d.timestamp_millis()),
            };
            if let Some(&idx) = index_map.get(&key) {
                let g = &mut groups[idx];
                if !g.models.iter().any(|m| m == model) {
                    g.models.push(model.to_string());
                    if model < g.leading.as_str() {
                        g.leading = model.to_string();
                    }
                }
            } else {
                index_map.insert(key, groups.len());
                groups.push(Group {
                    resets_at,
                    used_fraction: 1.0 - remaining,
                    models: vec![model.to_string()],
                    leading: model.to_string(),
                });
            }
        }

        let mut taken = HashSet::new();
        groups
            .into_iter()
            .map(|g| {
                let is_daily = g.resets_at.is_some_and(|r| {
                    ((r - now).num_milliseconds() as f64 / 1000.0) <= Self::DAILY_HORIZON_SECS
                });
                let base_id = format!("model:{}", g.leading);
                let mut id = base_id.clone();
                let mut suffix = 2usize;
                while !taken.insert(id.clone()) {
                    id = format!("{base_id}#{suffix}");
                    suffix += 1;
                }
                let names: Vec<String> = g.models.iter().map(|m| pretty_model_name(m)).collect();
                let title = if names.len() > 2 {
                    format!("{} + {} more", names[0], names.len() - 1)
                } else {
                    names.join(", ")
                };
                let mut w = QuotaWindow::new(
                    id,
                    if is_daily {
                        WindowKind::Daily
                    } else {
                        WindowKind::Custom
                    },
                    title,
                    g.used_fraction,
                );
                w.resets_at = g.resets_at;
                w.duration = if is_daily {
                    Some(StandardWindow::Daily.duration())
                } else {
                    None
                };
                w
            })
            .collect()
    }
}

fn pretty_model_name(model_id: &str) -> String {
    let words: Vec<String> = model_id
        .split('-')
        .filter(|w| !w.is_empty())
        .map(|w| {
            if w.chars().all(char::is_alphabetic) {
                let mut chars = w.chars();
                match chars.next() {
                    None => String::new(),
                    Some(first) => first.to_uppercase().to_string() + chars.as_str(),
                }
            } else {
                w.to_string()
            }
        })
        .collect();
    if words.is_empty() {
        model_id.to_string()
    } else {
        words.join(" ")
    }
}

fn extract_quoted_after(data: &[u8], marker: &[u8]) -> Option<String> {
    let pos = data.windows(marker.len()).position(|w| w == marker)?;
    let start = pos + marker.len();
    let end = (start + 512).min(data.len());
    let slice = &data[start..end];
    let close = slice.iter().position(|&b| b == b'"')?;
    if close == 0 {
        return None;
    }
    String::from_utf8(slice[..close].to_vec()).ok()
}

fn form_encode(pairs: &[(&str, &str)]) -> String {
    let encode = |s: &str| -> String {
        let mut out = String::with_capacity(s.len());
        for b in s.bytes() {
            if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
                out.push(b as char);
            } else {
                out.push_str(&format!("%{b:02X}"));
            }
        }
        out
    };
    pairs
        .iter()
        .map(|(k, v)| format!("{}={}", encode(k), encode(v)))
        .collect::<Vec<_>>()
        .join("&")
}

#[async_trait]
impl UsageProvider for GeminiCliProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GeminiCli
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env.files.exists(&env.home(&[".gemini", "oauth_creds.json"])) {
            DetectionResult::found("Signed in — credentials found in ~/.gemini.")
        } else {
            DetectionResult::not_found("Run `gemini` and sign in with Google.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let home = Self::gemini_home(account, env);
        if let Some(settings) = Self::read_json_object(&home.join("settings.json"), env) {
            if let Some(selected) = settings
                .get("security")
                .and_then(|s| s.get("auth"))
                .and_then(|a| a.get("selectedType"))
                .and_then(Value::as_str)
            {
                if selected != "oauth-personal" {
                    return Err(ProviderError::Unavailable(
                        "Gemini CLI is not using personal Google sign-in.".into(),
                    ));
                }
            }
        }

        let creds_path = home.join("oauth_creds.json");
        if !env.files.exists(&creds_path) {
            return Err(ProviderError::NotInstalled(
                "Run `gemini` and sign in with Google.".into(),
            ));
        }
        let creds = Self::read_json_object(&creds_path, env).ok_or_else(|| {
            ProviderError::InvalidResponse("Could not read ~/.gemini/oauth_creds.json.".into())
        })?;

        let refresh_token = creds.get("refresh_token").and_then(non_blank_str);
        let stored_access = creds.get("access_token").and_then(non_blank_str);
        let expiry = creds.get("expiry_date").and_then(|v| {
            json_f64(v)
                .and_then(|ms| datetime_from_unix_f64(ms / 1000.0))
                .or_else(|| parse_json_date(v))
        });
        let is_expired = expiry.is_some_and(|e| e <= env.now() + chrono::Duration::seconds(60));
        let cli_path = account.setting(ProviderSettingKey::CLI_PATH);

        let mut renewed = false;
        let mut access_token = if is_expired || stored_access.is_none() {
            renewed = true;
            Self::renew_access_token(refresh_token, cli_path, env).await?
        } else {
            SecretString::new(stored_access.unwrap_or_default())
        };

        let mut load_resp =
            Self::post_code_assist("loadCodeAssist", Self::LOAD_BODY.to_vec(), &access_token, env)
                .await?;
        if load_resp.status == 401 && !renewed {
            access_token = Self::renew_access_token(refresh_token, cli_path, env).await?;
            load_resp = Self::post_code_assist(
                "loadCodeAssist",
                Self::LOAD_BODY.to_vec(),
                &access_token,
                env,
            )
            .await?;
        }
        let load_json = Self::parse_payload(&load_resp, env.now())?;
        let current_tier = load_json.get("currentTier").filter(|v| v.is_object()).ok_or_else(|| {
            ProviderError::Unavailable("No Gemini CLI plan was reported for this account.".into())
        })?;
        let project = load_json
            .get("cloudaicompanionProject")
            .and_then(|v| non_blank_str(v).or_else(|| v.get("id").and_then(non_blank_str)))
            .ok_or_else(|| {
                ProviderError::Unavailable("No Code Assist project was reported.".into())
            })?;
        let plan_name = load_json
            .get("paidTier")
            .and_then(|t| t.get("name"))
            .and_then(non_blank_str)
            .or_else(|| current_tier.get("name").and_then(non_blank_str))
            .map(str::to_string);

        let quota_body = serde_json::to_vec(&serde_json::json!({ "project": project }))
            .map_err(|_| ProviderError::InvalidResponse("Could not encode quota request.".into()))?;
        let quota_resp =
            Self::post_code_assist("retrieveUserQuota", quota_body, &access_token, env).await?;
        let quota_json = Self::parse_payload(&quota_resp, env.now())?;

        let windows = Self::map_quota_windows(&quota_json, env.now());
        if windows.is_empty() {
            return Err(ProviderError::Unavailable(
                "Gemini CLI reported no model quotas.".into(),
            ));
        }

        let account_label = Self::read_json_object(&home.join("google_accounts.json"), env)
            .and_then(|doc| doc.get("active").and_then(non_blank_str).map(str::to_string));

        Ok(ProviderReading {
            windows,
            plan_name,
            account_label,
            facts: vec![],
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}
