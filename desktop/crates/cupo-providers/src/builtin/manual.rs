//! Hand-maintained `ManualProvider` and auto-first `GeminiAppProvider` (with manual fallback
//! only when truly unauthenticated).

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use uuid::Uuid;

use cupo_core::models::{
    AgentAccount, DetectionResult, ManualWindow, ProviderError, ProviderKind, ProviderReading,
    QuotaWindow, ReadingState, SnapshotSource,
};
use cupo_core::presentation::WindowNotes;

use crate::builtin::{AntigravityProvider, GeminiCliProvider};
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

/// Auto-detecting Gemini provider across Windows 11, Linux, FreeBSD/Daemonarchy, and macOS:
/// 1. Gemini CLI `~/.gemini/oauth_creds.json` + OAuth refresh -> Google Cloud Code Assist quota API
/// 2. Antigravity CLI (`agy -p /usage --output-format json`) -> live Gemini Models 5h & Weekly quota
/// 3. Falls back to manual windows ONLY when truly unauthenticated.
pub struct GeminiAppProvider;

impl GeminiAppProvider {
    fn filter_antigravity_gemini_reading(mut reading: ProviderReading) -> Option<ProviderReading> {
        let mut gemini_windows: Vec<QuotaWindow> = reading
            .windows
            .into_iter()
            .filter(|w| {
                w.group
                    .as_deref()
                    .is_some_and(|g| g.to_ascii_lowercase().contains("gemini"))
                    || w.id.to_ascii_lowercase().contains("gemini")
            })
            .collect();
        if gemini_windows.is_empty() {
            return None;
        }
        // Single Gemini card doesn't need redundant "Gemini Models" group heading when all windows are Gemini.
        for w in &mut gemini_windows {
            w.group = None;
        }
        let gemini_facts = reading
            .facts
            .into_iter()
            .filter(|f| f.label.to_ascii_lowercase().contains("gemini"))
            .collect();
        reading.windows = gemini_windows;
        reading.facts = gemini_facts;
        if reading.plan_name.is_none() {
            reading.plan_name = Some("Gemini".to_string());
        }
        Some(reading)
    }

    fn detect_desktop_app(env: &ProviderEnv) -> Option<&'static str> {
        #[cfg(target_os = "macos")]
        {
            let mac_app = std::path::PathBuf::from("/Applications/Gemini.app");
            let user_app = env.home(&["Applications", "Gemini.app"]);
            if env.files.exists(&mac_app) || env.files.exists(&user_app) {
                return Some("Gemini.app");
            }
        }
        #[cfg(target_os = "windows")]
        {
            let local = env
                .env_var("LOCALAPPDATA")
                .map(std::path::PathBuf::from)
                .unwrap_or_else(|| env.home(&["AppData", "Local"]));
            if env.files.exists(&local.join("Programs").join("Gemini")) {
                return Some("Gemini desktop app");
            }
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            for p in [
                env.home(&[".local", "share", "applications", "gemini.desktop"]),
                std::path::PathBuf::from("/usr/local/share/applications/gemini.desktop"),
                std::path::PathBuf::from("/usr/share/applications/gemini.desktop"),
            ] {
                if env.files.exists(&p) {
                    return Some("Gemini desktop entry");
                }
            }
        }
        None
    }
}

#[async_trait]
impl UsageProvider for GeminiAppProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GeminiApp
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if GeminiCliProvider::has_oauth_creds(env) {
            return DetectionResult::found(
                "Signed in — Gemini OAuth credentials found in ~/.gemini.",
            );
        }
        if env.processes.locate("agy").is_some() {
            return DetectionResult::found(
                "Antigravity CLI (`agy`) found for automatic Gemini 5-hour & weekly quota.",
            );
        }
        if let Some(app) = Self::detect_desktop_app(env) {
            return DetectionResult::found(format!(
                "{app} is installed (sign in with `gemini` or `agy` for automatic quota)."
            ));
        }
        if let Some(browser) = GeminiCliProvider::detect_browser_profile(env) {
            return DetectionResult::not_found(format!(
                "{browser} profile detected; run `gemini` or `agy` to enable automatic Gemini quota."
            ));
        }
        DetectionResult::not_found(
            "Sign in with `gemini` or Antigravity (`agy`) for automatic Gemini quota.",
        )
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let mut auth_error: Option<ProviderError> = None;

        // 1. Live Google Cloud Code Assist OAuth (`~/.gemini/oauth_creds.json` + OAuth refresh)
        let home = GeminiCliProvider::gemini_home(account, env);
        if env.files.exists(&home.join("oauth_creds.json")) {
            match GeminiCliProvider.fetch_usage(account, env).await {
                Ok(reading) => return Ok(reading),
                Err(err @ ProviderError::NeedsAuthentication(_)) => {
                    auth_error = Some(err);
                }
                Err(_) => {}
            }
        }

        // 2. Live Antigravity CLI (`agy -p /usage --output-format json`) — Gemini 5-hour & Weekly
        if env.processes.locate("agy").is_some() {
            if let Ok(agy_reading) = AntigravityProvider.fetch_usage(account, env).await {
                if let Some(gemini_reading) = Self::filter_antigravity_gemini_reading(agy_reading) {
                    return Ok(gemini_reading);
                }
            }
        }

        // 3. Respect explicit user-entered manual values if they exist
        let has_manual_entries = account
            .manual_windows
            .iter()
            .any(ManualWindow::has_entered_usage);
        if has_manual_entries {
            return map_manual_reading(account, env.now());
        }

        // 4. If OAuth credentials exist on disk but expired, surface sign-in error instead of
        // silently trapping the user in empty manual "Entered by you" mode!
        if let Some(err) = auth_error {
            return Err(err);
        }

        // 5. Truly unauthenticated: fall back to configured manual windows if present, otherwise prompt sign-in.
        if !account.manual_windows.is_empty() {
            return map_manual_reading(account, env.now());
        }

        Err(ProviderError::NeedsAuthentication(
            "Run `gemini` or Antigravity (`agy`) to sign in with Google for automatic Gemini quota."
                .into(),
        ))
    }
}
