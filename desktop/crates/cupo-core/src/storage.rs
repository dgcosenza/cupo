//! Atomic, locked, permission-hardened cross-platform persistence with corrupt-file quarantine
//! and 45-day / 6,000-sample JSONL history compaction.

use std::collections::{BTreeMap, HashSet};
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use chrono::{DateTime, Duration, Utc};
use fs2::FileExt;
use serde::de::DeserializeOwned;
use serde::Serialize;
use thiserror::Error;
use uuid::Uuid;

use crate::models::{AgentAccount, HistoryPoint, UsageSnapshot};
use crate::settings::{AppSettings, NotificationLedger};

#[derive(Debug, Error)]
pub enum PersistenceError {
    #[error("Another copy of Cupo is currently using the data folder.")]
    HeldElsewhere,
    #[error("Refused to write inside another tool's home directory.")]
    ProtectedFolder,
    #[error("Refused to overwrite foreign document: {0}")]
    ForeignDocument(String),
    #[error("Could not read {0}: {1}")]
    Unreadable(String, String),
    #[error("Could not write {0}: {1}")]
    Unwritable(String, String),
    #[error("Could not quarantine {0}: {1}")]
    QuarantineFailed(String, String),
}

/// Abstract persistence backend implemented by `FileAppStorage` and `InMemoryAppStorage`.
pub trait AppStorage: Send + Sync {
    fn data_folder(&self) -> Option<&Path>;
    fn claim_data_folder(&self) -> bool;
    fn load_accounts(&self) -> Result<Option<Vec<AgentAccount>>, PersistenceError>;
    fn save_accounts(&self, accounts: &[AgentAccount]) -> Result<(), PersistenceError>;
    fn load_snapshots(&self) -> Result<BTreeMap<Uuid, UsageSnapshot>, PersistenceError>;
    fn save_snapshots(
        &self,
        snapshots: &BTreeMap<Uuid, UsageSnapshot>,
    ) -> Result<(), PersistenceError>;
    fn load_settings(&self) -> Result<AppSettings, PersistenceError>;
    fn save_settings(&self, settings: &AppSettings) -> Result<(), PersistenceError>;
    fn load_notification_ledger(&self) -> Result<NotificationLedger, PersistenceError>;
    fn save_notification_ledger(&self, ledger: &NotificationLedger)
        -> Result<(), PersistenceError>;
    fn load_token_ledger(&self) -> Result<Option<Vec<u8>>, PersistenceError>;
    fn save_token_ledger(&self, data: &[u8]) -> Result<(), PersistenceError>;
    fn load_history(&self, account_id: Uuid) -> Result<Vec<HistoryPoint>, PersistenceError>;
    fn append_history(
        &self,
        account_id: Uuid,
        points: &[HistoryPoint],
    ) -> Result<(), PersistenceError>;
    fn delete_history(&self, account_id: Uuid) -> Result<(), PersistenceError>;
    fn storage_warnings(&self) -> Vec<String>;
    fn consume_load_notices(&self) -> Vec<String>;
}

/// Alias matching cross-platform specification terminology.
pub type Storage = FileAppStorage;

type ClockFn = Arc<dyn Fn() -> DateTime<Utc> + Send + Sync>;

#[derive(Default)]
struct StorageState {
    folder_lock: Option<File>,
    pending_notices: Vec<String>,
    noticed_keys: HashSet<String>,
    history_growth: BTreeMap<Uuid, usize>,
}

/// File-based storage with atomic `tmp + fsync + rename`, `0700`/`0600` Unix permissions,
/// exclusive `fs2` lock, corrupt-file quarantine, and 45-day / 6,000-sample JSONL compaction.
pub struct FileAppStorage {
    directory: PathBuf,
    may_change_files: bool,
    clock: ClockFn,
    state: Mutex<StorageState>,
}

impl FileAppStorage {
    /// 45 days retention matching macOS `FileAppStorage.historyRetention`.
    pub const HISTORY_RETENTION_SECS: i64 = 45 * 24 * 3600;
    /// Maximum history points kept per account.
    pub const MAX_HISTORY_POINTS_PER_ACCOUNT: usize = 6000;
    /// Compact history after more than 500 appended samples.
    pub const COMPACTION_GROWTH: usize = 500;
    const TOOL_HOME_NAMES: &'static [&'static str] = &[".claude", ".codex", ".grok", ".gemini"];
    const MAX_QUARANTINE_NAMES: usize = 1000;

    pub fn new(directory: impl Into<PathBuf>) -> Self {
        let home = dirs::home_dir().unwrap_or_else(|| PathBuf::from("/"));
        Self::with_clock_and_home(directory.into(), Arc::new(Utc::now), home)
    }

    pub fn with_clock_and_home(directory: PathBuf, clock: ClockFn, home_dir: PathBuf) -> Self {
        let may_change_files = !Self::is_tool_home(&directory, &home_dir);
        Self {
            directory,
            may_change_files,
            clock,
            state: Mutex::new(StorageState::default()),
        }
    }

    /// Resolves the cross-platform Cupo data directory:
    /// 1. Explicit `--data-dir` CLI override if provided
    /// 2. `CUPO_DATA_DIR` environment variable if non-empty
    /// 3. Platform default:
    ///    - Linux: `$XDG_DATA_HOME/cupo` or `~/.local/share/cupo`
    ///    - Windows: `%LOCALAPPDATA%\Cupo`
    ///    - macOS: `~/Library/Application Support/Cupo`
    pub fn resolve_data_dir(cli_override: Option<&Path>) -> PathBuf {
        if let Some(p) = cli_override {
            return expand_tilde(p);
        }
        if let Ok(env_dir) = std::env::var("CUPO_DATA_DIR") {
            let trimmed = env_dir.trim();
            if !trimmed.is_empty() {
                return expand_tilde(Path::new(trimmed));
            }
        }
        Self::platform_default_dir()
    }

    pub fn platform_default_dir() -> PathBuf {
        #[cfg(target_os = "macos")]
        {
            dirs::home_dir()
                .unwrap_or_else(|| PathBuf::from("."))
                .join("Library")
                .join("Application Support")
                .join("Cupo")
        }
        #[cfg(target_os = "windows")]
        {
            if let Some(local) = dirs::data_local_dir() {
                local.join("Cupo")
            } else {
                dirs::home_dir()
                    .unwrap_or_else(|| PathBuf::from("."))
                    .join("AppData")
                    .join("Local")
                    .join("Cupo")
            }
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            if let Ok(xdg) = std::env::var("XDG_DATA_HOME") {
                let trimmed = xdg.trim();
                if !trimmed.is_empty() {
                    return PathBuf::from(trimmed).join("cupo");
                }
            }
            dirs::data_local_dir()
                .unwrap_or_else(|| {
                    dirs::home_dir()
                        .unwrap_or_else(|| PathBuf::from("."))
                        .join(".local")
                        .join("share")
                })
                .join("cupo")
        }
    }

    fn is_tool_home(folder: &Path, home_dir: &Path) -> bool {
        let target = fs::canonicalize(folder).unwrap_or_else(|_| folder.to_path_buf());
        Self::TOOL_HOME_NAMES.iter().any(|name| {
            let candidate = home_dir.join(name);
            let canon = fs::canonicalize(&candidate).unwrap_or(candidate);
            canon == target
        })
    }

    fn accounts_path(&self) -> PathBuf {
        self.directory.join("accounts.json")
    }

    fn snapshots_path(&self) -> PathBuf {
        self.directory.join("snapshots.json")
    }

    fn settings_path(&self) -> PathBuf {
        self.directory.join("settings.json")
    }

    fn notifications_path(&self) -> PathBuf {
        self.directory.join("notifications.json")
    }

    fn token_ledger_path(&self) -> PathBuf {
        self.directory.join("token-ledger.json")
    }

    fn history_dir(&self) -> PathBuf {
        self.directory.join("history")
    }

    fn history_path(&self, account_id: Uuid) -> PathBuf {
        let id = account_id
            .hyphenated()
            .encode_upper(&mut Uuid::encode_buffer())
            .to_string();
        self.history_dir().join(format!("{id}.jsonl"))
    }

    fn legacy_history_path(&self, account_id: Uuid) -> PathBuf {
        let id = account_id
            .hyphenated()
            .encode_upper(&mut Uuid::encode_buffer())
            .to_string();
        self.history_dir().join(format!("{id}.json"))
    }

    fn lock_path(&self) -> PathBuf {
        self.directory.join(".lock")
    }

    fn ensure_dir_secure(dir: &Path) -> Result<(), PersistenceError> {
        if dir.exists() {
            if !dir.is_dir() {
                return Err(PersistenceError::Unwritable(
                    file_label(dir),
                    "path exists and is not a directory".into(),
                ));
            }
        } else {
            fs::create_dir_all(dir)
                .map_err(|e| PersistenceError::Unwritable(file_label(dir), e.to_string()))?;
        }
        set_dir_permissions_0700(dir)
            .map_err(|e| PersistenceError::Unwritable(file_label(dir), e.to_string()))?;
        Ok(())
    }

    /// Atomic `tmp + 0600 + fsync + rename` write.
    fn write_atomic(&self, path: &Path, bytes: &[u8]) -> Result<(), PersistenceError> {
        if !self.may_change_files {
            return Err(PersistenceError::ProtectedFolder);
        }
        if let Some(parent) = path.parent() {
            Self::ensure_dir_secure(parent)?;
        }
        let parent = path.parent().unwrap_or_else(|| Path::new("."));
        let file_name = path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("cupo.tmp");
        let tmp_name = format!(".{file_name}.tmp-{}", Uuid::new_v4());
        let tmp_path = parent.join(tmp_name);

        let write_result = (|| -> std::io::Result<()> {
            let mut file = create_secure_file(&tmp_path)?;
            file.write_all(bytes)?;
            file.sync_all()?;
            drop(file);
            set_file_permissions_0600(&tmp_path)?;
            fs::rename(&tmp_path, path)?;
            set_file_permissions_0600(path)?;
            Ok(())
        })();

        if let Err(err) = write_result {
            let _ = fs::remove_file(&tmp_path);
            return Err(PersistenceError::Unwritable(
                file_label(path),
                err.to_string(),
            ));
        }
        Ok(())
    }

    fn append_bytes_secure(&self, path: &Path, bytes: &[u8]) -> Result<(), PersistenceError> {
        if !self.may_change_files {
            return Err(PersistenceError::ProtectedFolder);
        }
        if let Some(parent) = path.parent() {
            Self::ensure_dir_secure(parent)?;
        }
        let mut file = open_secure_read_write(path)
            .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
        set_file_permissions_0600(path)
            .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
        let end = file
            .seek(SeekFrom::End(0))
            .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
        if end > 0 {
            file.seek(SeekFrom::Start(end - 1))
                .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
            let mut last = [0u8; 1];
            file.read_exact(&mut last)
                .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
            file.seek(SeekFrom::End(0))
                .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
            if last[0] != b'\n' {
                file.write_all(b"\n")
                    .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
            }
        }
        file.write_all(bytes)
            .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
        file.sync_all()
            .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))?;
        Ok(())
    }

    fn read_bytes_optional(path: &Path) -> Result<Option<Vec<u8>>, PersistenceError> {
        match fs::read(path) {
            Ok(bytes) => Ok(Some(bytes)),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(PersistenceError::Unreadable(
                file_label(path),
                e.to_string(),
            )),
        }
    }

    fn quarantine_path(&self, path: &Path) -> Result<PathBuf, PersistenceError> {
        let name = file_label(path);
        let parent = path.parent().unwrap_or_else(|| Path::new("."));
        let stamp = (self.clock)().timestamp();
        for attempt in 0..Self::MAX_QUARANTINE_NAMES {
            let suffix = if attempt == 0 {
                String::new()
            } else {
                format!("-{}", attempt + 1)
            };
            let target = parent.join(format!("{name}.corrupt-{stamp}{suffix}"));
            if !target.exists() {
                return Ok(target);
            }
        }
        Err(PersistenceError::QuarantineFailed(
            name,
            "too many quarantine files".into(),
        ))
    }

    fn quarantine_move(&self, path: &Path) -> Result<PathBuf, PersistenceError> {
        let target = self.quarantine_path(path)?;
        fs::rename(path, &target)
            .map_err(|e| PersistenceError::QuarantineFailed(file_label(path), e.to_string()))?;
        let _ = set_file_permissions_0600(&target);
        Ok(target)
    }

    fn keep_quarantine_copy(&self, path: &Path, bytes: &[u8]) -> Result<(), PersistenceError> {
        if !self.may_change_files {
            return Ok(());
        }
        let parent = path.parent().unwrap_or_else(|| Path::new("."));
        let prefix = format!("{}.corrupt-", file_label(path));
        if let Ok(entries) = fs::read_dir(parent) {
            for entry in entries.flatten() {
                if let Some(name) = entry.file_name().to_str() {
                    if name.starts_with(&prefix) {
                        if let Ok(existing) = fs::read(entry.path()) {
                            if existing == bytes {
                                let _ = set_file_permissions_0600(&entry.path());
                                return Ok(());
                            }
                        }
                    }
                }
            }
        }
        let target = self.quarantine_path(path)?;
        let mut f = create_secure_file(&target)
            .map_err(|e| PersistenceError::QuarantineFailed(file_label(path), e.to_string()))?;
        f.write_all(bytes)
            .map_err(|e| PersistenceError::QuarantineFailed(file_label(path), e.to_string()))?;
        f.sync_all()
            .map_err(|e| PersistenceError::QuarantineFailed(file_label(path), e.to_string()))?;
        Ok(())
    }

    fn push_notice(state: &mut StorageState, key: &str, message: String) {
        if state.noticed_keys.insert(key.to_string()) {
            state.pending_notices.push(message);
        }
    }

    fn refuse_foreign_object(path: &Path, known_keys: &[&str]) -> Result<(), PersistenceError> {
        let Ok(bytes) = fs::read(path) else {
            return Ok(());
        };
        let Ok(serde_json::Value::Object(map)) = serde_json::from_slice(&bytes) else {
            return Ok(());
        };
        if map.is_empty() {
            return Ok(());
        }
        let owns = map.keys().any(|k| known_keys.contains(&k.as_str()));
        if !owns {
            return Err(PersistenceError::ForeignDocument(file_label(path)));
        }
        Ok(())
    }

    fn encode_pretty<T: Serialize>(value: &T, path: &Path) -> Result<Vec<u8>, PersistenceError> {
        serde_json::to_vec_pretty(value)
            .map_err(|e| PersistenceError::Unwritable(file_label(path), e.to_string()))
    }

    fn read_single_doc<T: DeserializeOwned>(
        &self,
        path: &Path,
        notice_key: &str,
        label: &str,
        state: &mut StorageState,
    ) -> Result<Option<T>, PersistenceError> {
        let Some(bytes) = Self::read_bytes_optional(path)? else {
            return Ok(None);
        };
        match serde_json::from_slice::<T>(&bytes) {
            Ok(doc) => Ok(Some(doc)),
            Err(_) => {
                if !self.may_change_files {
                    return Err(PersistenceError::Unreadable(
                        file_label(path),
                        "failed to decode document".into(),
                    ));
                }
                self.quarantine_move(path)?;
                Self::push_notice(
                    state,
                    notice_key,
                    format!("Cupo could not read your saved {label} and moved the file aside."),
                );
                Ok(None)
            }
        }
    }

    fn compact_history_locked(
        &self,
        account_id: Uuid,
        state: &mut StorageState,
    ) -> Result<Vec<HistoryPoint>, PersistenceError> {
        let url = self.history_path(account_id);
        let legacy_url = self.legacy_history_path(account_id);
        let notice_key = format!("history|{account_id}");

        let mut all_points = Vec::new();
        let mut had_any = false;

        if let Some(bytes) = Self::read_bytes_optional(&url)? {
            had_any = true;
            let (pts, skipped) = decode_history_jsonl(&bytes);
            if skipped > 0 {
                self.keep_quarantine_copy(&url, &bytes)?;
                Self::push_notice(
                    state,
                    &notice_key,
                    format!(
                        "Skipped {skipped} unreadable usage history sample(s); a copy of the original file was kept."
                    ),
                );
            }
            all_points.extend(pts);
        }

        let mut had_legacy = false;
        if let Some(bytes) = Self::read_bytes_optional(&legacy_url)? {
            had_any = true;
            had_legacy = true;
            match serde_json::from_slice::<Vec<serde_json::Value>>(&bytes) {
                Ok(arr) => {
                    let mut skipped = 0usize;
                    for item in arr {
                        match serde_json::from_value::<HistoryPoint>(item) {
                            Ok(pt) => {
                                if !all_points.contains(&pt) {
                                    all_points.push(pt);
                                }
                            }
                            Err(_) => skipped += 1,
                        }
                    }
                    if skipped > 0 {
                        self.keep_quarantine_copy(&legacy_url, &bytes)?;
                        Self::push_notice(
                            state,
                            &notice_key,
                            format!("Skipped {skipped} unreadable legacy usage history sample(s)."),
                        );
                    }
                }
                Err(_) => {
                    if self.may_change_files {
                        self.quarantine_move(&legacy_url)?;
                        had_legacy = false;
                    }
                }
            }
        }

        state.history_growth.insert(account_id, 0);
        if !had_any {
            return Ok(Vec::new());
        }

        let kept = merge_history(
            all_points,
            (self.clock)(),
            Self::HISTORY_RETENTION_SECS,
            Self::MAX_HISTORY_POINTS_PER_ACCOUNT,
        );

        if self.may_change_files {
            if let Ok(encoded) = encode_history_jsonl(&kept) {
                if self.write_atomic(&url, &encoded).is_ok() && had_legacy {
                    let _ = fs::remove_file(&legacy_url);
                }
            }
        }
        Ok(kept)
    }
}

impl AppStorage for FileAppStorage {
    fn data_folder(&self) -> Option<&Path> {
        Some(&self.directory)
    }

    fn claim_data_folder(&self) -> bool {
        let mut state = self.state.lock().expect("storage mutex");
        if state.folder_lock.is_some() || !self.may_change_files {
            return true;
        }
        if Self::ensure_dir_secure(&self.directory).is_err() {
            return true;
        }
        let Ok(file) = open_secure_read_write(&self.lock_path()) else {
            return true;
        };
        let _ = set_file_permissions_0600(&self.lock_path());
        match file.try_lock_exclusive() {
            Ok(()) => {
                state.folder_lock = Some(file);
                true
            }
            Err(_) => false,
        }
    }

    fn load_accounts(&self) -> Result<Option<Vec<AgentAccount>>, PersistenceError> {
        let mut state = self.state.lock().expect("storage mutex");
        let path = self.accounts_path();
        let Some(bytes) = Self::read_bytes_optional(&path)? else {
            return Ok(None);
        };
        let Ok(raw_items) = serde_json::from_slice::<Vec<serde_json::Value>>(&bytes) else {
            if !self.may_change_files {
                return Err(PersistenceError::Unreadable(
                    file_label(&path),
                    "invalid accounts JSON".into(),
                ));
            }
            self.quarantine_move(&path)?;
            Self::push_notice(
                &mut state,
                "accounts",
                "Cupo could not read your saved agents and moved the file aside.".into(),
            );
            return Ok(None);
        };

        let mut accounts = Vec::with_capacity(raw_items.len());
        let mut skipped = 0usize;
        for item in raw_items {
            match serde_json::from_value::<AgentAccount>(item) {
                Ok(acc) => accounts.push(acc),
                Err(_) => skipped += 1,
            }
        }
        if skipped > 0 {
            self.keep_quarantine_copy(&path, &bytes)?;
            Self::push_notice(
                &mut state,
                "accounts",
                format!(
                    "Skipped {skipped} unreadable saved agent(s); a copy of the original file was kept."
                ),
            );
        }
        Ok(Some(accounts))
    }

    fn save_accounts(&self, accounts: &[AgentAccount]) -> Result<(), PersistenceError> {
        let _guard = self.state.lock().expect("storage mutex");
        let path = self.accounts_path();
        let bytes = Self::encode_pretty(&accounts, &path)?;
        self.write_atomic(&path, &bytes)
    }

    fn load_snapshots(&self) -> Result<BTreeMap<Uuid, UsageSnapshot>, PersistenceError> {
        let mut state = self.state.lock().expect("storage mutex");
        let path = self.snapshots_path();
        let Some(bytes) = Self::read_bytes_optional(&path)? else {
            return Ok(BTreeMap::new());
        };
        let Ok(raw_map) = serde_json::from_slice::<BTreeMap<String, serde_json::Value>>(&bytes)
        else {
            if !self.may_change_files {
                return Err(PersistenceError::Unreadable(
                    file_label(&path),
                    "invalid snapshots JSON".into(),
                ));
            }
            self.quarantine_move(&path)?;
            Self::push_notice(
                &mut state,
                "snapshots",
                "Cupo could not read saved usage readings and moved the file aside.".into(),
            );
            return Ok(BTreeMap::new());
        };

        let mut out = BTreeMap::new();
        let mut skipped = 0usize;
        for (k, v) in raw_map {
            match (
                Uuid::parse_str(&k),
                serde_json::from_value::<UsageSnapshot>(v),
            ) {
                (Ok(id), Ok(snap)) => {
                    out.insert(id, snap);
                }
                _ => skipped += 1,
            }
        }
        if skipped > 0 {
            self.keep_quarantine_copy(&path, &bytes)?;
            Self::push_notice(
                &mut state,
                "snapshots",
                format!("Skipped {skipped} unreadable saved usage reading(s)."),
            );
        }
        Ok(out)
    }

    fn save_snapshots(
        &self,
        snapshots: &BTreeMap<Uuid, UsageSnapshot>,
    ) -> Result<(), PersistenceError> {
        let _guard = self.state.lock().expect("storage mutex");
        let path = self.snapshots_path();
        let mut keyed: BTreeMap<String, &UsageSnapshot> = BTreeMap::new();
        for (id, snap) in snapshots {
            let key = id
                .hyphenated()
                .encode_upper(&mut Uuid::encode_buffer())
                .to_string();
            keyed.insert(key, snap);
        }
        let bytes = Self::encode_pretty(&keyed, &path)?;
        self.write_atomic(&path, &bytes)
    }

    fn load_settings(&self) -> Result<AppSettings, PersistenceError> {
        let mut state = self.state.lock().expect("storage mutex");
        let path = self.settings_path();
        Ok(self
            .read_single_doc::<AppSettings>(&path, "settings", "settings", &mut state)?
            .unwrap_or_default())
    }

    fn save_settings(&self, settings: &AppSettings) -> Result<(), PersistenceError> {
        let _guard = self.state.lock().expect("storage mutex");
        let path = self.settings_path();
        Self::refuse_foreign_object(&path, AppSettings::KNOWN_KEYS)?;
        let bytes = Self::encode_pretty(settings, &path)?;
        self.write_atomic(&path, &bytes)
    }

    fn load_notification_ledger(&self) -> Result<NotificationLedger, PersistenceError> {
        let mut state = self.state.lock().expect("storage mutex");
        let path = self.notifications_path();
        Ok(self
            .read_single_doc::<NotificationLedger>(
                &path,
                "notifications",
                "notification history",
                &mut state,
            )?
            .unwrap_or_default())
    }

    fn save_notification_ledger(
        &self,
        ledger: &NotificationLedger,
    ) -> Result<(), PersistenceError> {
        let _guard = self.state.lock().expect("storage mutex");
        let path = self.notifications_path();
        Self::refuse_foreign_object(&path, &["delivered"])?;
        let bytes = Self::encode_pretty(ledger, &path)?;
        self.write_atomic(&path, &bytes)
    }

    fn load_token_ledger(&self) -> Result<Option<Vec<u8>>, PersistenceError> {
        let _guard = self.state.lock().expect("storage mutex");
        Self::read_bytes_optional(&self.token_ledger_path())
    }

    fn save_token_ledger(&self, data: &[u8]) -> Result<(), PersistenceError> {
        let _guard = self.state.lock().expect("storage mutex");
        self.write_atomic(&self.token_ledger_path(), data)
    }

    fn load_history(&self, account_id: Uuid) -> Result<Vec<HistoryPoint>, PersistenceError> {
        let mut state = self.state.lock().expect("storage mutex");
        self.compact_history_locked(account_id, &mut state)
    }

    fn append_history(
        &self,
        account_id: Uuid,
        points: &[HistoryPoint],
    ) -> Result<(), PersistenceError> {
        if points.is_empty() {
            return Ok(());
        }
        let mut state = self.state.lock().expect("storage mutex");
        if let std::collections::btree_map::Entry::Vacant(e) =
            state.history_growth.entry(account_id)
        {
            e.insert(0);
            if self.legacy_history_path(account_id).exists() {
                let _ = self.compact_history_locked(account_id, &mut state)?;
            }
        }
        let cutoff = (self.clock)() - Duration::seconds(Self::HISTORY_RETENTION_SECS);
        let fresh: Vec<HistoryPoint> = points
            .iter()
            .filter(|p| p.timestamp >= cutoff)
            .cloned()
            .collect();
        if fresh.is_empty() {
            return Ok(());
        }
        let encoded = encode_history_jsonl(&fresh)?;
        let path = self.history_path(account_id);
        self.append_bytes_secure(&path, &encoded)?;
        let growth = state.history_growth.entry(account_id).or_insert(0);
        *growth += fresh.len();
        if *growth > Self::COMPACTION_GROWTH {
            let _ = self.compact_history_locked(account_id, &mut state);
        }
        Ok(())
    }

    fn delete_history(&self, account_id: Uuid) -> Result<(), PersistenceError> {
        let mut state = self.state.lock().expect("storage mutex");
        if !self.may_change_files {
            return Err(PersistenceError::ProtectedFolder);
        }
        let path = self.history_path(account_id);
        let legacy = self.legacy_history_path(account_id);
        if path.exists() {
            let _ = fs::remove_file(&path);
        }
        if legacy.exists() {
            let _ = fs::remove_file(&legacy);
        }
        state.history_growth.remove(&account_id);
        Ok(())
    }

    fn storage_warnings(&self) -> Vec<String> {
        self.state
            .lock()
            .expect("storage mutex")
            .pending_notices
            .clone()
    }

    fn consume_load_notices(&self) -> Vec<String> {
        let mut state = self.state.lock().expect("storage mutex");
        std::mem::take(&mut state.pending_notices)
    }
}

fn decode_history_jsonl(bytes: &[u8]) -> (Vec<HistoryPoint>, usize) {
    let mut points = Vec::new();
    let mut skipped = 0usize;
    for raw_line in bytes.split(|&b| b == b'\n') {
        let line = raw_line.strip_suffix(b"\r").unwrap_or(raw_line);
        if line.is_empty() {
            continue;
        }
        match serde_json::from_slice::<HistoryPoint>(line) {
            Ok(pt) => points.push(pt),
            Err(_) => skipped += 1,
        }
    }
    (points, skipped)
}

fn encode_history_jsonl(points: &[HistoryPoint]) -> Result<Vec<u8>, PersistenceError> {
    let mut out = Vec::new();
    for pt in points {
        let line = serde_json::to_vec(pt)
            .map_err(|e| PersistenceError::Unwritable("history.jsonl".into(), e.to_string()))?;
        out.extend_from_slice(&line);
        out.push(b'\n');
    }
    Ok(out)
}

fn merge_history(
    points: Vec<HistoryPoint>,
    now: DateTime<Utc>,
    retention_secs: i64,
    cap: usize,
) -> Vec<HistoryPoint> {
    let cutoff = now - Duration::seconds(retention_secs);
    let mut retained: Vec<HistoryPoint> = points
        .into_iter()
        .filter(|p| p.timestamp >= cutoff && p.used_fraction.is_finite())
        .collect();
    retained.sort_by(|a, b| {
        a.timestamp
            .cmp(&b.timestamp)
            .then_with(|| a.window_id.cmp(&b.window_id))
    });
    // Deduplicate identical (window_id, timestamp) readings, keeping the latest value.
    let mut deduped: Vec<HistoryPoint> = Vec::with_capacity(retained.len());
    for pt in retained {
        if let Some(last) = deduped.last_mut() {
            if last.window_id == pt.window_id && last.timestamp == pt.timestamp {
                *last = pt;
                continue;
            }
        }
        deduped.push(pt);
    }
    if deduped.len() > cap {
        deduped.drain(..deduped.len() - cap);
    }
    deduped
}

fn expand_tilde(path: &Path) -> PathBuf {
    let Some(s) = path.to_str() else {
        return path.to_path_buf();
    };
    if s == "~" {
        return dirs::home_dir().unwrap_or_else(|| path.to_path_buf());
    }
    if let Some(rest) = s.strip_prefix("~/") {
        if let Some(home) = dirs::home_dir() {
            return home.join(rest);
        }
    }
    path.to_path_buf()
}

fn file_label(path: &Path) -> String {
    path.file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("document")
        .to_string()
}

#[cfg(unix)]
fn create_secure_file(path: &Path) -> std::io::Result<File> {
    use std::os::unix::fs::OpenOptionsExt;
    OpenOptions::new()
        .create_new(true)
        .write(true)
        .mode(0o600)
        .open(path)
}

#[cfg(not(unix))]
fn create_secure_file(path: &Path) -> std::io::Result<File> {
    OpenOptions::new().create_new(true).write(true).open(path)
}

#[cfg(unix)]
fn open_secure_read_write(path: &Path) -> std::io::Result<File> {
    use std::os::unix::fs::OpenOptionsExt;
    OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .mode(0o600)
        .open(path)
}

#[cfg(not(unix))]
fn open_secure_read_write(path: &Path) -> std::io::Result<File> {
    OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(path)
}

#[cfg(unix)]
fn set_dir_permissions_0700(path: &Path) -> std::io::Result<()> {
    use std::os::unix::fs::PermissionsExt;
    fs::set_permissions(path, fs::Permissions::from_mode(0o700))
}

#[cfg(not(unix))]
fn set_dir_permissions_0700(_path: &Path) -> std::io::Result<()> {
    Ok(())
}

#[cfg(unix)]
fn set_file_permissions_0600(path: &Path) -> std::io::Result<()> {
    use std::os::unix::fs::PermissionsExt;
    fs::set_permissions(path, fs::Permissions::from_mode(0o600))
}

#[cfg(not(unix))]
fn set_file_permissions_0600(_path: &Path) -> std::io::Result<()> {
    Ok(())
}

/// Pure in-memory storage used for tests and `cupo-probe --tokens`.
#[derive(Default)]
pub struct InMemoryAppStorage {
    inner: Mutex<InMemoryState>,
}

#[derive(Default)]
struct InMemoryState {
    accounts: Option<Vec<AgentAccount>>,
    snapshots: BTreeMap<Uuid, UsageSnapshot>,
    settings: AppSettings,
    notifications: NotificationLedger,
    token_ledger: Option<Vec<u8>>,
    history: BTreeMap<Uuid, Vec<HistoryPoint>>,
}

impl InMemoryAppStorage {
    pub fn new() -> Self {
        Self::default()
    }
}

impl AppStorage for InMemoryAppStorage {
    fn data_folder(&self) -> Option<&Path> {
        None
    }
    fn claim_data_folder(&self) -> bool {
        true
    }
    fn load_accounts(&self) -> Result<Option<Vec<AgentAccount>>, PersistenceError> {
        Ok(self.inner.lock().expect("mem mutex").accounts.clone())
    }
    fn save_accounts(&self, accounts: &[AgentAccount]) -> Result<(), PersistenceError> {
        self.inner.lock().expect("mem mutex").accounts = Some(accounts.to_vec());
        Ok(())
    }
    fn load_snapshots(&self) -> Result<BTreeMap<Uuid, UsageSnapshot>, PersistenceError> {
        Ok(self.inner.lock().expect("mem mutex").snapshots.clone())
    }
    fn save_snapshots(
        &self,
        snapshots: &BTreeMap<Uuid, UsageSnapshot>,
    ) -> Result<(), PersistenceError> {
        self.inner.lock().expect("mem mutex").snapshots = snapshots.clone();
        Ok(())
    }
    fn load_settings(&self) -> Result<AppSettings, PersistenceError> {
        Ok(self.inner.lock().expect("mem mutex").settings.clone())
    }
    fn save_settings(&self, settings: &AppSettings) -> Result<(), PersistenceError> {
        self.inner.lock().expect("mem mutex").settings = settings.clone();
        Ok(())
    }
    fn load_notification_ledger(&self) -> Result<NotificationLedger, PersistenceError> {
        Ok(self.inner.lock().expect("mem mutex").notifications.clone())
    }
    fn save_notification_ledger(
        &self,
        ledger: &NotificationLedger,
    ) -> Result<(), PersistenceError> {
        self.inner.lock().expect("mem mutex").notifications = ledger.clone();
        Ok(())
    }
    fn load_token_ledger(&self) -> Result<Option<Vec<u8>>, PersistenceError> {
        Ok(self.inner.lock().expect("mem mutex").token_ledger.clone())
    }
    fn save_token_ledger(&self, data: &[u8]) -> Result<(), PersistenceError> {
        self.inner.lock().expect("mem mutex").token_ledger = Some(data.to_vec());
        Ok(())
    }
    fn load_history(&self, account_id: Uuid) -> Result<Vec<HistoryPoint>, PersistenceError> {
        Ok(self
            .inner
            .lock()
            .expect("mem mutex")
            .history
            .get(&account_id)
            .cloned()
            .unwrap_or_default())
    }
    fn append_history(
        &self,
        account_id: Uuid,
        points: &[HistoryPoint],
    ) -> Result<(), PersistenceError> {
        let mut s = self.inner.lock().expect("mem mutex");
        let entry = s.history.entry(account_id).or_default();
        entry.extend_from_slice(points);
        Ok(())
    }
    fn delete_history(&self, account_id: Uuid) -> Result<(), PersistenceError> {
        self.inner
            .lock()
            .expect("mem mutex")
            .history
            .remove(&account_id);
        Ok(())
    }
    fn storage_warnings(&self) -> Vec<String> {
        Vec::new()
    }
    fn consume_load_notices(&self) -> Vec<String> {
        Vec::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::ProviderKind;
    use tempfile::TempDir;

    #[test]
    fn atomic_save_quarantine_permissions_and_history_compaction() {
        let tmp = TempDir::new().unwrap();
        let data_dir = tmp.path().join("cupo-data");
        let now = Utc::now();
        let storage = FileAppStorage::with_clock_and_home(
            data_dir.clone(),
            Arc::new(move || now),
            tmp.path().to_path_buf(),
        );

        assert!(storage.claim_data_folder());

        // Second storage instance cannot steal the lock.
        let second = FileAppStorage::new(data_dir.clone());
        assert!(!second.claim_data_folder());

        let acc = AgentAccount::new("Claude Code", ProviderKind::ClaudeCode);
        storage.save_accounts(std::slice::from_ref(&acc)).unwrap();
        assert_eq!(storage.load_accounts().unwrap(), Some(vec![acc.clone()]));

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let dir_mode = fs::metadata(&data_dir).unwrap().permissions().mode() & 0o777;
            let file_mode = fs::metadata(data_dir.join("accounts.json"))
                .unwrap()
                .permissions()
                .mode()
                & 0o777;
            assert_eq!(dir_mode, 0o700);
            assert_eq!(file_mode, 0o600);
        }

        // Corrupt settings file is quarantined and produces a storage warning.
        fs::write(data_dir.join("settings.json"), b"{ not valid json").unwrap();
        let loaded_settings = storage.load_settings().unwrap();
        assert_eq!(loaded_settings, AppSettings::default());
        assert!(!storage.storage_warnings().is_empty());
        assert!(!storage.consume_load_notices().is_empty());
        assert!(storage.consume_load_notices().is_empty());

        // History retention (45 days) & cap (6000) compaction.
        let old = HistoryPoint::new("five_hour", now - Duration::days(60), 0.1, None);
        let recent = HistoryPoint::new("five_hour", now - Duration::minutes(5), 0.4, None);
        storage
            .append_history(acc.id, &[old, recent.clone()])
            .unwrap();
        let hist = storage.load_history(acc.id).unwrap();
        assert_eq!(hist.len(), 1);
        assert_eq!(hist[0].window_id, recent.window_id);
    }

    #[test]
    fn refuses_writes_in_tool_home_directory() {
        let tmp = TempDir::new().unwrap();
        let claude_home = tmp.path().join(".claude");
        fs::create_dir_all(&claude_home).unwrap();
        let storage = FileAppStorage::with_clock_and_home(
            claude_home,
            Arc::new(Utc::now),
            tmp.path().to_path_buf(),
        );
        let err = storage.save_settings(&AppSettings::default()).unwrap_err();
        assert!(matches!(err, PersistenceError::ProtectedFolder));
    }

    #[test]
    fn reads_macos_swift_encoded_accounts_and_snapshots_seamlessly() {
        let tmp = TempDir::new().unwrap();
        let dir = tmp.path().join("macos-data");
        fs::create_dir_all(&dir).unwrap();

        // macOS JSONDocumentStore writes dates as secondsSince1970 and SnapshotStatus as {"failed":{"_0":"..."}}.
        fs::write(
            dir.join("accounts.json"),
            r#"[{
                "id": "CA5E0000-0000-4000-8000-000000000001",
                "name": "Claude Code",
                "provider": "claudeCode",
                "isEnabled": true,
                "notes": "",
                "settings": {},
                "manualWindows": [],
                "createdAt": 1791817200.0,
                "sortIndex": 0
            }]"#,
        )
        .unwrap();
        fs::write(
            dir.join("snapshots.json"),
            r#"{
                "CA5E0000-0000-4000-8000-000000000001": {
                    "accountID": "CA5E0000-0000-4000-8000-000000000001",
                    "fetchedAt": 1791817200.0,
                    "lastSuccessAt": 1791817100.0,
                    "status": {"failed": {"_0": "Temporary failure"}},
                    "source": "liveAPI",
                    "planName": "Max",
                    "windows": [],
                    "facts": []
                }
            }"#,
        )
        .unwrap();

        let storage = FileAppStorage::new(dir);
        let accounts = storage.load_accounts().unwrap().unwrap();
        assert_eq!(accounts.len(), 1);
        assert_eq!(accounts[0].provider, ProviderKind::ClaudeCode);
        assert_eq!(accounts[0].created_at.timestamp(), 1_791_817_200);

        let snaps = storage.load_snapshots().unwrap();
        let snap = snaps.get(&accounts[0].id).unwrap();
        assert_eq!(snap.status.message(), Some("Temporary failure"));
    }
}
