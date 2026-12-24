//! Grok Build (`~/.grok/auth.json` + `https://cli-chat-proxy.grok.com/v1/billing?format=credits` +
//! `grok models` renewal) and Grok Bot (local cache reader).

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Duration;

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading, QuotaWindow,
    SnapshotSource, UsageFact, WindowKind,
};
use cupo_core::presentation::StandardWindow;

use crate::env::{HttpRequest, HttpResponse, ProviderEnv, SecretString};
use crate::money::{json_f64, non_blank_str, parse_json_date};
use crate::traits::UsageProvider;

pub struct GrokBuildProvider;

struct GrokSession {
    key: SecretString,
    expires_at: Option<DateTime<Utc>>,
    email: Option<String>,
}

impl GrokSession {
    const EXPIRY_MARGIN_SECS: i64 = 60;

    fn is_expired(&self, now: DateTime<Utc>) -> bool {
        self.expires_at
            .is_some_and(|exp| exp <= now + chrono::Duration::seconds(Self::EXPIRY_MARGIN_SECS))
    }
}

impl GrokBuildProvider {
    pub const BILLING_URL: &'static str =
        "https://cli-chat-proxy.grok.com/v1/billing?format=credits";

    fn grok_home(account: &AgentAccount, env: &ProviderEnv) -> PathBuf {
        account
            .setting(ProviderSettingKey::HOME_PATH)
            .map(|p| env.expand_tilde(p))
            .unwrap_or_else(|| env.home(&[".grok"]))
    }

    fn read_session(home: &Path, env: &ProviderEnv) -> Result<GrokSession, ProviderError> {
        let file = home.join("auth.json");
        if !env.files.exists(&file) {
            return Err(ProviderError::NotInstalled(
                "Run `grok login` to sign in to Grok Build.".into(),
            ));
        }
        let bytes = env.files.read_bytes(&file).map_err(|_| {
            ProviderError::InvalidResponse("Could not read ~/.grok/auth.json.".into())
        })?;
        let root: Value = serde_json::from_slice(&bytes).map_err(|_| {
            ProviderError::InvalidResponse("Could not parse ~/.grok/auth.json.".into())
        })?;
        let entries = root.as_object().ok_or_else(|| {
            ProviderError::InvalidResponse("~/.grok/auth.json is not a JSON object.".into())
        })?;

        let mut keys: Vec<&String> = entries.keys().collect();
        keys.sort();
        let mut best: Option<GrokSession> = None;

        for k in keys {
            let entry = &entries[k];
            let Some(token) = entry
                .get("key")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let cand = GrokSession {
                key: SecretString::new(token),
                expires_at: entry.get("expires_at").and_then(parse_json_date),
                email: entry
                    .get("email")
                    .and_then(Value::as_str)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string),
            };
            let take = match &best {
                None => true,
                Some(cur) => match (cand.expires_at, cur.expires_at) {
                    (Some(c), Some(b)) => c > b,
                    (Some(_), None) => true,
                    _ => false,
                },
            };
            if take {
                best = Some(cand);
            }
        }

        best.ok_or_else(|| {
            ProviderError::NeedsAuthentication("Run `grok login` to sign in again.".into())
        })
    }

    async fn renew_session(
        account: &AgentAccount,
        home: &Path,
        env: &ProviderEnv,
    ) -> Result<GrokSession, ProviderError> {
        let cli = account
            .setting(ProviderSettingKey::CLI_PATH)
            .map(|p| env.expand_tilde(p))
            .or_else(|| env.processes.locate("grok"))
            .ok_or_else(|| {
                ProviderError::NeedsAuthentication("Run `grok login` to sign in again.".into())
            })?;
        let _ = env
            .processes
            .run(&cli, &["models"], &[], Duration::from_secs(30))
            .await;
        let renewed = Self::read_session(home, env)?;
        if renewed.is_expired(env.now()) {
            return Err(ProviderError::NeedsAuthentication(
                "Run `grok login` to sign in again.".into(),
            ));
        }
        Ok(renewed)
    }

    async fn send_billing(
        key: &SecretString,
        env: &ProviderEnv,
    ) -> Result<HttpResponse, ProviderError> {
        let mut headers = BTreeMap::new();
        headers.insert(
            "Authorization".to_string(),
            format!("Bearer {}", key.expose()),
        );
        headers.insert("Accept".to_string(), "application/json".to_string());
        headers.insert("User-Agent".to_string(), env.user_agent.clone());
        env.http
            .send(HttpRequest::get(Self::BILLING_URL, headers))
            .await
    }

    /// Reads the cached subscription display label from `<home>/settings_cache.json`
    /// matching macOS `GrokBuildPlanReader.swift`.
    fn read_cached_plan_name(home: &Path, env: &ProviderEnv) -> Option<String> {
        let bytes = env
            .files
            .read_bytes(&home.join("settings_cache.json"))
            .ok()?;
        let outer: Value = serde_json::from_slice(&bytes).ok()?;
        let payload_str = outer.get("payload").and_then(Value::as_str)?;
        let settings: Value = serde_json::from_str(payload_str).ok()?;
        settings
            .get("settings")
            .and_then(|s| s.get("subscription_tier_display"))
            .and_then(non_blank_str)
            .map(str::to_string)
    }

    pub fn map_billing_body(
        body: &[u8],
        plan_name: Option<String>,
        account_label: Option<String>,
    ) -> Result<ProviderReading, ProviderError> {
        let root: Value = serde_json::from_slice(body).map_err(|_| {
            ProviderError::InvalidResponse("Grok Build returned an unreadable response.".into())
        })?;
        if !root.is_object() {
            return Err(ProviderError::InvalidResponse(
                "Grok Build returned an unreadable response.".into(),
            ));
        }
        let config = root.get("config").unwrap_or(&Value::Null);
        let pct_val = config.get("creditUsagePercent").unwrap_or(&Value::Null);
        if pct_val.is_null() {
            return Err(ProviderError::Unavailable(
                "Grok Build reported no credit usage for this account.".into(),
            ));
        }
        let percent = json_f64(pct_val).ok_or_else(|| {
            ProviderError::InvalidResponse("Grok Build returned an unreadable credit value.".into())
        })?;

        let period = config.get("currentPeriod").unwrap_or(&Value::Null);
        let start = period
            .get("start")
            .and_then(parse_json_date)
            .or_else(|| config.get("billingPeriodStart").and_then(parse_json_date));
        let end = period
            .get("end")
            .and_then(parse_json_date)
            .or_else(|| config.get("billingPeriodEnd").and_then(parse_json_date));
        let measured = match (start, end) {
            (Some(s), Some(e)) if e > s => Some((e - s).num_milliseconds() as f64 / 1000.0),
            _ => None,
        };
        let period_type = period
            .get("type")
            .and_then(Value::as_str)
            .map(str::to_ascii_uppercase);
        let (win_id, win_kind, win_title, nominal_dur) =
            classify_grok_period(period_type.as_deref(), measured);

        let mut w = QuotaWindow::new(win_id, win_kind, win_title, percent / 100.0);
        w.resets_at = end;
        w.duration = measured.or(nominal_dur);

        let mut facts = Vec::new();
        if let Some(products) = config.get("productUsage").and_then(Value::as_array) {
            let parts: Vec<String> = products
                .iter()
                .filter_map(|p| {
                    let name = p.get("product").and_then(non_blank_str)?;
                    let pct = p.get("percent").and_then(json_f64).filter(|&v| v > 0.0)?;
                    Some(format!("{name} {}%", pct.round() as i64))
                })
                .collect();
            if !parts.is_empty() {
                facts.push(UsageFact::new("Usage by product", parts.join(" · ")));
            }
        }

        let resolved_plan = plan_name.or_else(|| {
            config
                .get("planName")
                .or_else(|| root.get("plan"))
                .and_then(non_blank_str)
                .map(str::to_string)
        });

        Ok(ProviderReading {
            windows: vec![w],
            plan_name: resolved_plan,
            account_label,
            facts,
            source: SnapshotSource::LiveApi,
            data_as_of: None,
        })
    }
}

#[async_trait]
impl UsageProvider for GrokBuildProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GrokBuild
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env.files.exists(&env.home(&[".grok", "auth.json"])) {
            DetectionResult::found("Signed in — credentials found in ~/.grok.")
        } else {
            DetectionResult::not_found("Run `grok login` to sign in to Grok Build.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let home = Self::grok_home(account, env);
        let mut renewed = false;
        let mut session = Self::read_session(&home, env)?;
        if session.is_expired(env.now()) {
            renewed = true;
            session = Self::renew_session(account, &home, env).await?;
        }

        let mut resp = Self::send_billing(&session.key, env).await?;
        if resp.status == 401 {
            if !renewed {
                session = Self::renew_session(account, &home, env).await?;
                resp = Self::send_billing(&session.key, env).await?;
            }
            if resp.status == 401 {
                return Err(ProviderError::NeedsAuthentication(
                    "Run `grok login` to sign in again.".into(),
                ));
            }
        }

        match resp.status {
            200 => {
                let cached_plan = Self::read_cached_plan_name(&home, env);
                Self::map_billing_body(&resp.body, cached_plan, session.email)
            }
            403 => Err(ProviderError::Unavailable(
                "This Grok account does not expose billing credit usage.".into(),
            )),
            429 => Err(ProviderError::RateLimited {
                retry_after: resp.retry_after(env.now()),
            }),
            500..=599 => Err(ProviderError::Network(
                "Grok billing service is temporarily unavailable.".into(),
            )),
            other => Err(ProviderError::InvalidResponse(format!(
                "Grok Build returned unexpected HTTP status {other}."
            ))),
        }
    }
}

/// Exact port of `GrokBuildPeriod.descriptor` (Swift).
fn classify_grok_period(
    period_type_upper: Option<&str>,
    measured: Option<f64>,
) -> (&'static str, WindowKind, &'static str, Option<f64>) {
    if let Some(name) = period_type_upper {
        if name.contains("WEEKLY") {
            return (
                StandardWindow::Weekly.id(),
                StandardWindow::Weekly.kind(),
                StandardWindow::Weekly.title(),
                Some(StandardWindow::Weekly.duration()),
            );
        }
        if name.contains("MONTHLY") {
            return (
                StandardWindow::Monthly.id(),
                StandardWindow::Monthly.kind(),
                StandardWindow::Monthly.title(),
                Some(StandardWindow::Monthly.duration()),
            );
        }
        if name.contains("DAILY") {
            return (
                StandardWindow::Daily.id(),
                StandardWindow::Daily.kind(),
                StandardWindow::Daily.title(),
                Some(StandardWindow::Daily.duration()),
            );
        }
    }
    if let Some(secs) = measured {
        let days = secs / 86_400.0;
        if (6.0..=8.0).contains(&days) {
            return (
                StandardWindow::Weekly.id(),
                StandardWindow::Weekly.kind(),
                StandardWindow::Weekly.title(),
                Some(StandardWindow::Weekly.duration()),
            );
        }
        if (27.0..=32.0).contains(&days) {
            return (
                StandardWindow::Monthly.id(),
                StandardWindow::Monthly.kind(),
                StandardWindow::Monthly.title(),
                Some(StandardWindow::Monthly.duration()),
            );
        }
    }
    ("period", WindowKind::Custom, "Billing period", None)
}

/// RFC 4648 Base32 decoding matching macOS `Base32.swift` (case-insensitive, padding optional).
pub fn decode_base32(input: &str) -> Option<Vec<u8>> {
    let mut symbols = input.as_bytes();
    let mut padding = 0usize;
    while let Some(&b'=') = symbols.last() {
        symbols = &symbols[..symbols.len() - 1];
        padding += 1;
    }
    let remainder = symbols.len() % 8;
    if matches!(remainder, 1 | 3 | 6) {
        return None;
    }
    if padding != 0 && padding != (8 - remainder) % 8 {
        return None;
    }

    let mut out = Vec::with_capacity(symbols.len() * 5 / 8);
    let mut buffer: u64 = 0;
    let mut bits: u32 = 0;
    for &b in symbols {
        let val = match b {
            b'A'..=b'Z' => u64::from(b - b'A'),
            b'a'..=b'z' => u64::from(b - b'a'),
            b'2'..=b'7' => u64::from(b - b'2') + 26,
            _ => return None,
        };
        buffer = (buffer << 5) | val;
        bits += 5;
        if bits >= 8 {
            bits -= 8;
            out.push(((buffer >> bits) & 0xFF) as u8);
            buffer &= (1u64 << bits) - 1;
        }
    }
    Some(out)
}

/// Storage format of a cache entry inside Grok Bot's `sand-client-persistence` folder.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GrokBotCacheFormat {
    /// Legacy `<base32>.blob` containing raw JSON bytes.
    Blob,
    /// Keyed `<hash>.kblob` (Grok Bot 1.15.0+) containing a JSON string key on line 1, `\n`, and JSON payload bytes.
    Kblob,
}

/// Located Grok Bot cache entry paired with the format needed to extract its JSON payload.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GrokBotCacheEntry {
    pub path: PathBuf,
    pub format: GrokBotCacheFormat,
}

/// Grok Bot local cache reader matching macOS `GrokBotProvider` / `GrokBotCacheFiles` /
/// `GrokBotUsageMapper` (zero network traffic).
pub struct GrokBotProvider;

impl GrokBotProvider {
    const PERSISTENCE_DIR: &'static str = "sand-client-persistence";
    const BLOB_SUFFIX: &'static str = ".blob";
    const KBLOB_SUFFIX: &'static str = ".kblob";
    const WEEKLY_KEY_SUFFIX: &'static str = ".weekly-usage.cache";
    /// Upper bound read from the head of a `.kblob` file when sniffing line 1, avoiding full reads of 100KB+ transcripts.
    pub const MAX_KBLOB_HEADER_BYTES: usize = 4096;
    const LATEST_PLAUSIBLE_SECS: f64 = 253_402_300_799.0;

    fn candidate_support_dirs(env: &ProviderEnv) -> Vec<PathBuf> {
        let mut dirs = Vec::new();
        #[cfg(target_os = "macos")]
        {
            dirs.push(env.home(&["Library", "Application Support", "Grok Bot"]));
        }
        #[cfg(target_os = "windows")]
        {
            if let Some(appdata) = env.env_var("APPDATA") {
                dirs.push(PathBuf::from(appdata).join("Grok Bot"));
            }
            dirs.push(env.home(&["AppData", "Roaming", "Grok Bot"]));
            if let Some(local) = env.env_var("LOCALAPPDATA") {
                dirs.push(PathBuf::from(local).join("Grok Bot"));
            }
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            if let Some(xdg) = env.env_var("XDG_CONFIG_HOME") {
                dirs.push(PathBuf::from(xdg).join("Grok Bot"));
                dirs.push(PathBuf::from(xdg).join("grok-bot"));
            }
            dirs.push(env.home(&[".config", "Grok Bot"]));
            dirs.push(env.home(&[".config", "grok-bot"]));
            if let Some(xdg_data) = env.env_var("XDG_DATA_HOME") {
                dirs.push(PathBuf::from(xdg_data).join("Grok Bot"));
            }
            dirs.push(env.home(&[".local", "share", "Grok Bot"]));
        }
        dirs
    }

    fn resolve_support_dir(account: &AgentAccount, env: &ProviderEnv) -> Option<PathBuf> {
        if let Some(explicit) = account.setting(ProviderSettingKey::SUPPORT_PATH) {
            let p = env.expand_tilde(explicit);
            return env.files.exists(&p).then_some(p);
        }
        Self::candidate_support_dirs(env).into_iter().find(|dir| {
            env.files.exists(&dir.join(Self::PERSISTENCE_DIR))
                || env.files.exists(&dir.join("usage-cache.json"))
                || env.files.exists(dir)
        })
    }

    /// Decodes the UTF-8 cache key spelled by `<base32>.blob`, or `None` if invalid.
    pub fn key_from_filename(name: &str) -> Option<String> {
        let encoded = name.strip_suffix(Self::BLOB_SUFFIX)?;
        let bytes = decode_base32(encoded)?;
        String::from_utf8(bytes).ok()
    }

    /// Decodes the JSON-encoded UTF-8 string key on line 1 of a `.kblob` file (before the first
    /// `\n`, tolerating `\r\n`), or `None` if the header has no newline, is invalid UTF-8, or is
    /// not a valid JSON string.
    pub fn key_from_kblob_header(bytes: &[u8]) -> Option<String> {
        let newline = bytes.iter().position(|&b| b == b'\n')?;
        let header = bytes[..newline]
            .strip_suffix(b"\r")
            .unwrap_or(&bytes[..newline]);
        serde_json::from_slice::<String>(header).ok()
    }

    /// Returns the raw JSON payload bytes following the first `\n` of a `.kblob` file.
    pub fn kblob_payload(bytes: &[u8]) -> Option<&[u8]> {
        let newline = bytes.iter().position(|&b| b == b'\n')?;
        Some(&bytes[newline + 1..])
    }

    /// Locates the newest `.weekly-usage.cache` entry across both legacy `<base32>.blob` and
    /// keyed `<hash>.kblob` files inside `<dir>/sand-client-persistence`.
    /// Ties on modification date are broken deterministically by ascending key, then filename.
    fn newest_weekly_usage_entry(
        persistence_dir: &Path,
        env: &ProviderEnv,
    ) -> Result<Option<GrokBotCacheEntry>, ProviderError> {
        let entries = env.files.list_dir(persistence_dir).map_err(|_| {
            ProviderError::InvalidResponse("Could not read Grok Bot local cache folder.".into())
        })?;
        let mut best: Option<(GrokBotCacheEntry, String, String, DateTime<Utc>)> = None;

        for path in entries {
            let Some(fname) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            let (format, key) = if fname.ends_with(Self::BLOB_SUFFIX) {
                let Some(k) = Self::key_from_filename(fname) else {
                    continue;
                };
                (GrokBotCacheFormat::Blob, k)
            } else if fname.ends_with(Self::KBLOB_SUFFIX) {
                let Ok(header) = env.files.read_range(&path, 0, Self::MAX_KBLOB_HEADER_BYTES)
                else {
                    continue;
                };
                let Some(k) = Self::key_from_kblob_header(&header) else {
                    continue;
                };
                (GrokBotCacheFormat::Kblob, k)
            } else {
                continue;
            };
            if !key.ends_with(Self::WEEKLY_KEY_SUFFIX) {
                continue;
            }
            let modified = env
                .files
                .modified_time(&path)
                .unwrap_or(DateTime::<Utc>::MIN_UTC);
            let take = match &best {
                None => true,
                Some((_, best_key, best_fname, best_mod)) => {
                    if modified != *best_mod {
                        modified > *best_mod
                    } else if key != *best_key {
                        key < *best_key
                    } else {
                        fname < best_fname.as_str()
                    }
                }
            };
            if take {
                let fname_owned = fname.to_string();
                best = Some((
                    GrokBotCacheEntry { path, format },
                    key,
                    fname_owned,
                    modified,
                ));
            }
        }
        Ok(best.map(|(entry, _, _, _)| entry))
    }

    fn parse_plausible_instant(val: Option<&Value>) -> Option<DateTime<Utc>> {
        let v = val?;
        let dt = parse_json_date(v)?;
        let secs = dt.timestamp() as f64;
        if secs > 0.0 && secs <= Self::LATEST_PLAUSIBLE_SECS {
            Some(dt)
        } else {
            None
        }
    }

    /// Maps a real Grok Bot `sand-client-persistence` `.blob` JSON document into a `ProviderReading`,
    /// matching macOS `GrokBotUsageMapper.swift` 1:1.
    pub fn map_blob_body(bytes: &[u8]) -> Result<ProviderReading, ProviderError> {
        let doc: Value = serde_json::from_slice(bytes).map_err(|_| {
            ProviderError::InvalidResponse("Could not parse Grok Bot usage cache.".into())
        })?;
        let value = doc.get("value").unwrap_or(&Value::Null);
        if value.get("kind").and_then(Value::as_str) != Some("present") {
            return Err(ProviderError::Unavailable(
                "No weekly usage cached by Grok Bot yet.".into(),
            ));
        }
        let record = value.get("reading").unwrap_or(&Value::Null);
        let usage = record.get("usage").unwrap_or(&Value::Null);
        let percent_used = usage.get("percentUsed").and_then(json_f64).ok_or_else(|| {
            ProviderError::InvalidResponse("Could not parse Grok Bot usage cache.".into())
        })?;

        let mut w = QuotaWindow::new(
            StandardWindow::Weekly.id(),
            StandardWindow::Weekly.kind(),
            StandardWindow::Weekly.title(),
            percent_used / 100.0,
        );
        w.resets_at = Self::parse_plausible_instant(usage.get("nextResetMs"));
        w.duration = Some(StandardWindow::Weekly.duration());

        Ok(ProviderReading {
            windows: vec![w],
            plan_name: usage
                .get("grokPlanLabel")
                .and_then(non_blank_str)
                .map(str::to_string),
            account_label: None,
            facts: vec![],
            source: SnapshotSource::LocalCache,
            data_as_of: Self::parse_plausible_instant(record.get("readAtMs")),
        })
    }

    fn map_legacy_cache_body(bytes: &[u8]) -> Result<ProviderReading, ProviderError> {
        let doc: Value = serde_json::from_slice(bytes).map_err(|_| {
            ProviderError::InvalidResponse("Could not parse Grok Bot usage cache.".into())
        })?;
        let used_pct = doc
            .get("usedPercent")
            .or_else(|| doc.get("creditUsagePercent"))
            .and_then(json_f64)
            .ok_or_else(|| {
                ProviderError::Unavailable("No weekly usage cached by Grok Bot yet.".into())
            })?;
        let mut w = QuotaWindow::new(
            StandardWindow::Weekly.id(),
            WindowKind::Weekly,
            StandardWindow::Weekly.title(),
            used_pct / 100.0,
        );
        w.resets_at = Self::parse_plausible_instant(doc.get("resetsAt"));
        w.duration = Some(StandardWindow::Weekly.duration());

        Ok(ProviderReading {
            windows: vec![w],
            plan_name: doc
                .get("planName")
                .and_then(non_blank_str)
                .map(str::to_string),
            account_label: None,
            facts: vec![],
            source: SnapshotSource::LocalCache,
            data_as_of: Self::parse_plausible_instant(doc.get("updatedAt")),
        })
    }
}

#[async_trait]
impl UsageProvider for GrokBotProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::GrokBot
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        for dir in Self::candidate_support_dirs(env) {
            if env.files.exists(&dir.join(Self::PERSISTENCE_DIR))
                || env.files.exists(&dir.join("usage-cache.json"))
            {
                return DetectionResult::found("Grok Bot local usage cache is present.");
            }
        }
        DetectionResult::not_found("Grok Bot was not found on this machine.")
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let dir = Self::resolve_support_dir(account, env).ok_or_else(|| {
            ProviderError::NotInstalled("Grok Bot data folder was not found.".into())
        })?;

        // 1. Real Grok Bot format: `<support_dir>/sand-client-persistence/<base32>.blob`
        //    or `<hash>.kblob` (Grok Bot 1.15.0+ keyed blob format)
        let persistence = dir.join(Self::PERSISTENCE_DIR);
        if env.files.exists(&persistence) {
            if let Some(entry) = Self::newest_weekly_usage_entry(&persistence, env)? {
                let bytes = env.files.read_bytes(&entry.path).map_err(|_| {
                    ProviderError::InvalidResponse("Could not read Grok Bot usage cache.".into())
                })?;
                let payload = match entry.format {
                    GrokBotCacheFormat::Blob => bytes.as_slice(),
                    GrokBotCacheFormat::Kblob => Self::kblob_payload(&bytes).ok_or_else(|| {
                        ProviderError::InvalidResponse(
                            "Could not parse Grok Bot usage cache.".into(),
                        )
                    })?,
                };
                return Self::map_blob_body(payload);
            }
        }

        // 2. Legacy `usage-cache.json` fallback
        let cache_file = dir.join("usage-cache.json");
        if env.files.exists(&cache_file) {
            let bytes = env.files.read_bytes(&cache_file).map_err(|_| {
                ProviderError::InvalidResponse("Could not read Grok Bot usage cache.".into())
            })?;
            return Self::map_legacy_cache_body(&bytes);
        }

        Err(ProviderError::Unavailable(
            "Open Grok Bot so it updates its local usage cache.".into(),
        ))
    }
}
