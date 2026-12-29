//! Stateful Cupo desktop engine coordinating storage, providers, token counting,
//! notifications, demo mode, backups, diagnostics, Omarchy themes, and AI-Rewire.

use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use tokio::sync::{Mutex, Notify};
use uuid::Uuid;

use cupo_core::ai_rewire::AiRewireBridge;
use cupo_core::backup::BackupDocument;
use cupo_core::catalog::{AgentTemplateCatalog, ProviderCatalog, ProviderSettingKey};
use cupo_core::demo::{DemoCatalog, DemoData, DemoEnvironment};
use cupo_core::models::{
    serde_flex_date, serde_upper_uuid, AgentAccount, HistoryPoint, ProviderKind, QuotaWindow,
    ReadingState, SnapshotSource, SnapshotStatus, UsageSnapshot,
};
use cupo_core::notifications::{NotificationEvaluator, NotificationKind, UsageNotificationEvent};
use cupo_core::omarchy::OmarchyTheme;
use cupo_core::presentation::{
    CountdownFormatter, CountdownStyle, PercentFormatter, ResetInstant, Severity, TokenEstimate,
    WindowNotes, WindowRanking,
};
use cupo_core::redactor::{DiagnosticsFormatter, SecretRedactor};
use cupo_core::settings::{AppSettings, MenuBarStyle, NotificationLedger, UsageDisplayMode};
use cupo_core::storage::{AppStorage, FileAppStorage, InMemoryAppStorage};
use cupo_core::tokens::{TokenCountResult, TokenLedger, TokenLogRegistry};
use cupo_providers::{LiveProviders, ProviderEnv, ProviderRegistry, TemplateDetector};

use crate::autostart;
use crate::tray::TraySummary;

/// Platform metadata sent to the frontend UI in `AppStatePayload`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlatformInfo {
    pub os: String,
    pub label: String,
    pub desktop: Option<String>,
    pub version: String,
    pub is_demo: bool,
    pub data_dir: Option<String>,
}

/// Complete state payload matching `desktop/ui/src/types.ts#AppStatePayload`.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AppStatePayload {
    pub accounts: Vec<AgentAccount>,
    pub snapshots: BTreeMap<String, UsageSnapshot>,
    pub settings: AppSettings,
    pub storage_warning: Option<String>,
    pub omarchy_theme: Option<OmarchyTheme>,
    pub platform: PlatformInfo,
    pub is_demo: bool,
}

/// Return payload for `duplicate_account`.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DuplicateAccountResponse {
    pub state: AppStatePayload,
    pub new_account_id: Option<String>,
}

/// Update item for `update_manual_usage`.
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ManualWindowUpdate {
    #[serde(with = "serde_upper_uuid")]
    pub id: Uuid,
    pub used_percent: Option<f64>,
    #[serde(with = "serde_flex_date")]
    pub anchor: DateTime<Utc>,
    pub schedule_is_placeholder: bool,
}

/// Return payload for `test_connection`.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TestConnectionResult {
    pub ok: bool,
    #[serde(with = "serde_flex_date")]
    pub checked_at: DateTime<Utc>,
    pub windows: Vec<QuotaWindow>,
    pub plan_name: Option<String>,
    pub error_message: Option<String>,
    pub sign_in_hint: Option<String>,
}

/// Return element for `scan_agents`.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DetectionEntry {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub kind: Option<ProviderKind>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub template_id: Option<String>,
    pub display_name: String,
    pub vendor: String,
    pub is_detected: bool,
    pub summary: String,
    pub already_tracked: bool,
}

/// AI-Rewire skill DTO matching `desktop/ui/src/types.ts#AIRewireSkill`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiRewireSkillDto {
    pub name: String,
    pub locked: bool,
    pub size_bytes: Option<u64>,
}

/// AI-Rewire status DTO matching `desktop/ui/src/types.ts#AIRewireStatus`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiRewireStatusDto {
    pub available: bool,
    pub running: bool,
    pub session_count: u64,
    pub memory_file_count: u64,
    pub last_rebuilt_at: Option<String>,
    pub profile: String,
    pub profile_bytes: usize,
    pub profile_cap_bytes: usize,
    pub operating_memory: String,
    pub operating_memory_bytes: usize,
    pub operating_memory_cap_bytes: usize,
    pub skills: Vec<AiRewireSkillDto>,
    pub status_text: String,
}

/// AI-Rewire action request matching `desktop/ui/src/types.ts#AIRewireActionRequest`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "action", rename_all = "camelCase")]
pub enum AiRewireActionRequest {
    Rebuild,
    SaveProfile { content: String },
    SaveOperatingMemory { content: String },
    LockSkill { name: String },
    UnlockSkill { name: String },
    RemoveSkill { name: String },
}

struct RuntimeState {
    accounts: Vec<AgentAccount>,
    snapshots: BTreeMap<Uuid, UsageSnapshot>,
    settings: AppSettings,
    ledger: NotificationLedger,
    demo_history: BTreeMap<Uuid, Vec<HistoryPoint>>,
    demo_ai_rewire: AiRewireStatusDto,
    omarchy_theme: Option<OmarchyTheme>,
    storage_warning: Option<String>,
}

/// Shared Tauri managed state powering all 26 IPC commands, background scheduler, and tray icon.
pub struct AppEngine {
    is_demo: bool,
    data_dir: PathBuf,
    storage: Arc<dyn AppStorage>,
    registry: ProviderRegistry,
    token_logs: TokenLogRegistry,
    token_ledger: TokenLedger<FileAppStorage>,
    env: ProviderEnv,
    state: Mutex<RuntimeState>,
    refresh_notify: Notify,
    quitting: AtomicBool,
    ai_rewire_running: AtomicBool,
}

impl AppEngine {
    /// Initializes the engine in either Demo Mode or Live Mode (backed by `FileAppStorage`).
    pub fn initialize(is_demo: bool, cli_data_dir: Option<&Path>) -> Self {
        let data_dir = FileAppStorage::resolve_data_dir(cli_data_dir);
        let env = ProviderEnv::live().unwrap_or_else(|_| {
            // Safe fallback if TLS init fails in an exotic environment.
            ProviderEnv {
                http: Arc::new(cupo_providers::env::fakes::FakeHttpClient::new()),
                secrets: Arc::new(cupo_providers::KeyringSecretStore),
                files: Arc::new(cupo_providers::OsFileAccess),
                processes: Arc::new(cupo_providers::OsProcessRunner),
                clock: Arc::new(cupo_providers::SystemClock),
                home_dir: dirs::home_dir().unwrap_or_else(|| PathBuf::from(".")),
                user_agent: format!("Cupo/{}", env!("CARGO_PKG_VERSION")),
                env_vars: std::env::vars().collect(),
            }
        });
        let registry = LiveProviders::registry();
        let token_logs = LiveProviders::token_logs();

        let omarchy_theme = OmarchyTheme::load_current();
        let now = Utc::now();

        if is_demo {
            let demo = DemoEnvironment::build(now);
            let mut settings = AppSettings {
                has_completed_onboarding: true,
                ..Default::default()
            };
            if omarchy_theme.is_some() {
                settings.appearance = cupo_core::settings::AppAppearance::Omarchy;
            }
            let storage: Arc<dyn AppStorage> = Arc::new(InMemoryAppStorage::new());
            let token_ledger =
                TokenLedger::new(FileAppStorage::new(data_dir.clone()), env.home_dir.clone());
            return Self {
                is_demo: true,
                data_dir,
                storage,
                registry,
                token_logs,
                token_ledger,
                env,
                state: Mutex::new(RuntimeState {
                    accounts: demo.accounts,
                    snapshots: demo.snapshots,
                    settings,
                    ledger: NotificationLedger::default(),
                    demo_history: demo.history,
                    demo_ai_rewire: build_demo_ai_rewire(now),
                    omarchy_theme: omarchy_theme.or_else(|| Some(OmarchyTheme::fallback_dark())),
                    storage_warning: None,
                }),
                refresh_notify: Notify::new(),
                quitting: AtomicBool::new(false),
                ai_rewire_running: AtomicBool::new(false),
            };
        }

        let file_storage = Arc::new(FileAppStorage::new(data_dir.clone()));
        let mut warnings = Vec::new();
        if !file_storage.claim_data_folder() {
            warnings.push(
                "Another copy of Cupo is currently using this data folder. Changes may conflict."
                    .to_string(),
            );
        }

        let accounts = match file_storage.load_accounts() {
            Ok(Some(mut list)) => {
                list.sort_by_key(|a| a.sort_index);
                list
            }
            Ok(None) => Vec::new(),
            Err(e) => {
                warnings.push(e.to_string());
                Vec::new()
            }
        };
        let snapshots = match file_storage.load_snapshots() {
            Ok(map) => map,
            Err(e) => {
                warnings.push(e.to_string());
                BTreeMap::new()
            }
        };
        let mut settings = match file_storage.load_settings() {
            Ok(s) => s,
            Err(e) => {
                warnings.push(e.to_string());
                AppSettings::default()
            }
        };
        if omarchy_theme.is_some()
            && settings.appearance == cupo_core::settings::AppAppearance::System
            && !settings.has_completed_onboarding
        {
            settings.appearance = cupo_core::settings::AppAppearance::Omarchy;
        }
        let ledger = file_storage.load_notification_ledger().unwrap_or_default();
        warnings.extend(file_storage.consume_load_notices());

        let storage_warning = if warnings.is_empty() {
            None
        } else {
            Some(SecretRedactor::redact(&warnings.join(" ")))
        };

        let token_ledger =
            TokenLedger::new(FileAppStorage::new(data_dir.clone()), env.home_dir.clone());
        Self {
            is_demo: false,
            data_dir,
            storage: file_storage,
            registry,
            token_logs,
            token_ledger,
            env,
            state: Mutex::new(RuntimeState {
                accounts,
                snapshots,
                settings,
                ledger,
                demo_history: BTreeMap::new(),
                demo_ai_rewire: build_demo_ai_rewire(now),
                omarchy_theme,
                storage_warning,
            }),
            refresh_notify: Notify::new(),
            quitting: AtomicBool::new(false),
            ai_rewire_running: AtomicBool::new(false),
        }
    }

    pub fn is_demo(&self) -> bool {
        self.is_demo
    }

    pub fn data_dir(&self) -> &Path {
        &self.data_dir
    }

    pub fn mark_quitting(&self) {
        self.quitting.store(true, Ordering::SeqCst);
        if !self.is_demo {
            self.token_ledger.flush(Utc::now());
        }
    }

    pub fn is_quitting(&self) -> bool {
        self.quitting.load(Ordering::SeqCst)
    }

    pub fn refresh_notify(&self) -> &Notify {
        &self.refresh_notify
    }

    pub async fn effective_refresh_interval_secs(&self) -> u32 {
        self.state
            .lock()
            .await
            .settings
            .effective_refresh_interval_secs()
    }

    pub async fn set_omarchy_theme(&self, theme: Option<OmarchyTheme>) {
        let mut st = self.state.lock().await;
        st.omarchy_theme = theme;
    }

    pub async fn get_state(&self) -> AppStatePayload {
        let st = self.state.lock().await;
        self.build_payload(&st)
    }

    pub async fn tray_summary(&self) -> TraySummary {
        let st = self.state.lock().await;
        compute_tray_summary(&st.accounts, &st.snapshots, &st.settings, Utc::now())
    }

    pub async fn refresh_all(&self) -> (AppStatePayload, Vec<UsageNotificationEvent>) {
        let now = Utc::now();
        if self.is_demo {
            let mut st = self.state.lock().await;
            let enabled_ids: Vec<Uuid> = st
                .accounts
                .iter()
                .filter(|a| a.is_enabled)
                .map(|a| a.id)
                .collect();
            for id in enabled_ids {
                if let Some(snap) = st.snapshots.get_mut(&id) {
                    if snap.status.is_ok() {
                        snap.fetched_at = now;
                        snap.last_success_at = Some(now);
                    }
                }
            }
            return (self.build_payload(&st), Vec::new());
        }

        let accounts_to_refresh: Vec<AgentAccount> = {
            let st = self.state.lock().await;
            st.accounts
                .iter()
                .filter(|a| a.is_enabled)
                .cloned()
                .collect()
        };

        let mut set = tokio::task::JoinSet::new();
        for account in accounts_to_refresh {
            let provider = self.registry.provider(account.provider);
            let env = self.env.clone();
            set.spawn(async move {
                let outcome = match provider {
                    Some(p) => p.fetch_usage(&account, &env).await,
                    None => Err(cupo_core::models::ProviderError::Unavailable(
                        "No reader is registered for this provider.".into(),
                    )),
                };
                (account, outcome)
            });
        }

        let mut results = Vec::new();
        while let Some(res) = set.join_next().await {
            if let Ok(item) = res {
                results.push(item);
            }
        }

        let mut all_events = Vec::new();
        let mut st = self.state.lock().await;
        for (account, outcome) in results {
            let events = self.apply_refresh_outcome(&mut st, &account, outcome, now);
            all_events.extend(events);
        }
        self.persist_snapshots_and_ledger(&mut st);
        (self.build_payload(&st), all_events)
    }

    pub async fn refresh_account(
        &self,
        account_id_str: &str,
    ) -> Result<(AppStatePayload, Vec<UsageNotificationEvent>), String> {
        let account_id = parse_uuid(account_id_str)?;
        let now = Utc::now();

        if self.is_demo {
            let mut st = self.state.lock().await;
            if let Some(snap) = st.snapshots.get_mut(&account_id) {
                if snap.status.is_ok() {
                    snap.fetched_at = now;
                    snap.last_success_at = Some(now);
                }
            }
            return Ok((self.build_payload(&st), Vec::new()));
        }

        let account = {
            let st = self.state.lock().await;
            st.accounts
                .iter()
                .find(|a| a.id == account_id)
                .cloned()
                .ok_or_else(|| "Agent account not found.".to_string())?
        };

        let outcome = match self.registry.provider(account.provider) {
            Some(p) => p.fetch_usage(&account, &self.env).await,
            None => Err(cupo_core::models::ProviderError::Unavailable(
                "No reader is registered for this provider.".into(),
            )),
        };

        let mut st = self.state.lock().await;
        let events = self.apply_refresh_outcome(&mut st, &account, outcome, now);
        self.persist_snapshots_and_ledger(&mut st);
        Ok((self.build_payload(&st), events))
    }

    pub async fn save_account(&self, mut account: AgentAccount) -> Result<AppStatePayload, String> {
        let now = Utc::now();
        let mut st = self.state.lock().await;
        if let Some(pos) = st.accounts.iter().position(|a| a.id == account.id) {
            account.sort_index = st.accounts[pos].sort_index;
            st.accounts[pos] = account.clone();
        } else {
            account.sort_index = st.accounts.len() as i32;
            st.accounts.push(account.clone());
        }

        let is_manual = ProviderCatalog::descriptor(account.provider).is_manually_tracked;
        if is_manual {
            let snap = build_manual_snapshot(&account, now);
            st.snapshots.insert(account.id, snap);
        } else if self.is_demo && !st.snapshots.contains_key(&account.id) {
            let mut w = QuotaWindow::new(
                "five_hour",
                cupo_core::models::WindowKind::FiveHour,
                "5-hour window",
                0.24,
            );
            w.resets_at = Some(now + chrono::Duration::seconds(11_400));
            w.duration = Some(18_000.0);
            st.snapshots.insert(
                account.id,
                UsageSnapshot {
                    account_id: account.id,
                    fetched_at: now,
                    last_success_at: Some(now),
                    data_as_of: None,
                    status: SnapshotStatus::Ok,
                    source: SnapshotSource::Demo,
                    plan_name: Some("Pro".into()),
                    account_label: None,
                    windows: vec![w],
                    facts: vec![],
                },
            );
        }

        if !self.is_demo {
            if let Err(e) = self.storage.save_accounts(&st.accounts) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
            if is_manual {
                let _ = self.storage.save_snapshots(&st.snapshots);
            }
        }
        Ok(self.build_payload(&st))
    }

    pub async fn delete_account(&self, account_id_str: &str) -> Result<AppStatePayload, String> {
        let account_id = parse_uuid(account_id_str)?;
        let mut st = self.state.lock().await;
        st.accounts.retain(|a| a.id != account_id);
        for (idx, acc) in st.accounts.iter_mut().enumerate() {
            acc.sort_index = idx as i32;
        }
        st.snapshots.remove(&account_id);
        st.demo_history.remove(&account_id);

        if !self.is_demo {
            let _ = self.storage.delete_history(account_id);
            if let Err(e) = self.storage.save_accounts(&st.accounts) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
            let _ = self.storage.save_snapshots(&st.snapshots);
        }
        Ok(self.build_payload(&st))
    }

    pub async fn duplicate_account(
        &self,
        account_id_str: &str,
    ) -> Result<DuplicateAccountResponse, String> {
        let account_id = parse_uuid(account_id_str)?;
        let now = Utc::now();
        let mut st = self.state.lock().await;
        let Some(orig) = st.accounts.iter().find(|a| a.id == account_id).cloned() else {
            return Ok(DuplicateAccountResponse {
                state: self.build_payload(&st),
                new_account_id: None,
            });
        };

        let new_id = Uuid::new_v4();
        let mut copy = orig.clone();
        copy.id = new_id;
        copy.name = format!("{} Copy", orig.name);
        copy.created_at = now;
        copy.sort_index = st.accounts.len() as i32;
        st.accounts.push(copy);

        if let Some(mut snap) = st.snapshots.get(&account_id).cloned() {
            snap.account_id = new_id;
            st.snapshots.insert(new_id, snap);
        }
        if self.is_demo {
            if let Some(hist) = st.demo_history.get(&account_id).cloned() {
                st.demo_history.insert(new_id, hist);
            }
        } else {
            if let Err(e) = self.storage.save_accounts(&st.accounts) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
            let _ = self.storage.save_snapshots(&st.snapshots);
        }

        let new_id_str = upper_uuid(new_id);
        Ok(DuplicateAccountResponse {
            state: self.build_payload(&st),
            new_account_id: Some(new_id_str),
        })
    }

    pub async fn toggle_account_enabled(
        &self,
        account_id_str: &str,
        enabled: Option<bool>,
    ) -> Result<AppStatePayload, String> {
        let account_id = parse_uuid(account_id_str)?;
        let mut st = self.state.lock().await;
        if let Some(acc) = st.accounts.iter_mut().find(|a| a.id == account_id) {
            acc.is_enabled = enabled.unwrap_or(!acc.is_enabled);
        }
        if !self.is_demo {
            if let Err(e) = self.storage.save_accounts(&st.accounts) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
        }
        Ok(self.build_payload(&st))
    }

    pub async fn reorder_accounts(
        &self,
        ordered_ids: &[String],
    ) -> Result<AppStatePayload, String> {
        let mut st = self.state.lock().await;
        let mut by_id: BTreeMap<Uuid, AgentAccount> =
            st.accounts.drain(..).map(|a| (a.id, a)).collect();
        let mut next = Vec::with_capacity(by_id.len());
        for raw_id in ordered_ids {
            if let Ok(id) = Uuid::parse_str(raw_id) {
                if let Some(acc) = by_id.remove(&id) {
                    next.push(acc);
                }
            }
        }
        for (_, rem) in by_id {
            next.push(rem);
        }
        for (idx, acc) in next.iter_mut().enumerate() {
            acc.sort_index = idx as i32;
        }
        st.accounts = next;

        if !self.is_demo {
            if let Err(e) = self.storage.save_accounts(&st.accounts) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
        }
        Ok(self.build_payload(&st))
    }

    pub async fn update_manual_usage(
        &self,
        account_id_str: &str,
        updates: &[ManualWindowUpdate],
    ) -> Result<AppStatePayload, String> {
        let account_id = parse_uuid(account_id_str)?;
        let now = Utc::now();
        let mut st = self.state.lock().await;
        let Some(acc) = st.accounts.iter_mut().find(|a| a.id == account_id) else {
            return Ok(self.build_payload(&st));
        };

        for (idx, upd) in updates.iter().enumerate() {
            if let Some(mw) = acc.manual_windows.iter_mut().find(|w| w.id == upd.id) {
                mw.anchor = upd.anchor;
                mw.schedule_is_placeholder = upd.schedule_is_placeholder;
                if let Some(pct) = upd.used_percent {
                    mw.used_percent = cupo_core::models::ManualWindow::normalized_percent(pct);
                    mw.used_updated_at = now;
                }
            } else if acc.provider == ProviderKind::MuseCode {
                // Upsert default 5-hour / Weekly manual window seeded by Update Usage for unauthenticated Muse Code.
                let is_weekly = idx > 0;
                let (title, kind, period_seconds) = if is_weekly {
                    (
                        "Weekly",
                        cupo_core::models::WindowKind::Weekly,
                        7.0 * 86_400.0,
                    )
                } else {
                    (
                        "5-hour window",
                        cupo_core::models::WindowKind::FiveHour,
                        5.0 * 3600.0,
                    )
                };
                acc.manual_windows.push(cupo_core::models::ManualWindow {
                    id: upd.id,
                    title: title.to_string(),
                    kind,
                    period_seconds,
                    anchor: upd.anchor,
                    used_percent: upd
                        .used_percent
                        .map(cupo_core::models::ManualWindow::normalized_percent)
                        .unwrap_or(0.0),
                    used_updated_at: if upd.used_percent.is_some() {
                        now
                    } else {
                        cupo_core::models::ManualWindow::never_entered()
                    },
                    follows_calendar_month: false,
                    schedule_is_placeholder: upd.schedule_is_placeholder,
                });
            }
        }

        let snap = build_manual_snapshot(acc, now);
        let history_pts: Vec<HistoryPoint> = snap
            .windows
            .iter()
            .filter(|w| w.has_current_reading() && !w.is_disabled)
            .map(|w| HistoryPoint::new(w.id.clone(), now, w.used_fraction, w.resets_at))
            .collect();
        st.snapshots.insert(account_id, snap);

        if self.is_demo {
            st.demo_history
                .entry(account_id)
                .or_default()
                .extend(history_pts);
        } else {
            let _ = self.storage.append_history(account_id, &history_pts);
            if let Err(e) = self.storage.save_accounts(&st.accounts) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
            let _ = self.storage.save_snapshots(&st.snapshots);
        }
        Ok(self.build_payload(&st))
    }

    pub async fn test_connection(&self, account: &AgentAccount) -> TestConnectionResult {
        let now = Utc::now();
        let desc = ProviderCatalog::descriptor(account.provider);
        if self.is_demo {
            if let Some(spec) = DemoCatalog::accounts()
                .into_iter()
                .find(|s| s.id == account.id || s.kind == account.provider)
            {
                match DemoData::evaluate(&spec, now) {
                    Ok(reading) => {
                        return TestConnectionResult {
                            ok: true,
                            checked_at: now,
                            windows: reading.windows,
                            plan_name: reading.plan_name,
                            error_message: None,
                            sign_in_hint: None,
                        };
                    }
                    Err(err) => {
                        return TestConnectionResult {
                            ok: false,
                            checked_at: now,
                            windows: vec![],
                            plan_name: None,
                            error_message: Some(err.message()),
                            sign_in_hint: non_empty(desc.sign_in_hint),
                        };
                    }
                }
            }
        }

        if desc.is_manually_tracked {
            let snap = build_manual_snapshot(account, now);
            return TestConnectionResult {
                ok: true,
                checked_at: now,
                windows: snap.windows,
                plan_name: None,
                error_message: None,
                sign_in_hint: None,
            };
        }

        match self.registry.provider(account.provider) {
            Some(provider) => match provider.fetch_usage(account, &self.env).await {
                Ok(reading) => TestConnectionResult {
                    ok: true,
                    checked_at: now,
                    windows: reading.windows,
                    plan_name: reading.plan_name,
                    error_message: None,
                    sign_in_hint: None,
                },
                Err(err) => TestConnectionResult {
                    ok: false,
                    checked_at: now,
                    windows: vec![],
                    plan_name: None,
                    error_message: Some(err.message()),
                    sign_in_hint: non_empty(desc.sign_in_hint),
                },
            },
            None => TestConnectionResult {
                ok: false,
                checked_at: now,
                windows: vec![],
                plan_name: None,
                error_message: Some("No reader is registered for this provider.".into()),
                sign_in_hint: non_empty(desc.sign_in_hint),
            },
        }
    }

    pub async fn scan_agents(&self) -> Vec<DetectionEntry> {
        let (tracked_kinds, tracked_templates): (HashSet<ProviderKind>, HashSet<String>) = {
            let st = self.state.lock().await;
            let kinds = st.accounts.iter().map(|a| a.provider).collect();
            let templates = st
                .accounts
                .iter()
                .filter_map(|a| {
                    a.setting(ProviderSettingKey::TEMPLATE_ID)
                        .map(str::to_string)
                })
                .collect();
            (kinds, templates)
        };

        let kinds: Vec<ProviderKind> = ProviderKind::ALL
            .iter()
            .copied()
            .filter(|&k| k != ProviderKind::Manual)
            .collect();

        let mut set = tokio::task::JoinSet::new();
        for (idx, kind) in kinds.iter().copied().enumerate() {
            let provider = self.registry.provider(kind);
            let env = self.env.clone();
            let already_tracked = tracked_kinds.contains(&kind);
            set.spawn(async move {
                let desc = ProviderCatalog::descriptor(kind);
                let det = match provider {
                    Some(p) => p.detect(&env).await,
                    None => cupo_core::models::DetectionResult::not_found(
                        "No reader is registered for this provider.",
                    ),
                };
                (
                    idx,
                    DetectionEntry {
                        kind: Some(kind),
                        template_id: None,
                        display_name: desc.display_name.to_string(),
                        vendor: desc.vendor.to_string(),
                        is_detected: det.is_detected,
                        summary: SecretRedactor::redact(&det.summary),
                        already_tracked,
                    },
                )
            });
        }

        let mut indexed = Vec::with_capacity(kinds.len());
        while let Some(res) = set.join_next().await {
            if let Ok(item) = res {
                indexed.push(item);
            }
        }
        indexed.sort_by_key(|(idx, _)| *idx);

        let mut entries: Vec<DetectionEntry> = indexed.into_iter().map(|(_, e)| e).collect();

        for template in AgentTemplateCatalog::all() {
            let det = TemplateDetector::detect(template, &self.env);
            entries.push(DetectionEntry {
                kind: None,
                template_id: Some(template.id.to_string()),
                display_name: template.display_name.to_string(),
                vendor: template.vendor.to_string(),
                is_detected: det.is_detected,
                summary: SecretRedactor::redact(&det.summary),
                already_tracked: tracked_templates.contains(template.id),
            });
        }

        entries
    }

    pub async fn get_history(&self, account_id_str: &str) -> Result<Vec<HistoryPoint>, String> {
        let account_id = parse_uuid(account_id_str)?;
        if self.is_demo {
            let st = self.state.lock().await;
            return Ok(st
                .demo_history
                .get(&account_id)
                .cloned()
                .unwrap_or_default());
        }
        self.storage
            .load_history(account_id)
            .map_err(|e| SecretRedactor::redact(&e.to_string()))
    }

    pub async fn get_diagnostics(&self, account_id_str: &str) -> Result<String, String> {
        let account_id = parse_uuid(account_id_str)?;
        let st = self.state.lock().await;
        let filtered_accounts: Vec<AgentAccount> = st
            .accounts
            .iter()
            .filter(|a| a.id == account_id)
            .cloned()
            .collect();
        if filtered_accounts.is_empty() {
            return Ok("Agent not found.\n".to_string());
        }
        let mut filtered_snaps = BTreeMap::new();
        if let Some(snap) = st.snapshots.get(&account_id) {
            filtered_snaps.insert(account_id, snap.clone());
        }
        let warnings: Vec<String> = st.storage_warning.iter().cloned().collect();
        let version = if self.is_demo {
            format!("{} (Demo)", env!("CARGO_PKG_VERSION"))
        } else {
            env!("CARGO_PKG_VERSION").to_string()
        };
        Ok(DiagnosticsFormatter::format_report(
            &version,
            &filtered_accounts,
            &filtered_snaps,
            &warnings,
            Utc::now(),
        ))
    }

    pub async fn save_settings(&self, mut next: AppSettings) -> Result<AppStatePayload, String> {
        let launch_at_login = next.launch_at_login;
        let mut st = self.state.lock().await;
        // Preserve offered provider/template tracking flags that UI settings payload omits.
        if next.offered_providers.is_empty() && !st.settings.offered_providers.is_empty() {
            next.offered_providers = st.settings.offered_providers.clone();
        }
        if next.offered_templates.is_empty() && !st.settings.offered_templates.is_empty() {
            next.offered_templates = st.settings.offered_templates.clone();
        }
        st.settings = next;
        if !self.is_demo {
            if let Err(e) = self.storage.save_settings(&st.settings) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
            let _ = autostart::sync_autostart(launch_at_login, false);
        }
        self.refresh_notify.notify_one();
        Ok(self.build_payload(&st))
    }

    pub async fn reset_settings(&self) -> Result<AppStatePayload, String> {
        let mut st = self.state.lock().await;
        let mut defaults = AppSettings {
            has_completed_onboarding: true,
            ..Default::default()
        };
        defaults.offered_providers = st.settings.offered_providers.clone();
        defaults.offered_templates = st.settings.offered_templates.clone();
        st.settings = defaults;
        if !self.is_demo {
            if let Err(e) = self.storage.save_settings(&st.settings) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
            let _ = autostart::sync_autostart(false, false);
        }
        self.refresh_notify.notify_one();
        Ok(self.build_payload(&st))
    }

    pub async fn export_backup(&self) -> Result<String, String> {
        let st = self.state.lock().await;
        let bytes = BackupDocument::encode(st.accounts.clone(), st.settings.clone(), Utc::now())
            .map_err(|e| e.to_string())?;
        String::from_utf8(bytes).map_err(|e| e.to_string())
    }

    pub async fn import_backup(&self, json_text: &str) -> Result<AppStatePayload, String> {
        let backup = BackupDocument::decode(json_text.as_bytes()).map_err(|e| e.to_string())?;
        let now = Utc::now();
        let mut st = self.state.lock().await;
        st.accounts = backup.accounts;
        for (idx, acc) in st.accounts.iter_mut().enumerate() {
            acc.sort_index = idx as i32;
        }
        let valid_ids: HashSet<Uuid> = st.accounts.iter().map(|a| a.id).collect();
        st.snapshots.retain(|id, _| valid_ids.contains(id));
        let manual_snaps: Vec<(Uuid, UsageSnapshot)> = st
            .accounts
            .iter()
            .filter(|acc| ProviderCatalog::descriptor(acc.provider).is_manually_tracked)
            .map(|acc| (acc.id, build_manual_snapshot(acc, now)))
            .collect();
        for (id, snap) in manual_snaps {
            st.snapshots.insert(id, snap);
        }
        st.settings = backup.settings;
        if !self.is_demo {
            if let Err(e) = self.storage.save_accounts(&st.accounts) {
                st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
            }
            let _ = self.storage.save_snapshots(&st.snapshots);
            let _ = self.storage.save_settings(&st.settings);
            let _ = autostart::sync_autostart(st.settings.launch_at_login, false);
        }
        self.refresh_notify.notify_one();
        Ok(self.build_payload(&st))
    }

    pub async fn export_history_csv(&self) -> Result<String, String> {
        let accounts: Vec<AgentAccount> = {
            let st = self.state.lock().await;
            st.accounts.clone()
        };
        let mut rows =
            vec!["account_id,account_name,window_id,timestamp,used_fraction,resets_at".to_string()];
        for acc in &accounts {
            let points = if self.is_demo {
                let st = self.state.lock().await;
                st.demo_history.get(&acc.id).cloned().unwrap_or_default()
            } else {
                self.storage.load_history(acc.id).unwrap_or_default()
            };
            let acc_id = upper_uuid(acc.id);
            let safe_name = sanitize_csv_cell(&acc.name);
            for pt in points {
                let ts = pt
                    .timestamp
                    .to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
                let resets = pt
                    .resets_at
                    .map(|d| d.to_rfc3339_opts(chrono::SecondsFormat::Secs, true))
                    .unwrap_or_default();
                let safe_win = sanitize_csv_cell(&pt.window_id);
                rows.push(format!(
                    "\"{acc_id}\",\"{safe_name}\",\"{safe_win}\",\"{ts}\",{:.4},\"{resets}\"",
                    pt.used_fraction
                ));
            }
        }
        Ok(SecretRedactor::redact(&(rows.join("\n") + "\n")))
    }

    pub async fn clear_history(&self) -> Result<AppStatePayload, String> {
        let mut st = self.state.lock().await;
        if self.is_demo {
            for hist in st.demo_history.values_mut() {
                hist.clear();
            }
        } else {
            for acc in &st.accounts {
                let _ = self.storage.delete_history(acc.id);
            }
        }
        Ok(self.build_payload(&st))
    }

    pub async fn ai_rewire_status(&self) -> AiRewireStatusDto {
        if self.is_demo {
            let mut dto = self.state.lock().await.demo_ai_rewire.clone();
            dto.running = self.ai_rewire_running.load(Ordering::SeqCst);
            return dto;
        }
        let running = self.ai_rewire_running.load(Ordering::SeqCst);
        let mut dto = tokio::task::spawn_blocking(read_live_ai_rewire_status)
            .await
            .unwrap_or_else(|_| unavailable_ai_rewire("Could not query AI-Rewire status."));
        dto.running = running;
        dto
    }

    /// Runs `ai-rewire` non-blockingly and returns the updated structured status DTO.
    /// Gracefully returns `available: false` ("Not installed") without crashing when absent.
    pub async fn run_ai_rewire(&self) -> Result<AiRewireStatusDto, String> {
        self.ai_rewire_action(AiRewireActionRequest::Rebuild).await
    }

    pub async fn ai_rewire_action(
        &self,
        req: AiRewireActionRequest,
    ) -> Result<AiRewireStatusDto, String> {
        if self
            .ai_rewire_running
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .is_err()
        {
            let mut cur = self.ai_rewire_status().await;
            cur.running = true;
            cur.status_text = "AI-Rewire is already running. Try again after it finishes.".into();
            return Ok(cur);
        }

        struct RunningFlagGuard<'a>(&'a AtomicBool);
        impl Drop for RunningFlagGuard<'_> {
            fn drop(&mut self) {
                self.0.store(false, Ordering::SeqCst);
            }
        }
        let _guard = RunningFlagGuard(&self.ai_rewire_running);

        if self.is_demo {
            let mut st = self.state.lock().await;
            let ar = &mut st.demo_ai_rewire;
            match req {
                AiRewireActionRequest::Rebuild => {
                    ar.last_rebuilt_at =
                        Some(Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true));
                    ar.status_text = format!(
                        "Brain rebuilt just now · {} sessions indexed.",
                        ar.session_count
                    );
                }
                AiRewireActionRequest::SaveProfile { content } => {
                    ar.profile_bytes = content.len();
                    ar.profile = content;
                    ar.status_text = "Shared profile saved.".into();
                }
                AiRewireActionRequest::SaveOperatingMemory { content } => {
                    ar.operating_memory_bytes = content.len();
                    ar.operating_memory = content;
                    ar.status_text = "Operating memory saved.".into();
                }
                AiRewireActionRequest::LockSkill { name } => {
                    if let Some(s) = ar.skills.iter_mut().find(|x| x.name == name) {
                        s.locked = true;
                    }
                    ar.status_text = format!("Locked {name}.");
                }
                AiRewireActionRequest::UnlockSkill { name } => {
                    if let Some(s) = ar.skills.iter_mut().find(|x| x.name == name) {
                        s.locked = false;
                    }
                    ar.status_text = format!("Unlocked {name}.");
                }
                AiRewireActionRequest::RemoveSkill { name } => {
                    ar.skills.retain(|x| x.name != name || x.locked);
                    ar.status_text = format!("Removed {name}.");
                }
            }
            ar.running = false;
            return Ok(ar.clone());
        }

        tokio::task::spawn_blocking(move || run_live_ai_rewire_action(req))
            .await
            .map_err(|e| format!("AI-Rewire task failed: {e}"))?
    }

    fn apply_refresh_outcome(
        &self,
        st: &mut RuntimeState,
        account: &AgentAccount,
        outcome: Result<cupo_core::models::ProviderReading, cupo_core::models::ProviderError>,
        now: DateTime<Utc>,
    ) -> Vec<UsageNotificationEvent> {
        let previous = st.snapshots.get(&account.id).cloned();

        let snapshot = match outcome {
            Ok(mut reading) => {
                // Attach local token counts for Claude Code & Codex windows if available.
                self.enrich_window_tokens(account, &mut reading.windows, now);
                UsageSnapshot {
                    account_id: account.id,
                    fetched_at: now,
                    last_success_at: Some(now),
                    data_as_of: reading.data_as_of,
                    status: SnapshotStatus::Ok,
                    source: reading.source,
                    plan_name: reading.plan_name,
                    account_label: reading.account_label,
                    windows: reading.windows,
                    facts: reading.facts,
                }
            }
            Err(err) => {
                let status = SnapshotStatus::from_error(&err);
                // Preserve previous windows/plan/facts on transient/network failure, matching macOS Cupo.
                if let Some(prev) = &previous {
                    UsageSnapshot {
                        account_id: account.id,
                        fetched_at: now,
                        last_success_at: prev.last_success_at,
                        data_as_of: prev.data_as_of,
                        status,
                        source: prev.source,
                        plan_name: prev.plan_name.clone(),
                        account_label: prev.account_label.clone(),
                        windows: prev.windows.clone(),
                        facts: prev.facts.clone(),
                    }
                } else {
                    UsageSnapshot {
                        account_id: account.id,
                        fetched_at: now,
                        last_success_at: None,
                        data_as_of: None,
                        status,
                        source: SnapshotSource::LiveApi,
                        plan_name: None,
                        account_label: None,
                        windows: vec![],
                        facts: vec![],
                    }
                }
            }
        };

        let mut events = Vec::new();
        if snapshot.status.is_ok() {
            // Use the provider's true reading instant (`data_as_of`) for cached sources like Grok Bot
            // so repeated polls of an unchanged cache never stamp fake recent timestamps into history.
            let sample_ts = snapshot.data_as_of.filter(|&d| d <= now).unwrap_or(now);
            let same_cached_reading = snapshot.data_as_of.is_some()
                && previous
                    .as_ref()
                    .is_some_and(|p| p.data_as_of == snapshot.data_as_of && p.status.is_ok());
            if !same_cached_reading {
                let new_pts: Vec<HistoryPoint> = snapshot
                    .windows
                    .iter()
                    .filter(|w| w.has_current_reading() && !w.is_disabled)
                    .map(|w| {
                        HistoryPoint::new(w.id.clone(), sample_ts, w.used_fraction, w.resets_at)
                    })
                    .collect();
                let _ = self.storage.append_history(account.id, &new_pts);
            }

            let history = self.storage.load_history(account.id).unwrap_or_default();
            events = NotificationEvaluator::events_with_history(
                account,
                previous.as_ref(),
                &snapshot,
                &st.settings,
                &st.ledger,
                now,
                &history,
                self.is_demo,
            );
            if !events.is_empty() {
                st.ledger = NotificationEvaluator::recording(&events, &st.ledger, now);
            }
        }

        st.snapshots.insert(account.id, snapshot);
        events
    }

    fn enrich_window_tokens(
        &self,
        account: &AgentAccount,
        windows: &mut [QuotaWindow],
        now: DateTime<Utc>,
    ) {
        let Some(reader) = self.token_logs.reader(account.provider) else {
            return;
        };
        let target_indices: Vec<(usize, DateTime<Utc>, DateTime<Utc>)> = windows
            .iter()
            .enumerate()
            .filter_map(|(idx, w)| {
                if w.is_disabled || !w.has_current_reading() || w.tokens_used.is_some() {
                    return None;
                }
                let start = w.starts_at()?;
                if start >= now {
                    return None;
                }
                Some((idx, start, now))
            })
            .collect();
        if target_indices.is_empty() {
            return;
        }
        let intervals: Vec<(DateTime<Utc>, DateTime<Utc>)> =
            target_indices.iter().map(|&(_, s, e)| (s, e)).collect();
        // Perform up to 4 quick incremental passes so UI refresh stays snappy.
        for _ in 0..4 {
            match self.token_ledger.count(account, reader, &intervals, now) {
                TokenCountResult::Ready(tallies) => {
                    for ((idx, _, _), tally) in target_indices.iter().zip(tallies) {
                        let fresh = tally.fresh();
                        if fresh > 0 {
                            let w = &mut windows[*idx];
                            w.tokens_used = Some(fresh);
                            w.token_breakdown = Some(tally);
                            w.estimated_tokens_left =
                                TokenEstimate::tokens_left(Some(fresh), w.used_fraction);
                            w.tokens_left_is_exact = false;
                        }
                    }
                    break;
                }
                TokenCountResult::Backlog => continue,
                TokenCountResult::Unavailable => break,
            }
        }
    }

    fn persist_snapshots_and_ledger(&self, st: &mut RuntimeState) {
        if self.is_demo {
            return;
        }
        if let Err(e) = self.storage.save_snapshots(&st.snapshots) {
            st.storage_warning = Some(SecretRedactor::redact(&e.to_string()));
        }
        let _ = self.storage.save_notification_ledger(&st.ledger);
    }

    fn build_payload(&self, st: &RuntimeState) -> AppStatePayload {
        let mut snapshots = BTreeMap::new();
        for (id, snap) in &st.snapshots {
            snapshots.insert(upper_uuid(*id), snap.clone());
        }
        let os = match std::env::consts::OS {
            "windows" => "windows",
            "macos" => "macos",
            "freebsd" => "freebsd",
            _ => "linux",
        };
        let desktop = detect_desktop_env();
        let label = match os {
            "windows" => "Windows 11".to_string(),
            "macos" => "macOS".to_string(),
            "freebsd" => match &desktop {
                Some(de) => format!("FreeBSD · {de}"),
                None => "FreeBSD".to_string(),
            },
            _ => match &desktop {
                Some(de) => format!("Linux · {de}"),
                None => "Linux".to_string(),
            },
        };
        AppStatePayload {
            accounts: st.accounts.clone(),
            snapshots,
            settings: st.settings.clone(),
            storage_warning: st.storage_warning.clone(),
            omarchy_theme: st.omarchy_theme.clone(),
            platform: PlatformInfo {
                os: os.to_string(),
                label,
                desktop,
                version: env!("CARGO_PKG_VERSION").to_string(),
                is_demo: self.is_demo,
                data_dir: Some(self.data_dir.to_string_lossy().to_string()),
            },
            is_demo: self.is_demo,
        }
    }
}

/// Formats a `UsageNotificationEvent` into a clean OS notification `(title, body)` without any secrets.
pub fn format_notification_text(
    event: &UsageNotificationEvent,
    display_mode: UsageDisplayMode,
    now: DateTime<Utc>,
) -> (String, String) {
    let scope = match &event.window_group {
        Some(g) if !g.trim().is_empty() => format!("{g} · {}", event.window_title),
        _ => event.window_title.clone(),
    };
    let reset_suffix = event
        .resets_at
        .map(|r| {
            let cd =
                CountdownFormatter::format(now, ResetInstant::rounded(r), CountdownStyle::Spoken);
            format!(" · resets in {cd}")
        })
        .unwrap_or_default();

    let (title, body) = match event.kind {
        NotificationKind::ThresholdCrossed { percent_used } => {
            let headline = if display_mode == UsageDisplayMode::Remaining {
                format!("{}% left", 100u8.saturating_sub(percent_used))
            } else {
                format!("{percent_used}% used")
            };
            (
                format!("{} · {scope}", event.account_name),
                format!("{headline}{reset_suffix}."),
            )
        }
        NotificationKind::WindowReset => (
            format!("{} · {scope} reset", event.account_name),
            "Your quota window has reset and is fresh again.".to_string(),
        ),
        NotificationKind::PaceWarning { runs_out_at } => {
            let lead = CountdownFormatter::format(
                now,
                ResetInstant::rounded(runs_out_at),
                CountdownStyle::Spoken,
            );
            (
                format!("{} · {scope} running fast", event.account_name),
                format!("At your current pace, this window will run out in {lead}{reset_suffix}."),
            )
        }
    };

    (
        SecretRedactor::redact(&title),
        SecretRedactor::redact(&body),
    )
}

/// Computes the tray icon summary (most constrained window or pinned account) and hover tooltip.
pub fn compute_tray_summary(
    accounts: &[AgentAccount],
    snapshots: &BTreeMap<Uuid, UsageSnapshot>,
    settings: &AppSettings,
    now: DateTime<Utc>,
) -> TraySummary {
    let show_remaining = settings.display_mode == UsageDisplayMode::Remaining;
    let enabled: Vec<&AgentAccount> = accounts.iter().filter(|a| a.is_enabled).collect();
    let pool: Vec<&AgentAccount> = if settings.menu_bar_style == MenuBarStyle::PinnedAccount {
        if let Some(pin_id) = settings.menu_bar_account_id {
            let pinned: Vec<&AgentAccount> =
                enabled.iter().copied().filter(|a| a.id == pin_id).collect();
            if pinned.is_empty() {
                enabled
            } else {
                pinned
            }
        } else {
            enabled
        }
    } else {
        enabled
    };

    let mut best: Option<(&AgentAccount, QuotaWindow)> = None;
    for acc in pool {
        let Some(snap) = snapshots.get(&acc.id) else {
            continue;
        };
        let projected: Vec<QuotaWindow> = snap.windows.iter().map(|w| w.projected(now)).collect();
        let Some(candidate) = WindowRanking::most_constrained(&projected) else {
            continue;
        };
        let replace = match &best {
            None => true,
            Some((_, cur)) => {
                if (candidate.used_fraction - cur.used_fraction).abs() > f64::EPSILON {
                    candidate.used_fraction > cur.used_fraction
                } else {
                    matches!((candidate.resets_at, cur.resets_at), (Some(l), Some(r)) if l < r)
                }
            }
        };
        if replace {
            best = Some((acc, candidate.clone()));
        }
    }

    match best {
        Some((acc, win)) => {
            let sev = Severity::from_used_fraction(win.used_fraction);
            let pct_text = if show_remaining {
                format!(
                    "{} left",
                    PercentFormatter::percent(win.remaining_fraction())
                )
            } else {
                format!("{} used", PercentFormatter::percent(win.used_fraction))
            };
            let reset_part = win
                .resets_at
                .map(|r| {
                    format!(
                        " · resets in {}",
                        CountdownFormatter::format(
                            now,
                            ResetInstant::rounded(r),
                            CountdownStyle::Compact
                        )
                    )
                })
                .unwrap_or_default();
            TraySummary {
                used_fraction: Some(win.used_fraction),
                severity: Some(sev),
                tooltip: format!(
                    "Cupo — {}: {} ({}{})",
                    acc.name, pct_text, win.title, reset_part
                ),
                show_remaining,
            }
        }
        None => TraySummary {
            used_fraction: None,
            severity: None,
            tooltip: "Cupo — AI agent quota monitor".to_string(),
            show_remaining,
        },
    }
}

fn build_manual_snapshot(account: &AgentAccount, now: DateTime<Utc>) -> UsageSnapshot {
    let windows = account
        .manual_windows
        .iter()
        .map(|mw| {
            let reading = mw.reading(now);
            let used = mw.current_used_percent(now) / 100.0;
            let note = match reading {
                ReadingState::Missing => Some(WindowNotes::NOT_ENTERED.to_string()),
                ReadingState::Outdated => Some(WindowNotes::NOT_UPDATED_SINCE_RESET.to_string()),
                ReadingState::Current => None,
            };
            let title = if mw.title.trim().is_empty() {
                "Window".to_string()
            } else {
                mw.title.trim().to_string()
            };
            let mut w = QuotaWindow::new(
                format!("manual:{}", upper_uuid(mw.id)),
                mw.kind,
                title,
                used,
            )
            .with_reading(reading);
            w.resets_at = mw.known_next_reset(now);
            w.duration = Some(mw.period_length(now));
            w.note = note;
            w
        })
        .collect();
    UsageSnapshot {
        account_id: account.id,
        fetched_at: now,
        last_success_at: Some(now),
        data_as_of: None,
        status: SnapshotStatus::Ok,
        source: SnapshotSource::Manual,
        plan_name: None,
        account_label: None,
        windows,
        facts: vec![],
    }
}

fn detect_desktop_env() -> Option<String> {
    if std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some() {
        if let Some(theme_dir) = OmarchyTheme::default_theme_dir().filter(|p| p.exists()) {
            let path_str = theme_dir.to_string_lossy();
            if path_str.contains("daemonarchy") || std::env::consts::OS == "freebsd" {
                return Some("Hyprland (Daemonarchy)".to_string());
            }
            return Some("Hyprland (Omarchy)".to_string());
        }
        return Some("Hyprland".to_string());
    }
    if let Ok(de) = std::env::var("XDG_CURRENT_DESKTOP") {
        let trimmed = de.trim();
        if !trimmed.is_empty() {
            return Some(trimmed.to_string());
        }
    }
    None
}

fn parse_uuid(raw: &str) -> Result<Uuid, String> {
    Uuid::parse_str(raw.trim()).map_err(|_| format!("Invalid account identifier: {raw}"))
}

fn upper_uuid(id: Uuid) -> String {
    id.hyphenated()
        .encode_upper(&mut Uuid::encode_buffer())
        .to_string()
}

fn non_empty(s: &str) -> Option<String> {
    let trimmed = s.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

/// Neutralizes CSV spreadsheet formula injection (`=`, `+`, `-`, `@`, `\t`, `\r` — including
/// after leading whitespace) and escapes embedded double quotes.
fn sanitize_csv_cell(raw: &str) -> String {
    let trimmed_start = raw.trim_start_matches([' ', '\t', '\r', '\n']);
    let needs_prefix = raw.starts_with(['=', '+', '-', '@', '\t', '\r'])
        || trimmed_start.starts_with(['=', '+', '-', '@']);
    let neutralized = if needs_prefix {
        format!("'{raw}")
    } else {
        raw.to_string()
    };
    neutralized.replace('"', "\"\"")
}

fn unavailable_ai_rewire(status_text: impl Into<String>) -> AiRewireStatusDto {
    AiRewireStatusDto {
        available: false,
        running: false,
        session_count: 0,
        memory_file_count: 0,
        last_rebuilt_at: None,
        profile: String::new(),
        profile_bytes: 0,
        profile_cap_bytes: AiRewireBridge::DEFAULT_PROFILE_CAP_BYTES,
        operating_memory: String::new(),
        operating_memory_bytes: 0,
        operating_memory_cap_bytes: AiRewireBridge::DEFAULT_OPERATING_MEMORY_CAP_BYTES,
        skills: vec![],
        status_text: status_text.into(),
    }
}

fn build_demo_ai_rewire(now: DateTime<Utc>) -> AiRewireStatusDto {
    let profile = "Senior systems & UI architect. Prefers lean native Rust + TypeScript, crisp Apple-grade design, and Hyprland/Omarchy workflows.".to_string();
    let operating_memory = "Active projects: Cupo Desktop (Windows 11 + Linux Hyprland/Omarchy), Hermes shared-brain memory hygiene, zero-bloat local tooling.".to_string();
    AiRewireStatusDto {
        available: true,
        running: false,
        session_count: 21_892,
        memory_file_count: 173,
        last_rebuilt_at: Some(
            (now - chrono::Duration::minutes(18))
                .to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
        ),
        profile_bytes: profile.len(),
        profile,
        profile_cap_bytes: AiRewireBridge::DEFAULT_PROFILE_CAP_BYTES,
        operating_memory_bytes: operating_memory.len(),
        operating_memory,
        operating_memory_cap_bytes: AiRewireBridge::DEFAULT_OPERATING_MEMORY_CAP_BYTES,
        skills: vec![
            AiRewireSkillDto {
                name: "cupo-desktop-design".into(),
                locked: true,
                size_bytes: Some(4210),
            },
            AiRewireSkillDto {
                name: "omarchy-hyprland-tuning".into(),
                locked: true,
                size_bytes: Some(2890),
            },
            AiRewireSkillDto {
                name: "rust-tauri-v2-ipc".into(),
                locked: false,
                size_bytes: Some(3120),
            },
        ],
        status_text: "Shared brain healthy · 21,892 sessions indexed across 5 AIs.".into(),
    }
}

fn read_live_ai_rewire_status() -> AiRewireStatusDto {
    let Some(bridge) = AiRewireBridge::discover() else {
        return unavailable_ai_rewire("Not installed");
    };
    let draft = bridge.load_shared_draft();
    let parsed = bridge
        .status_json()
        .ok()
        .map(|v| AiRewireBridge::parse_status_json(&v))
        .unwrap_or_default();

    let session_count = parsed.session_count;
    let memory_file_count = parsed.memory_file_count;
    let last_rebuilt_at = parsed.last_rebuilt_at;
    let profile_cap_bytes = parsed.profile_cap_bytes.unwrap_or(draft.profile_cap_bytes);
    let operating_memory_cap_bytes = parsed
        .operating_memory_cap_bytes
        .unwrap_or(draft.operating_memory_cap_bytes);

    let status_text = if session_count > 0 {
        format!("AI-Rewire ready · {session_count} sessions, {memory_file_count} memory files.")
    } else {
        "AI-Rewire installed · runs only when started here.".to_string()
    };

    AiRewireStatusDto {
        available: true,
        running: false,
        session_count,
        memory_file_count,
        last_rebuilt_at,
        profile_bytes: draft.profile.len(),
        profile: draft.profile,
        profile_cap_bytes,
        operating_memory_bytes: draft.operating_memory.len(),
        operating_memory: draft.operating_memory,
        operating_memory_cap_bytes,
        skills: draft
            .skills
            .into_iter()
            .map(|s| AiRewireSkillDto {
                name: s.name,
                locked: s.locked,
                size_bytes: s.size_bytes,
            })
            .collect(),
        status_text,
    }
}

fn run_live_ai_rewire_action(req: AiRewireActionRequest) -> Result<AiRewireStatusDto, String> {
    let Some(bridge) = AiRewireBridge::discover() else {
        return Ok(unavailable_ai_rewire("Not installed"));
    };

    let action_msg = match req {
        AiRewireActionRequest::Rebuild => match bridge.run() {
            Ok(_) => "AI-Rewire finished rebuilding shared brain.".to_string(),
            Err(cupo_core::ai_rewire::AiRewireError::AlreadyRunning) => {
                "AI-Rewire is already running. Try again after it finishes.".to_string()
            }
            Err(e) => return Err(e.to_string()),
        },
        AiRewireActionRequest::SaveProfile { content } => {
            bridge.save_profile(&content).map_err(|e| e.to_string())?;
            "Shared profile saved.".to_string()
        }
        AiRewireActionRequest::SaveOperatingMemory { content } => {
            bridge
                .save_operating_memory(&content)
                .map_err(|e| e.to_string())?;
            "Operating memory saved.".to_string()
        }
        AiRewireActionRequest::LockSkill { name } => {
            bridge.skill_lock(&name).map_err(|e| e.to_string())?;
            format!("Locked {name}.")
        }
        AiRewireActionRequest::UnlockSkill { name } => {
            bridge.skill_unlock(&name).map_err(|e| e.to_string())?;
            format!("Unlocked {name}.")
        }
        AiRewireActionRequest::RemoveSkill { name } => {
            bridge.skill_remove(&name).map_err(|e| e.to_string())?;
            format!("Removed {name}.")
        }
    };

    let mut status = read_live_ai_rewire_status();
    status.status_text = if status.session_count > 0 && action_msg.contains("rebuilding") {
        format!(
            "AI-Rewire finished · {} sessions indexed.",
            status.session_count
        )
    } else {
        action_msg
    };
    Ok(status)
}

#[cfg(test)]
mod tests {
    use super::*;
    use cupo_core::models::{ManualWindow, WindowKind};
    use tempfile::TempDir;

    #[tokio::test]
    async fn demo_engine_exposes_13_agents_and_handles_all_crud_and_exports() {
        let engine = AppEngine::initialize(true, None);
        let initial = engine.get_state().await;
        assert!(initial.is_demo);
        assert_eq!(initial.accounts.len(), 13);
        assert_eq!(initial.snapshots.len(), 13);

        // Tray summary picks an active constrained window
        let tray = engine.tray_summary().await;
        assert!(tray.used_fraction.is_some());
        assert!(tray.tooltip.starts_with("Cupo — "));

        // Duplicate, toggle, reorder, delete
        let first_id = upper_uuid(initial.accounts[0].id);
        let dup = engine.duplicate_account(&first_id).await.unwrap();
        let new_id = dup.new_account_id.unwrap();
        assert_eq!(dup.state.accounts.len(), 14);

        let toggled = engine
            .toggle_account_enabled(&new_id, Some(false))
            .await
            .unwrap();
        let dup_acc = toggled
            .accounts
            .iter()
            .find(|a| upper_uuid(a.id) == new_id)
            .unwrap();
        assert!(!dup_acc.is_enabled);

        let deleted = engine.delete_account(&new_id).await.unwrap();
        assert_eq!(deleted.accounts.len(), 13);

        // Diagnostics redacts notes and account labels
        let diag = engine.get_diagnostics(&first_id).await.unwrap();
        assert!(diag.contains("Cupo Diagnostics Report"));
        assert!(!diag.contains("alex@cupo.dev"));

        // Backup export & CSV export
        let backup_json = engine.export_backup().await.unwrap();
        assert!(backup_json.contains("net.fnxlabs.cupo.backup"));
        let csv = engine.export_history_csv().await.unwrap();
        assert!(csv
            .starts_with("account_id,account_name,window_id,timestamp,used_fraction,resets_at\n"));
    }

    #[tokio::test]
    async fn live_engine_persists_manual_accounts_settings_and_backups_in_temp_dir() {
        let tmp = TempDir::new().unwrap();
        let engine = AppEngine::initialize(false, Some(tmp.path()));

        let now = Utc::now();
        let mw_id = Uuid::new_v4();
        let mut acc = AgentAccount::new("Cursor Local", ProviderKind::Manual);
        acc.notes = "secret sk-ant-api03-should-not-leak".into();
        acc.manual_windows.push(ManualWindow {
            id: mw_id,
            title: "Included usage".into(),
            kind: WindowKind::Monthly,
            period_seconds: 30.0 * 86_400.0,
            anchor: now + chrono::Duration::days(10),
            used_percent: 35.0,
            used_updated_at: now,
            follows_calendar_month: true,
            schedule_is_placeholder: false,
        });
        let acc_id = upper_uuid(acc.id);

        let saved = engine.save_account(acc).await.unwrap();
        assert_eq!(saved.accounts.len(), 1);
        assert!(saved.snapshots.contains_key(&acc_id));

        let updated = engine
            .update_manual_usage(
                &acc_id,
                &[ManualWindowUpdate {
                    id: mw_id,
                    used_percent: Some(72.0),
                    anchor: now + chrono::Duration::days(10),
                    schedule_is_placeholder: false,
                }],
            )
            .await
            .unwrap();
        let snap = updated.snapshots.get(&acc_id).unwrap();
        assert!((snap.windows[0].used_fraction - 0.72).abs() < 1e-6);

        let hist = engine.get_history(&acc_id).await.unwrap();
        assert_eq!(hist.len(), 1);

        let diag = engine.get_diagnostics(&acc_id).await.unwrap();
        assert!(!diag.contains("sk-ant-api03"));
        assert!(!diag.contains("Cursor Local"));

        let backup = engine.export_backup().await.unwrap();
        let cleared = engine.clear_history().await.unwrap();
        assert_eq!(cleared.accounts.len(), 1);
        assert!(engine.get_history(&acc_id).await.unwrap().is_empty());

        let restored = engine.import_backup(&backup).await.unwrap();
        assert_eq!(restored.accounts.len(), 1);
        assert_eq!(restored.accounts[0].name, "Cursor Local");
    }

    #[tokio::test]
    async fn demo_ai_rewire_status_and_run_complete_cleanly() {
        let engine = AppEngine::initialize(true, None);
        let status = engine.ai_rewire_status().await;
        assert!(status.available);
        assert!(!status.running);
        assert!(status.session_count > 0);

        let after = engine.run_ai_rewire().await.unwrap();
        assert!(after.available);
        assert!(!after.running);
        assert!(after.status_text.contains("rebuilt"));
    }

    #[tokio::test]
    async fn csv_export_neutralizes_spreadsheet_formula_injection() {
        let tmp = TempDir::new().unwrap();
        let engine = AppEngine::initialize(false, Some(tmp.path()));
        let now = Utc::now();
        let mw_id = Uuid::new_v4();
        let mut acc =
            AgentAccount::new("=HYPERLINK(\"http://evil.example\")", ProviderKind::Manual);
        acc.manual_windows.push(ManualWindow {
            id: mw_id,
            title: "Daily".into(),
            kind: WindowKind::Daily,
            period_seconds: 86_400.0,
            anchor: now + chrono::Duration::hours(4),
            used_percent: 25.0,
            used_updated_at: now,
            follows_calendar_month: false,
            schedule_is_placeholder: false,
        });
        let acc_id = upper_uuid(acc.id);
        engine.save_account(acc).await.unwrap();
        engine
            .update_manual_usage(
                &acc_id,
                &[ManualWindowUpdate {
                    id: mw_id,
                    used_percent: Some(50.0),
                    anchor: now + chrono::Duration::hours(4),
                    schedule_is_placeholder: false,
                }],
            )
            .await
            .unwrap();

        let csv = engine.export_history_csv().await.unwrap();
        assert!(
            csv.contains("\"'=HYPERLINK(\"\"http://evil.example\"\")\""),
            "Formula payload must be neutralized with leading apostrophe: {csv}"
        );
        assert_eq!(sanitize_csv_cell("  +SUM(1,2)"), "'  +SUM(1,2)");
        assert_eq!(sanitize_csv_cell("-1+1"), "'-1+1");
        assert_eq!(sanitize_csv_cell("@cmd"), "'@cmd");
        assert_eq!(sanitize_csv_cell("Normal Name"), "Normal Name");
    }
}
