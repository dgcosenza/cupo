//! Interoperable JSON backup export/import compatible with macOS `BackupDocument.swift`
//! (`format = "net.fnxlabs.cupo.backup"`, `version = 1`, ISO 8601 UTC timestamps, 25 MiB cap).

use std::collections::HashSet;

use chrono::{DateTime, Datelike, Utc};
use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::models::{serde_flex_date, AgentAccount};
use crate::settings::AppSettings;

/// Saved copy of the user's agents and settings in one JSON document.
/// Holds no sign-in tokens and no usage history.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CupoBackup {
    pub format: String,
    pub version: u32,
    #[serde(with = "serde_flex_date")]
    pub exported_at: DateTime<Utc>,
    pub accounts: Vec<AgentAccount>,
    pub settings: AppSettings,
}

/// Alias matching cross-platform specification terminology.
pub type BackupBundle = CupoBackup;

impl CupoBackup {
    pub const FORMAT_IDENTIFIER: &'static str = "net.fnxlabs.cupo.backup";
    pub const CURRENT_VERSION: u32 = 1;

    pub fn new(
        accounts: Vec<AgentAccount>,
        settings: AppSettings,
        exported_at: DateTime<Utc>,
    ) -> Self {
        Self {
            format: Self::FORMAT_IDENTIFIER.to_string(),
            version: Self::CURRENT_VERSION,
            exported_at,
            accounts,
            settings,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum BackupError {
    #[error("This file is not a Cupo backup.")]
    NotACupoBackup,
    #[error("This backup was written by a newer version of Cupo (format {0}).")]
    UnsupportedVersion(u32),
    #[error("This backup contains two agents with the same identifier.")]
    DuplicateAccountIds,
    #[error("This file is too large to be a Cupo backup.")]
    TooLarge,
    #[error("Could not encode the Cupo backup.")]
    EncodeFailed,
}

#[derive(Deserialize)]
struct BackupHeader {
    format: Option<String>,
    version: Option<u32>,
}

/// Reads and writes `CupoBackup` documents matching macOS `BackupDocument`.
pub struct BackupDocument;

impl BackupDocument {
    /// Maximum backup size (25 MiB) enforced before parsing.
    pub const MAXIMUM_BYTES: usize = 25 * 1024 * 1024;

    /// Encodes `accounts` and `settings` as pretty-printed JSON with sorted keys and RFC 3339 timestamps.
    pub fn encode(
        accounts: Vec<AgentAccount>,
        settings: AppSettings,
        exported_at: DateTime<Utc>,
    ) -> Result<Vec<u8>, BackupError> {
        let backup = CupoBackup::new(accounts, settings, exported_at);
        let value = serde_json::to_value(&backup).map_err(|_| BackupError::EncodeFailed)?;
        let sorted = sort_json_keys(value);
        serde_json::to_vec_pretty(&sorted).map_err(|_| BackupError::EncodeFailed)
    }

    /// Decodes and validates a backup byte buffer.
    pub fn decode(data: &[u8]) -> Result<CupoBackup, BackupError> {
        if data.len() > Self::MAXIMUM_BYTES {
            return Err(BackupError::TooLarge);
        }
        let header: BackupHeader =
            serde_json::from_slice(data).map_err(|_| BackupError::NotACupoBackup)?;
        if header.format.as_deref() != Some(CupoBackup::FORMAT_IDENTIFIER) {
            return Err(BackupError::NotACupoBackup);
        }
        let version = header.version.ok_or(BackupError::NotACupoBackup)?;
        if version == 0 || version > CupoBackup::CURRENT_VERSION {
            return Err(BackupError::UnsupportedVersion(version));
        }
        let backup: CupoBackup =
            serde_json::from_slice(data).map_err(|_| BackupError::NotACupoBackup)?;
        let mut seen = HashSet::with_capacity(backup.accounts.len());
        for account in &backup.accounts {
            if !seen.insert(account.id) {
                return Err(BackupError::DuplicateAccountIds);
            }
        }
        Ok(backup)
    }

    /// `"Cupo Backup 2026-10-19.json"`.
    pub fn suggested_filename(date: DateTime<Utc>) -> String {
        format!(
            "Cupo Backup {:04}-{:02}-{:02}.json",
            date.year(),
            date.month(),
            date.day()
        )
    }
}

fn sort_json_keys(value: serde_json::Value) -> serde_json::Value {
    match value {
        serde_json::Value::Object(map) => {
            let mut entries: Vec<(String, serde_json::Value)> = map
                .into_iter()
                .map(|(k, v)| (k, sort_json_keys(v)))
                .collect();
            entries.sort_by(|a, b| a.0.cmp(&b.0));
            let mut out = serde_json::Map::new();
            for (k, v) in entries {
                out.insert(k, v);
            }
            serde_json::Value::Object(out)
        }
        serde_json::Value::Array(arr) => {
            serde_json::Value::Array(arr.into_iter().map(sort_json_keys).collect())
        }
        other => other,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{ManualWindow, ProviderKind, WindowKind};
    use chrono::TimeZone;
    use uuid::Uuid;

    #[test]
    fn backup_round_trip_and_macos_interoperability() {
        let exported = Utc.with_ymd_and_hms(2026, 10, 19, 14, 30, 0).unwrap();
        let mut account = AgentAccount::new("Claude Code", ProviderKind::ClaudeCode);
        account.manual_windows.push(ManualWindow {
            id: Uuid::new_v4(),
            title: "Weekly".into(),
            kind: WindowKind::Weekly,
            period_seconds: 604_800.0,
            anchor: exported,
            used_percent: 25.0,
            used_updated_at: exported,
            follows_calendar_month: false,
            schedule_is_placeholder: false,
        });
        let settings = AppSettings::default();
        let bytes =
            BackupDocument::encode(vec![account.clone()], settings.clone(), exported).unwrap();
        let json_str = std::str::from_utf8(&bytes).unwrap();
        assert!(json_str.contains("\"format\": \"net.fnxlabs.cupo.backup\""));
        assert!(json_str.contains("\"exportedAt\": \"2026-10-19T14:30:00Z\""));

        let decoded = BackupDocument::decode(&bytes).unwrap();
        assert_eq!(decoded.accounts, vec![account]);
        assert_eq!(decoded.settings, settings);
        assert_eq!(decoded.exported_at, exported);
    }

    #[test]
    fn rejects_future_version_and_duplicates() {
        let future = br#"{"format":"net.fnxlabs.cupo.backup","version":99}"#;
        assert_eq!(
            BackupDocument::decode(future),
            Err(BackupError::UnsupportedVersion(99))
        );

        let id = Uuid::new_v4();
        let mut a1 = AgentAccount::new("A1", ProviderKind::Codex);
        a1.id = id;
        let mut a2 = AgentAccount::new("A2", ProviderKind::Codex);
        a2.id = id;
        let bytes =
            BackupDocument::encode(vec![a1, a2], AppSettings::default(), Utc::now()).unwrap();
        assert_eq!(
            BackupDocument::decode(&bytes),
            Err(BackupError::DuplicateAccountIds)
        );
    }
}
