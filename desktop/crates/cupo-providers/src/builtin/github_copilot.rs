//! GitHub Copilot provider: `gh auth token` + `GET https://api.github.com/copilot_internal/user`.

use std::collections::BTreeMap;
use std::time::Duration;

use async_trait::async_trait;
use chrono::{Datelike, Duration as ChronoDuration};
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    days_in_month, AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading,
    QuotaWindow, SnapshotSource, UsageFact, WindowKind,
};

use crate::env::{HttpRequest, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct GitHubCopilotProvider;

impl GitHubCopilotProvider {
    pub const ENDPOINT: &'static str = "https://api.github.com/copilot_internal/user";
    const KNOWN_ORDER: &'static [&'static str] = &["premium_interactions", "chat", "completions"];

    async fn read_token(
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<SecretString, ProviderError> {
        let gh = account
            .setting(ProviderSettingKey::CLI_PATH)
            .map(|p| env.expand_tilde(p))
            .or_else(|| env.processes.locate("gh"))
            .ok_or_else(|| {
                ProviderError::NotInstalled(
                    "Install the GitHub CLI and run `gh auth login`.".into(),
                )
            })?;
        let out = env
            .processes
            .run(&gh, &["auth", "token"], &[], Duration::from_secs(15))
            .await?;
        let token = out.stdout_str();
        let trimmed = token.trim();
        if out.exit_code != 0 || trimmed.is_empty() {
            return Err(ProviderError::NeedsAuthentication(
                "Run `gh auth login` to sign in to GitHub.".into(),
            ));
        }
        Ok(SecretString::new(trimmed))
    }

    pub fn map_body(body: &[u8]) -> Result<ProviderReading, ProviderError> {
        let doc: Value = serde_json::from_slice(body).map_err(|_| {
            ProviderError::InvalidResponse(
                "GitHub Copilot sent a response Cupo could not read.".into(),
            )
        })?;
        let snapshots = doc
            .get("quota_snapshots")
            .and_then(Value::as_object)
            .ok_or_else(|| {
                ProviderError::InvalidResponse(
                    "GitHub Copilot sent a response Cupo could not read.".into(),
                )
            })?;

        let resets_at = doc
            .get("quota_reset_date_utc")
            .or_else(|| doc.get("quota_reset_date"))
            .and_then(parse_json_date);
        let duration = resets_at
            .and_then(|r| {
                let prev = r - ChronoDuration::seconds(1);
                days_in_month(prev.year(), prev.month()).map(|d| f64::from(d) * 86_400.0)
            })
            .or(Some(30.0 * 86_400.0));

        let mut ordered_keys: Vec<String> = Self::KNOWN_ORDER
            .iter()
            .filter(|&&k| snapshots.contains_key(k))
            .map(|&k| k.to_string())
            .collect();
        let mut extras: Vec<String> = snapshots
            .keys()
            .filter(|k| !Self::KNOWN_ORDER.contains(&k.as_str()))
            .cloned()
            .collect();
        extras.sort();
        ordered_keys.extend(extras);

        let mut windows = Vec::new();
        let mut limits_something = false;
        let mut has_unlimited = false;

        for key in ordered_keys {
            let entry = &snapshots[&key];
            let unlimited = entry.get("unlimited").and_then(Value::as_bool) == Some(true);
            let has_quota = entry.get("has_quota").and_then(Value::as_bool) != Some(false);
            let entitlement = entry.get("entitlement").and_then(json_f64);
            let remaining = entry.get("remaining").and_then(json_f64);
            let percent_remaining = entry.get("percent_remaining").and_then(json_f64);

            if unlimited {
                has_unlimited = true;
            }
            let limits = !unlimited && has_quota && entitlement.unwrap_or(0.0) > 0.0;
            if limits {
                limits_something = true;
            } else {
                continue;
            }

            let used_fraction = if let Some(pr) = percent_remaining {
                1.0 - pr / 100.0
            } else if let (Some(rem), Some(ent)) = (remaining, entitlement) {
                if ent > 0.0 {
                    1.0 - rem / ent
                } else {
                    continue;
                }
            } else {
                continue;
            };

            let title = match key.as_str() {
                "premium_interactions" => "Premium requests".to_string(),
                "chat" => "Chat messages".to_string(),
                "completions" => "Completions".to_string(),
                other => title_from_key(other),
            };
            let note = match (remaining, entitlement) {
                (Some(rem), Some(ent)) if ent > 0.0 => {
                    let left = rem.clamp(0.0, ent).round() as i64;
                    let total = ent.round() as i64;
                    Some(format!("{left} of {total} left"))
                }
                _ => None,
            };

            let mut w = QuotaWindow::new(key, WindowKind::Monthly, title, used_fraction);
            w.resets_at = resets_at;
            w.duration = duration;
            w.note = note;
            windows.push(w);
        }

        let facts = if limits_something {
            vec![]
        } else {
            vec![UsageFact::new(
                "Allowances",
                if has_unlimited {
                    "Unlimited on this plan"
                } else {
                    "None on this plan"
                },
            )]
        };

        let plan_name = doc
            .get("copilot_plan")
            .and_then(non_blank_str)
            .map(title_from_key);

        Ok(ProviderReading {
            windows,
            plan_name,
            account_label: doc.get("login").and_then(non_blank_str).map(str::to_string),
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}

fn title_from_key(key: &str) -> String {
    if !key.chars().any(char::is_alphabetic) {
        return "Unnamed allowance".to_string();
    }
    key.split(['_', '-', ' '])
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

#[async_trait]
impl UsageProvider for GitHubCopilotProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GitHubCopilot
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env.processes.locate("gh").is_some() {
            DetectionResult::found("The `gh` command is installed.")
        } else {
            DetectionResult::not_found("Install the GitHub CLI and run `gh auth login`.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let token = Self::read_token(account, env).await?;
        let mut headers = BTreeMap::new();
        headers.insert(
            "Authorization".to_string(),
            format!("token {}", token.expose()),
        );
        headers.insert("Accept".to_string(), "application/json".to_string());
        headers.insert("User-Agent".to_string(), env.user_agent.clone());

        let resp = env
            .http
            .send(HttpRequest::get(Self::ENDPOINT, headers))
            .await?;
        match resp.status {
            200 => Self::map_body(&resp.body),
            401 => Err(ProviderError::NeedsAuthentication(
                "Install the GitHub CLI and run `gh auth login`.".into(),
            )),
            403 | 404 => Err(ProviderError::Unavailable(
                "This GitHub account does not have Copilot access.".into(),
            )),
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
                        "GitHub Copilot's usage service is temporarily unavailable.".into(),
                    ))
                }
            }
            500..=599 => Err(ProviderError::Network(
                "GitHub Copilot's usage service is temporarily unavailable.".into(),
            )),
            other => Err(ProviderError::InvalidResponse(format!(
                "GitHub Copilot returned unexpected HTTP status {other}."
            ))),
        }
    }
}
