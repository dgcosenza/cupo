//! Antigravity provider: invokes official `agy -p /usage --output-format json` CLI.

use std::time::Duration;

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading, QuotaWindow,
    SnapshotSource, UsageFact, WindowKind,
};
use cupo_core::presentation::{StandardWindow, WindowNotes};

use crate::env::{ProcessOutput, ProviderEnv};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct AntigravityProvider;

impl AntigravityProvider {
    const ARGS: &'static [&'static str] = &["-p", "/usage", "--output-format", "json"];
    const NOT_STARTED_TOLERANCE_SECS: f64 = 120.0;
    const UNUSED_THRESHOLD: f64 = 0.9999;
    const MODELS_PREFIX: &'static str = "Models within this group: ";
    const SIGN_IN_PHRASES: &'static [&'static str] = &["not logged in", "sign in", "login"];

    pub fn parse_output(output: &ProcessOutput, now: DateTime<Utc>) -> Result<ProviderReading, ProviderError> {
        if output.exit_code == 0 {
            if let Some(doc) = extract_json_object(&output.stdout_str()) {
                if doc.get("status").and_then(Value::as_str) == Some("SUCCESS")
                    && doc
                        .get("command")
                        .and_then(|c| c.get("data"))
                        .and_then(|d| d.get("groups"))
                        .and_then(Value::as_array)
                        .is_some()
                {
                    return Self::map_document(&doc, now);
                }
            }
        }

        let combined = format!(
            "{}\n{}",
            output.stdout_str(),
            output.stderr_str()
        )
        .to_ascii_lowercase();
        if Self::SIGN_IN_PHRASES.iter().any(|p| combined.contains(p)) {
            return Err(ProviderError::NeedsAuthentication(
                "Open Antigravity or run `agy` to sign in again.".into(),
            ));
        }
        Err(ProviderError::InvalidResponse(
            "Antigravity returned a response Cupo could not read.".into(),
        ))
    }

    fn map_document(doc: &Value, now: DateTime<Utc>) -> Result<ProviderReading, ProviderError> {
        let mut windows = Vec::new();
        let mut facts = Vec::new();

        let groups = doc
            .get("command")
            .and_then(|c| c.get("data"))
            .and_then(|d| d.get("groups"))
            .and_then(Value::as_array)
            .map(Vec::as_slice)
            .unwrap_or(&[]);

        for group in groups {
            let group_name = group.get("name").and_then(non_blank_str);
            if let Some(buckets) = group.get("buckets").and_then(Value::as_array) {
                for bucket in buckets {
                    if let Some(w) = Self::map_bucket(bucket, group_name, now) {
                        windows.push(w);
                    }
                }
            }
            if let (Some(gname), Some(desc)) = (
                group_name,
                group.get("description").and_then(Value::as_str),
            ) {
                if let Some(models) = desc.strip_prefix(Self::MODELS_PREFIX) {
                    let trimmed = models.trim();
                    if !trimmed.is_empty() {
                        facts.push(UsageFact::new(gname, trimmed));
                    }
                }
            }
        }

        if windows.is_empty() {
            return Err(ProviderError::Unavailable(
                "Antigravity reported no quota buckets for this account.".into(),
            ));
        }

        Ok(ProviderReading {
            windows,
            plan_name: None,
            account_label: None,
            facts,
            source: SnapshotSource::CliBridge,
            data_as_of: None,
        })
    }

    fn map_bucket(
        bucket: &Value,
        group_name: Option<&str>,
        now: DateTime<Utc>,
    ) -> Option<QuotaWindow> {
        let remaining = bucket.get("remaining_fraction").and_then(json_f64)?;
        let window_name = bucket.get("window").and_then(Value::as_str).unwrap_or("");
        let id = bucket
            .get("id")
            .and_then(non_blank_str)
            .map(str::to_string)
            .unwrap_or_else(|| format!("{}-{window_name}", group_name.unwrap_or("")));
        let fallback_name = bucket
            .get("name")
            .and_then(non_blank_str)
            .map(str::to_string)
            .unwrap_or_else(|| id.clone());

        let (kind, title, duration) = match window_name {
            "5h" => (
                WindowKind::FiveHour,
                StandardWindow::FiveHour.title().to_string(),
                Some(StandardWindow::FiveHour.duration()),
            ),
            "weekly" => (
                WindowKind::Weekly,
                StandardWindow::Weekly.title().to_string(),
                Some(StandardWindow::Weekly.duration()),
            ),
            "daily" => (
                WindowKind::Daily,
                StandardWindow::Daily.title().to_string(),
                Some(StandardWindow::Daily.duration()),
            ),
            _ => (WindowKind::Custom, fallback_name, None),
        };

        let mut resets_at = bucket.get("reset_time").and_then(parse_json_date);
        let is_disabled = bucket.get("disabled").and_then(Value::as_bool) == Some(true);
        let mut note = None;

        if is_disabled {
            note = Some(WindowNotes::DISABLED.to_string());
        } else if remaining >= Self::UNUSED_THRESHOLD {
            let not_started_len = match kind {
                WindowKind::FiveHour => Some(StandardWindow::FiveHour.duration()),
                WindowKind::Weekly => Some(StandardWindow::Weekly.duration()),
                _ => None,
            };
            if let (Some(r), Some(len)) = (resets_at, not_started_len) {
                let delta = (r - now).num_milliseconds() as f64 / 1000.0;
                if (delta - len).abs() <= Self::NOT_STARTED_TOLERANCE_SECS {
                    resets_at = None;
                    note = Some(WindowNotes::NOT_STARTED.to_string());
                }
            }
        }

        let mut w = QuotaWindow::new(id, kind, title, 1.0 - remaining);
        w.group = group_name.map(str::to_string);
        w.resets_at = resets_at;
        w.duration = duration;
        w.is_disabled = is_disabled;
        w.note = note;
        Some(w)
    }
}

fn extract_json_object(text: &str) -> Option<Value> {
    let open = text.find('{')?;
    let close = text.rfind('}')?;
    if open >= close {
        return None;
    }
    serde_json::from_str(&text[open..=close]).ok()
}

#[async_trait]
impl UsageProvider for AntigravityProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::Antigravity
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env.processes.locate("agy").is_some() {
            DetectionResult::found("The `agy` command is installed.")
        } else {
            DetectionResult::not_found("Antigravity CLI (`agy`) was not found.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let exe = account
            .setting(ProviderSettingKey::CLI_PATH)
            .map(|p| env.expand_tilde(p))
            .or_else(|| env.processes.locate("agy"))
            .ok_or_else(|| {
                ProviderError::NotInstalled("Antigravity CLI (`agy`) was not found.".into())
            })?;

        let output = env
            .processes
            .run(&exe, Self::ARGS, &[], Duration::from_secs(45))
            .await?;
        Self::parse_output(&output, env.now())
    }
}
