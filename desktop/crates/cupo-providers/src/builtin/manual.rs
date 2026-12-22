//! Hand-maintained `ManualProvider` and `GeminiAppProvider` matching `ManualUsageMapper.swift`.

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use uuid::Uuid;

use cupo_core::models::{
    AgentAccount, DetectionResult, ManualWindow, ProviderError, ProviderKind, ProviderReading,
    QuotaWindow, ReadingState, SnapshotSource,
};
use cupo_core::presentation::WindowNotes;

use crate::env::ProviderEnv;
use crate::traits::UsageProvider;

pub fn map_manual_reading(
    account: &AgentAccount,
    now: DateTime<Utc>,
) -> Result<ProviderReading, ProviderError> {
    if account.manual_windows.is_empty() {
        return Err(ProviderError::Unavailable(
            "Add at least one window to this agent.".into(),
        ));
    }
    let windows = account
        .manual_windows
        .iter()
        .map(|mw| map_manual_window(mw, now))
        .collect();
    let data_as_of = account
        .manual_windows
        .iter()
        .filter(|mw| mw.has_entered_usage())
        .map(|mw| mw.used_updated_at)
        .max();

    Ok(ProviderReading {
        windows,
        plan_name: None,
        account_label: None,
        facts: vec![],
        source: SnapshotSource::Manual,
        data_as_of,
    })
}

pub fn map_manual_window(mw: &ManualWindow, now: DateTime<Utc>) -> QuotaWindow {
    let reading = mw.reading(now);
    let title = {
        let trimmed = mw.title.trim();
        if trimmed.is_empty() {
            "Window".to_string()
        } else {
            trimmed.to_string()
        }
    };
    let id = format!(
        "manual:{}",
        mw.id.hyphenated().encode_upper(&mut Uuid::encode_buffer())
    );
    let mut w = QuotaWindow::new(id, mw.kind, title, mw.current_used_percent(now) / 100.0);
    w.resets_at = mw.known_next_reset(now);
    w.duration = Some(mw.period_length(now));
    w.reading = reading;
    if reading != ReadingState::Current {
        w.used_fraction = 0.0;
    }
    w.note = match reading {
        ReadingState::Current => None,
        ReadingState::Missing => Some(WindowNotes::NOT_ENTERED.to_string()),
        ReadingState::Outdated => Some(WindowNotes::NOT_UPDATED_SINCE_RESET.to_string()),
    };
    w
}

pub struct ManualProvider;

#[async_trait]
impl UsageProvider for ManualProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::Manual
    }

    async fn detect(&self, _env: &ProviderEnv) -> DetectionResult {
        DetectionResult::not_found("Tracked by hand.")
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        map_manual_reading(account, env.now())
    }
}

pub struct GeminiAppProvider;

#[async_trait]
impl UsageProvider for GeminiAppProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GeminiApp
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        let mac_app = std::path::PathBuf::from("/Applications/Gemini.app");
        let user_app = env.home(&["Applications", "Gemini.app"]);
        if env.files.exists(&mac_app) || env.files.exists(&user_app) {
            DetectionResult::found("Gemini is installed (tracked by hand).")
        } else {
            DetectionResult::not_found("Gemini chat limits are tracked by hand.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        map_manual_reading(account, env.now())
    }
}
