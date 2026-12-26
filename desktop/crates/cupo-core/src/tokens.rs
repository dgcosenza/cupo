//! Incremental local token-log scanner (`TokenScanner` / `TokenLedger`) for Claude Code
//! (`~/.claude/projects/**/*.jsonl`) and Codex (`~/.codex/**/*.jsonl`).
//!
//! Privacy guarantee: ONLY timestamps, token counts, and request IDs are extracted.
//! No prompt text, response text, or session content ever leaves a line parser.

use std::collections::{BTreeMap, HashSet, VecDeque};
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::SystemTime;

use chrono::{DateTime, Duration, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::catalog::ProviderSettingKey;
use crate::models::{
    parse_flex_datetime, serde_flex_date, AgentAccount, ProviderKind, TokenSample, TokenTally,
};
use crate::storage::AppStorage;

/// Result of counting tokens for an account over a set of time intervals.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TokenCountResult {
    Ready(Vec<TokenTally>),
    Backlog,
    Unavailable,
}

/// Stateless parser for one agent's local session logs.
pub trait TokenLogReader: Send + Sync {
    fn kind(&self) -> ProviderKind;
    /// Lists log files modified at or after `since`. Only touches directory metadata.
    fn log_files(
        &self,
        account: &AgentAccount,
        home_dir: &Path,
        modified_since: DateTime<Utc>,
    ) -> Vec<PathBuf>;
    /// Extracts only `(timestamp, tally, optional_request_id)` from one complete JSONL line.
    fn sample_from_line(&self, line: &str) -> Option<TokenSample>;
}

/// Registry of token-log readers keyed by `ProviderKind`.
#[derive(Default)]
pub struct TokenLogRegistry {
    readers: BTreeMap<ProviderKind, Box<dyn TokenLogReader>>,
}

impl TokenLogRegistry {
    pub fn new(readers: Vec<Box<dyn TokenLogReader>>) -> Self {
        let mut map = BTreeMap::new();
        for r in readers {
            map.insert(r.kind(), r);
        }
        Self { readers: map }
    }

    pub fn builtin() -> Self {
        Self::new(vec![Box::new(ClaudeCodeTokenLog), Box::new(CodexTokenLog)])
    }

    pub fn reader(&self, kind: ProviderKind) -> Option<&dyn TokenLogReader> {
        self.readers.get(&kind).map(|b| b.as_ref())
    }

    pub fn kinds(&self) -> Vec<ProviderKind> {
        ProviderKind::ALL
            .iter()
            .copied()
            .filter(|k| self.readers.contains_key(k))
            .collect()
    }
}

/// Claude Code session log reader (`~/.claude/projects/**/*.jsonl`).
pub struct ClaudeCodeTokenLog;

impl ClaudeCodeTokenLog {
    const MAXIMUM_TOKEN_COUNT: u64 = 1_000_000_000_000;

    fn extract_count(v: Option<&serde_json::Value>) -> u64 {
        let Some(val) = v else { return 0 };
        let Some(n) = val.as_u64() else { return 0 };
        if n <= Self::MAXIMUM_TOKEN_COUNT {
            n
        } else {
            0
        }
    }

    pub fn parse_line(line: &str) -> Option<TokenSample> {
        if !line.contains("\"type\":\"assistant\"") || !line.contains("\"usage\"") {
            return None;
        }
        let doc: serde_json::Value = serde_json::from_str(line).ok()?;
        if doc.get("type")?.as_str()? != "assistant" {
            return None;
        }
        let timestamp = parse_json_timestamp(doc.get("timestamp")?)?;
        let message = doc.get("message")?;
        let usage = message.get("usage")?;

        let fields = [
            usage.get("input_tokens"),
            usage.get("output_tokens"),
            usage.get("cache_creation_input_tokens"),
            usage.get("cache_read_input_tokens"),
        ];
        if !fields.iter().any(|f| f.and_then(|v| v.as_f64()).is_some()) {
            return None;
        }

        let tally = TokenTally::new(
            Self::extract_count(usage.get("input_tokens")),
            Self::extract_count(usage.get("output_tokens")),
            Self::extract_count(usage.get("cache_read_input_tokens")),
            Self::extract_count(usage.get("cache_creation_input_tokens")),
        );
        let id = message
            .get("id")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string);
        Some(TokenSample {
            timestamp,
            tally,
            id,
        })
    }
}

impl TokenLogReader for ClaudeCodeTokenLog {
    fn kind(&self) -> ProviderKind {
        ProviderKind::ClaudeCode
    }

    fn log_files(
        &self,
        account: &AgentAccount,
        home_dir: &Path,
        modified_since: DateTime<Utc>,
    ) -> Vec<PathBuf> {
        let base = if let Some(cred_path) = account.setting(ProviderSettingKey::CREDENTIALS_PATH) {
            expand_tilde_with_home(Path::new(cred_path), home_dir)
                .parent()
                .map(Path::to_path_buf)
                .unwrap_or_else(|| home_dir.join(".claude"))
        } else {
            home_dir.join(".claude")
        };
        collect_jsonl_files(&base.join("projects"), modified_since)
    }

    fn sample_from_line(&self, line: &str) -> Option<TokenSample> {
        Self::parse_line(line)
    }
}

/// Codex rollout log reader (`~/.codex/**/*.jsonl`).
pub struct CodexTokenLog;

impl CodexTokenLog {
    const MAXIMUM_TOKEN_COUNT: u64 = 1_000_000_000_000;

    fn extract_count(v: Option<&serde_json::Value>) -> u64 {
        let Some(val) = v else { return 0 };
        let Some(n) = val.as_u64() else { return 0 };
        if n <= Self::MAXIMUM_TOKEN_COUNT {
            n
        } else {
            0
        }
    }

    pub fn parse_line(line: &str) -> Option<TokenSample> {
        if !line.contains("\"token_count\"") {
            return None;
        }
        let doc: serde_json::Value = serde_json::from_str(line).ok()?;
        let timestamp = parse_json_timestamp(doc.get("timestamp")?)?;
        let payload = doc.get("payload")?;
        if payload.get("type")?.as_str()? != "token_count" {
            return None;
        }
        let info = payload.get("info")?;
        let last = info.get("last_token_usage")?;

        let fields = [
            last.get("input_tokens"),
            last.get("cached_input_tokens"),
            last.get("output_tokens"),
            last.get("cache_write_input_tokens"),
        ];
        if !fields.iter().any(|f| f.and_then(|v| v.as_f64()).is_some()) {
            return None;
        }

        let input = Self::extract_count(last.get("input_tokens"));
        let cached = Self::extract_count(last.get("cached_input_tokens"));
        let tally = TokenTally::new(
            input.saturating_sub(cached),
            Self::extract_count(last.get("output_tokens")),
            cached,
            Self::extract_count(last.get("cache_write_input_tokens")),
        );
        let id = info
            .get("total_token_usage")
            .and_then(|t| t.get("total_tokens"))
            .and_then(|v| v.as_u64())
            .map(|n| n.to_string());
        Some(TokenSample {
            timestamp,
            tally,
            id,
        })
    }
}

impl TokenLogReader for CodexTokenLog {
    fn kind(&self) -> ProviderKind {
        ProviderKind::Codex
    }

    fn log_files(
        &self,
        account: &AgentAccount,
        home_dir: &Path,
        modified_since: DateTime<Utc>,
    ) -> Vec<PathBuf> {
        let root = account
            .setting(ProviderSettingKey::HOME_PATH)
            .map(|p| expand_tilde_with_home(Path::new(p), home_dir))
            .unwrap_or_else(|| home_dir.join(".codex"));
        collect_jsonl_files(&root, modified_since)
    }

    fn sample_from_line(&self, line: &str) -> Option<TokenSample> {
        Self::parse_line(line)
    }
}

fn parse_json_timestamp(val: &serde_json::Value) -> Option<DateTime<Utc>> {
    if let Some(s) = val.as_str() {
        return parse_flex_datetime(s);
    }
    if let Some(f) = val.as_f64() {
        let secs = if f.abs() >= 1e12 { f / 1000.0 } else { f };
        return crate::models::datetime_from_unix_f64(secs);
    }
    None
}

fn expand_tilde_with_home(path: &Path, home_dir: &Path) -> PathBuf {
    let Some(s) = path.to_str() else {
        return path.to_path_buf();
    };
    if s == "~" {
        return home_dir.to_path_buf();
    }
    if let Some(rest) = s.strip_prefix("~/") {
        return home_dir.join(rest);
    }
    path.to_path_buf()
}

fn collect_jsonl_files(root: &Path, modified_since: DateTime<Utc>) -> Vec<PathBuf> {
    if !root.exists() {
        return Vec::new();
    }
    let mut stack = vec![root.to_path_buf()];
    let mut out = Vec::new();
    while let Some(dir) = stack.pop() {
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let Ok(meta) = entry.metadata() else {
                continue;
            };
            if meta.is_dir() {
                stack.push(path);
            } else if meta.is_file() && path.extension().and_then(|e| e.to_str()) == Some("jsonl") {
                if let Ok(mtime) = meta.modified() {
                    let dt: DateTime<Utc> = mtime.into();
                    if dt >= modified_since {
                        out.push(path);
                    }
                }
            }
        }
    }
    out.sort();
    out
}

/// Persisted `token-ledger.json` schema (version 2, matching macOS `TokenLedgerDocument`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TokenLedgerDocument {
    pub version: u32,
    pub files: BTreeMap<String, TokenLedgerFile>,
}

impl Default for TokenLedgerDocument {
    fn default() -> Self {
        Self {
            version: Self::CURRENT_VERSION,
            files: BTreeMap::new(),
        }
    }
}

impl TokenLedgerDocument {
    pub const CURRENT_VERSION: u32 = 2;
    pub const COUNT_CEILING: u64 = (i64::MAX as u64) / 8;

    pub fn bounded_tally(t: TokenTally) -> TokenTally {
        TokenTally::new(
            t.input.min(Self::COUNT_CEILING),
            t.output.min(Self::COUNT_CEILING),
            t.cache_read.min(Self::COUNT_CEILING),
            t.cache_write.min(Self::COUNT_CEILING),
        )
    }

    pub fn sum_tally(lhs: TokenTally, rhs: TokenTally) -> TokenTally {
        let add = |a: u64, b: u64| {
            a.min(Self::COUNT_CEILING)
                .saturating_add(b.min(Self::COUNT_CEILING))
                .min(Self::COUNT_CEILING)
        };
        TokenTally::new(
            add(lhs.input, rhs.input),
            add(lhs.output, rhs.output),
            add(lhs.cache_read, rhs.cache_read),
            add(lhs.cache_write, rhs.cache_write),
        )
    }

    pub fn decode(data: &[u8]) -> Option<Self> {
        let doc: Self = serde_json::from_slice(data).ok()?;
        if doc.version != Self::CURRENT_VERSION {
            return None;
        }
        Some(doc)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TokenLedgerFile {
    pub offset: u64,
    pub size: u64,
    #[serde(with = "serde_flex_date")]
    pub modified_at: DateTime<Utc>,
    #[serde(with = "serde_flex_date")]
    pub listed_at: DateTime<Utc>,
    pub skipping_line: bool,
    pub recent_requests: Vec<TokenLedgerRequest>,
    pub buckets: Vec<TokenLedgerBucket>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TokenLedgerRequest {
    pub id: String,
    pub minute: i64,
    pub tally: TokenTally,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TokenLedgerBucket {
    pub minute: i64,
    pub tally: TokenTally,
}

/// Limits controlling one incremental scan pass.
#[derive(Debug, Clone, Copy)]
pub struct TokenScannerLimits {
    pub read_budget: usize,
    pub chunk_size: usize,
    pub maximum_line_bytes: usize,
    pub recent_identifier_limit: usize,
    pub retention_secs: i64,
    pub listing_precision_secs: i64,
}

impl Default for TokenScannerLimits {
    fn default() -> Self {
        Self {
            read_budget: 256 << 20,
            chunk_size: 1 << 20,
            maximum_line_bytes: 8 << 20,
            recent_identifier_limit: 512,
            retention_secs: 35 * 24 * 3600,
            listing_precision_secs: 3600,
        }
    }
}

struct LedgerInner {
    loaded: Option<TokenLedgerDocument>,
    may_persist: bool,
    has_unsaved_changes: bool,
    last_saved_at: Option<DateTime<Utc>>,
    backlogged_accounts: HashSet<Uuid>,
}

/// Incremental token scanner / ledger with `token-ledger.json` persistence.
pub struct TokenLedger<S: AppStorage> {
    storage: S,
    home_dir: PathBuf,
    limits: TokenScannerLimits,
    inner: Mutex<LedgerInner>,
}

/// Alias matching cross-platform specification terminology.
pub type TokenScanner<S> = TokenLedger<S>;

impl<S: AppStorage> TokenLedger<S> {
    const SAVE_INTERVAL_SECS: i64 = 10 * 60;

    pub fn new(storage: S, home_dir: PathBuf) -> Self {
        Self::with_limits(storage, home_dir, TokenScannerLimits::default())
    }

    pub fn with_limits(storage: S, home_dir: PathBuf, limits: TokenScannerLimits) -> Self {
        Self {
            storage,
            home_dir,
            limits,
            inner: Mutex::new(LedgerInner {
                loaded: None,
                may_persist: true,
                has_unsaved_changes: false,
                last_saved_at: None,
                backlogged_accounts: HashSet::new(),
            }),
        }
    }

    /// Scans new log bytes within read budget and sums tokens for each `(start, end)` interval.
    pub fn count(
        &self,
        account: &AgentAccount,
        reader: &dyn TokenLogReader,
        intervals: &[(DateTime<Utc>, DateTime<Utc>)],
        now: DateTime<Utc>,
    ) -> TokenCountResult {
        let Some(earliest) = intervals.iter().map(|(s, _)| *s).min() else {
            return TokenCountResult::Ready(Vec::new());
        };
        let mut inner = self.inner.lock().expect("token ledger mutex");
        self.ensure_loaded_locked(&mut inner);

        let mut budget = self.limits.read_budget;
        let mut keys = HashSet::new();
        let mut backlog = false;
        let mut readable = 0usize;
        let mut did_change = false;

        if let Some(ledger) = inner.loaded.as_mut() {
            for path in reader.log_files(account, &self.home_dir, earliest) {
                let key = path.to_string_lossy().to_string();
                if !keys.insert(key.clone()) {
                    continue;
                }
                match self.advance_file(
                    &path,
                    &key,
                    reader,
                    now,
                    &mut budget,
                    ledger,
                    &mut did_change,
                ) {
                    FileProgress::Unreadable => {}
                    FileProgress::Complete => readable += 1,
                    FileProgress::Pending => {
                        readable += 1;
                        backlog = true;
                    }
                }
            }
        }

        if did_change {
            inner.has_unsaved_changes = true;
        }
        let completes_backlog = inner.backlogged_accounts.contains(&account.id) && !backlog;
        if backlog {
            inner.backlogged_accounts.insert(account.id);
        } else {
            inner.backlogged_accounts.remove(&account.id);
        }

        let save_due = inner.last_saved_at.is_none_or(|last| {
            let elapsed = (now - last).num_seconds();
            !(0..Self::SAVE_INTERVAL_SECS).contains(&elapsed)
        });
        if completes_backlog || (inner.has_unsaved_changes && save_due) {
            if let Some(mut ledger) = inner.loaded.take() {
                self.save_locked(&mut ledger, &mut inner, now);
                inner.loaded = Some(ledger);
            }
        }

        if backlog {
            return TokenCountResult::Backlog;
        }
        if readable == 0 {
            return TokenCountResult::Unavailable;
        }
        let Some(ledger) = inner.loaded.as_ref() else {
            return TokenCountResult::Unavailable;
        };
        let totals = intervals
            .iter()
            .map(|&(start, end)| Self::sum_interval(start, end, &keys, ledger))
            .collect();
        TokenCountResult::Ready(totals)
    }

    pub fn flush(&self, now: DateTime<Utc>) {
        let mut inner = self.inner.lock().expect("token ledger mutex");
        if !inner.has_unsaved_changes {
            return;
        }
        if let Some(mut ledger) = inner.loaded.take() {
            self.save_locked(&mut ledger, &mut inner, now);
            inner.loaded = Some(ledger);
        }
    }

    fn ensure_loaded_locked(&self, inner: &mut LedgerInner) {
        if inner.loaded.is_some() {
            return;
        }
        let mut loaded = TokenLedgerDocument::default();
        match self.storage.load_token_ledger() {
            Ok(Some(bytes)) => {
                if let Some(doc) = TokenLedgerDocument::decode(&bytes) {
                    loaded = doc;
                }
            }
            Ok(None) => {}
            Err(_) => {
                inner.may_persist = false;
            }
        }
        inner.loaded = Some(loaded);
    }

    fn save_locked(
        &self,
        ledger: &mut TokenLedgerDocument,
        inner: &mut LedgerInner,
        now: DateTime<Utc>,
    ) {
        let cutoff = now - Duration::seconds(self.limits.retention_secs);
        let oldest_min = cutoff.timestamp().div_euclid(60);
        ledger.files.retain(|_, f| f.listed_at >= cutoff);
        for file in ledger.files.values_mut() {
            file.buckets.retain(|b| b.minute >= oldest_min);
        }
        if !inner.may_persist {
            return;
        }
        if let Ok(bytes) = serde_json::to_vec(ledger) {
            if self.storage.save_token_ledger(&bytes).is_ok() {
                inner.last_saved_at = Some(now);
                inner.has_unsaved_changes = false;
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn advance_file(
        &self,
        path: &Path,
        key: &str,
        reader: &dyn TokenLogReader,
        now: DateTime<Utc>,
        budget: &mut usize,
        ledger: &mut TokenLedgerDocument,
        did_change: &mut bool,
    ) -> FileProgress {
        let Ok(meta) = fs::metadata(path) else {
            return FileProgress::Unreadable;
        };
        let size = meta.len();
        let modified: Option<DateTime<Utc>> = meta.modified().ok().map(|t: SystemTime| t.into());

        let mut file_state = match ledger.files.get(key) {
            Some(known) if !Self::is_replaced(known, size, modified) => known.clone(),
            _ => TokenLedgerFile {
                offset: 0,
                size: 0,
                modified_at: DateTime::from_timestamp(0, 0).expect("epoch"),
                listed_at: DateTime::from_timestamp(0, 0).expect("epoch"),
                skipping_line: false,
                recent_requests: Vec::new(),
                buckets: Vec::new(),
            },
        };

        if (now - file_state.listed_at).num_seconds() >= self.limits.listing_precision_secs {
            file_state.listed_at = now;
        }
        file_state.size = size;
        if let Some(m) = modified {
            file_state.modified_at = m;
        }

        let mut bucket_map: BTreeMap<i64, TokenTally> = BTreeMap::new();
        for b in &file_state.buckets {
            bucket_map
                .entry(b.minute)
                .and_modify(|cur| *cur = TokenLedgerDocument::sum_tally(*cur, b.tally))
                .or_insert(b.tally);
        }

        let mut recent: VecDeque<TokenLedgerRequest> =
            file_state.recent_requests.into_iter().collect();
        let mut committed_offset = file_state.offset;
        let mut next_offset = file_state.offset;
        let mut skipping = file_state.skipping_line;
        let mut pending_buf: Vec<u8> = Vec::new();
        let mut progress = FileProgress::Complete;

        let Ok(mut file) = File::open(path) else {
            return FileProgress::Unreadable;
        };

        while next_offset < size {
            if *budget == 0 {
                progress = FileProgress::Pending;
                break;
            }
            let to_read = (self.limits.chunk_size as u64)
                .min(*budget as u64)
                .min(size - next_offset) as usize;
            if file.seek(SeekFrom::Start(next_offset)).is_err() {
                progress = FileProgress::Unreadable;
                break;
            }
            let mut chunk = vec![0u8; to_read];
            let Ok(n) = file.read(&mut chunk) else {
                progress = FileProgress::Unreadable;
                break;
            };
            if n == 0 {
                break;
            }
            chunk.truncate(n);
            let chunk_start = next_offset;
            *budget = budget.saturating_sub(n);
            next_offset += n as u64;

            for (idx, &byte) in chunk.iter().enumerate() {
                if byte == b'\n' {
                    if !skipping {
                        if let Ok(line_str) = std::str::from_utf8(&pending_buf) {
                            let trimmed = line_str.trim_end_matches('\r');
                            Self::record_line(
                                trimmed,
                                reader,
                                &mut bucket_map,
                                &mut recent,
                                self.limits.recent_identifier_limit,
                            );
                        }
                    }
                    pending_buf.clear();
                    skipping = false;
                    committed_offset = chunk_start + (idx as u64) + 1;
                } else if !skipping {
                    if pending_buf.len() >= self.limits.maximum_line_bytes {
                        pending_buf.clear();
                        skipping = true;
                    } else {
                        pending_buf.push(byte);
                    }
                }
            }
            if skipping {
                committed_offset = next_offset;
            }
        }

        file_state.offset = committed_offset;
        file_state.skipping_line = skipping;
        file_state.recent_requests = recent.into_iter().collect();
        file_state.buckets = bucket_map
            .into_iter()
            .map(|(minute, tally)| TokenLedgerBucket { minute, tally })
            .collect();
        if ledger.files.get(key) != Some(&file_state) {
            ledger.files.insert(key.to_string(), file_state);
            *did_change = true;
        }
        progress
    }

    fn is_replaced(known: &TokenLedgerFile, size: u64, modified: Option<DateTime<Utc>>) -> bool {
        let known_end = known.size.max(known.offset);
        if size < known_end {
            return true;
        }
        if let Some(m) = modified {
            if m < known.modified_at {
                return true;
            }
            if size == known_end && known_end > 0 && m > known.modified_at {
                return true;
            }
        }
        false
    }

    fn record_line(
        line: &str,
        reader: &dyn TokenLogReader,
        buckets: &mut BTreeMap<i64, TokenTally>,
        recent: &mut VecDeque<TokenLedgerRequest>,
        limit: usize,
    ) {
        let Some(sample) = reader.sample_from_line(line) else {
            return;
        };
        let minute = sample.timestamp.timestamp().div_euclid(60);
        let tally = TokenLedgerDocument::bounded_tally(sample.tally);
        let Some(id) = sample.id else {
            buckets
                .entry(minute)
                .and_modify(|cur| *cur = TokenLedgerDocument::sum_tally(*cur, tally))
                .or_insert(tally);
            return;
        };

        if let Some(existing) = recent.iter_mut().find(|r| r.id == id) {
            let largest = existing.tally.component_max(tally);
            if largest == existing.tally {
                return;
            }
            let delta = largest.saturating_sub(existing.tally);
            let target_min = existing.minute;
            existing.tally = largest;
            buckets
                .entry(target_min)
                .and_modify(|cur| *cur = TokenLedgerDocument::sum_tally(*cur, delta))
                .or_insert(delta);
        } else {
            if recent.len() >= limit && limit > 0 {
                recent.pop_front();
            }
            recent.push_back(TokenLedgerRequest { id, minute, tally });
            buckets
                .entry(minute)
                .and_modify(|cur| *cur = TokenLedgerDocument::sum_tally(*cur, tally))
                .or_insert(tally);
        }
    }

    fn sum_interval(
        start: DateTime<Utc>,
        end: DateTime<Utc>,
        keys: &HashSet<String>,
        ledger: &TokenLedgerDocument,
    ) -> TokenTally {
        let first_min = start.timestamp().div_euclid(60);
        let end_secs = end.timestamp() as f64 + f64::from(end.timestamp_subsec_nanos()) / 1e9;
        let mut total = TokenTally::ZERO;
        for key in keys {
            let Some(file) = ledger.files.get(key) else {
                continue;
            };
            for b in &file.buckets {
                if b.minute >= first_min && ((b.minute as f64) * 60.0) < end_secs {
                    total = TokenLedgerDocument::sum_tally(total, b.tally);
                }
            }
        }
        total
    }
}

enum FileProgress {
    Unreadable,
    Complete,
    Pending,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::storage::InMemoryAppStorage;
    use tempfile::TempDir;

    #[test]
    fn scans_claude_and_codex_logs_incrementally_and_deduplicates_requests() {
        let tmp = TempDir::new().unwrap();
        let home = tmp.path();
        let now = Utc::now();
        let ts = (now - Duration::minutes(10)).to_rfc3339_opts(chrono::SecondsFormat::Secs, true);

        // Claude log with two lines for same request id (streaming output grows from 100 -> 250).
        let claude_dir = home.join(".claude").join("projects").join("demo");
        fs::create_dir_all(&claude_dir).unwrap();
        let claude_log = claude_dir.join("session.jsonl");
        let line1 = format!(
            r#"{{"type":"assistant","timestamp":"{ts}","message":{{"id":"msg_1","usage":{{"input_tokens":500,"output_tokens":100,"cache_creation_input_tokens":50,"cache_read_input_tokens":1000}}}}}}"#
        );
        let line2 = format!(
            r#"{{"type":"assistant","timestamp":"{ts}","message":{{"id":"msg_1","usage":{{"input_tokens":500,"output_tokens":250,"cache_creation_input_tokens":50,"cache_read_input_tokens":1000}}}}}}"#
        );
        fs::write(&claude_log, format!("{line1}\n{line2}\n")).unwrap();

        let ledger = TokenScanner::new(InMemoryAppStorage::new(), home.to_path_buf());
        let acc = AgentAccount::new("Claude Code", ProviderKind::ClaudeCode);
        let interval = (now - Duration::hours(5), now);
        let res = ledger.count(&acc, &ClaudeCodeTokenLog, &[interval], now);
        assert_eq!(
            res,
            TokenCountResult::Ready(vec![TokenTally::new(500, 250, 1000, 50)])
        );

        // Codex log with cached tokens subtracted from input_tokens.
        let codex_dir = home.join(".codex").join("sessions");
        fs::create_dir_all(&codex_dir).unwrap();
        let codex_line = format!(
            r#"{{"timestamp":"{ts}","payload":{{"type":"token_count","info":{{"last_token_usage":{{"input_tokens":1000,"cached_input_tokens":600,"output_tokens":200}},"total_token_usage":{{"total_tokens":1200}}}}}}}}"#
        );
        fs::write(codex_dir.join("rollout.jsonl"), format!("{codex_line}\n")).unwrap();
        let codex_acc = AgentAccount::new("Codex", ProviderKind::Codex);
        let cres = ledger.count(&codex_acc, &CodexTokenLog, &[interval], now);
        assert_eq!(
            cres,
            TokenCountResult::Ready(vec![TokenTally::new(400, 200, 600, 0)])
        );
    }
}
