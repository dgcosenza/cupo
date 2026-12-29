//! OpenCode provider: read-only bundled `rusqlite` queries against
//! `~/.local/share/opencode/opencode.db`, reverse log tail for rate-limit errors,
//! optional OpenRouter key lookup, and user-defined daily/weekly token budgets.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use async_trait::async_trait;
use chrono::{DateTime, Datelike, Duration, TimeZone, Utc};
use rusqlite::{Connection, OpenFlags};
use serde_json::Value;

use cupo_core::catalog::ProviderSettingKey;
use cupo_core::models::{
    parse_flex_datetime, AgentAccount, DetectionResult, ProviderError, ProviderKind,
    ProviderReading, QuotaWindow, SnapshotSource, TokenTally, UsageFact, WindowKind,
};
use cupo_core::presentation::{StandardWindow, TokenFormatter};

use crate::env::{HttpRequest, ProviderEnv, SecretString};
use crate::money::{json_f64, MoneyFormat};
use crate::traits::UsageProvider;

pub struct OpenCodeProvider;

#[derive(Debug, Clone, Default)]
pub struct PeriodTotals {
    pub tally: TokenTally,
    pub cost_usd: f64,
    pub messages: u64,
}

#[derive(Debug, Clone, Default)]
pub struct OpenCodeDbReport {
    pub last_5h: PeriodTotals,
    pub today: PeriodTotals,
    pub week: PeriodTotals,
    pub openrouter_today: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpenCodeRateLimit {
    pub date: DateTime<Utc>,
    pub model_id: Option<String>,
}

impl OpenCodeProvider {
    const LOG_MARKER: &'static str = "Rate limit exceeded";
    const LOG_LEVEL: &'static str = "level=ERROR";
    const MAX_LOG_SCAN_BYTES: u64 = 16 << 20;
    const LOG_CHUNK_BYTES: usize = 1 << 20;
    const MAX_KEYS_FILE_BYTES: usize = 1 << 20;
    const OPENROUTER_KEY_URL: &'static str = "https://openrouter.ai/api/v1/key";

    pub fn default_database_path(env: &ProviderEnv) -> PathBuf {
        env.home(&[".local", "share", "opencode", "opencode.db"])
    }

    pub fn default_auth_file(env: &ProviderEnv) -> PathBuf {
        env.home(&[".local", "share", "opencode", "auth.json"])
    }

    pub fn default_log_path(env: &ProviderEnv) -> PathBuf {
        env.home(&[".local", "share", "opencode", "log", "opencode.log"])
    }

    pub fn default_keys_file(env: &ProviderEnv) -> PathBuf {
        env.home(&[".config", "opencode", "keys.env"])
    }

    /// Parses human-entered token budget strings like `5M`, `250k`, `1.5B`, `1000000`.
    pub fn parse_token_budget(raw: &str) -> Option<u64> {
        let s = raw.trim().replace([',', '_'], "");
        if s.is_empty() {
            return None;
        }
        let lower = s.to_ascii_lowercase();
        let (num_str, mult): (&str, f64) = if let Some(n) = lower.strip_suffix('k') {
            (n, 1e3)
        } else if let Some(n) = lower.strip_suffix('m') {
            (n, 1e6)
        } else if let Some(n) = lower.strip_suffix('b') {
            (n, 1e9)
        } else if let Some(n) = lower.strip_suffix('t') {
            (n, 1e12)
        } else {
            (lower.as_str(), 1.0)
        };
        let n: f64 = num_str.trim().parse().ok()?;
        if !n.is_finite() || n <= 0.0 {
            return None;
        }
        let total = (n * mult).round();
        if !total.is_finite() || total <= 0.0 || total > (u64::MAX as f64) {
            return None;
        }
        Some(total as u64)
    }

    /// Queries OpenCode's SQLite database read-only (immutable/read-only mode),
    /// supporting both current (`session_message`) and legacy (`message`) schemas.
    pub fn query_database(
        db_path: &Path,
        now: DateTime<Utc>,
    ) -> Result<OpenCodeDbReport, ProviderError> {
        let conn = Connection::open_with_flags(
            db_path,
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(|_| {
            ProviderError::InvalidResponse("Could not open OpenCode's SQLite database.".into())
        })?;
        let _ = conn.busy_timeout(std::time::Duration::from_secs(2));

        let five_h_start = (now - Duration::hours(5)).timestamp_millis();
        let day_start = Utc
            .with_ymd_and_hms(now.year(), now.month(), now.day(), 0, 0, 0)
            .single()
            .unwrap_or(now)
            .timestamp_millis();
        let weekday_offset = i64::from(now.weekday().num_days_from_monday());
        let week_start = Utc
            .with_ymd_and_hms(now.year(), now.month(), now.day(), 0, 0, 0)
            .single()
            .map(|d| d - Duration::days(weekday_offset))
            .unwrap_or(now - Duration::days(7))
            .timestamp_millis();
        let earliest = five_h_start.min(day_start).min(week_start);

        let sql_current = build_sql(
            "session_message",
            "type",
            "'$.model.providerID'",
            five_h_start,
            day_start,
            week_start,
            earliest,
        );
        let sql_legacy = build_sql(
            "message",
            "json_extract(data, '$.role')",
            "'$.providerID'",
            five_h_start,
            day_start,
            week_start,
            earliest,
        );

        run_summary_query(&conn, &sql_current)
            .or_else(|_| run_summary_query(&conn, &sql_legacy))
            .map_err(|_| {
                ProviderError::InvalidResponse(
                    "OpenCode's database did not contain a readable message table.".into(),
                )
            })
    }

    /// Scans `opencode.log` backwards up to 16 MiB for the newest `Rate limit exceeded` ERROR line.
    pub fn newest_rate_limit(log_path: &Path, env: &ProviderEnv) -> Option<OpenCodeRateLimit> {
        let size = env.files.file_size(log_path)?;
        if size == 0 {
            return None;
        }
        let mut end = size;
        let mut scanned = 0u64;
        let mut carry = String::new();

        while scanned < Self::MAX_LOG_SCAN_BYTES && end > 0 {
            let length = (Self::LOG_CHUNK_BYTES as u64).min(end) as usize;
            let start = end - (length as u64);
            let data = env.files.read_range(log_path, start, length).ok()?;
            let text = String::from_utf8_lossy(&data);
            let mut lines: Vec<String> = text.split('\n').map(str::to_string).collect();
            if !carry.is_empty() {
                if let Some(last) = lines.last_mut() {
                    last.push_str(&carry);
                }
            }
            let partial = start > 0
                && env
                    .files
                    .read_range(log_path, start - 1, 1)
                    .map(|b| b.as_slice() != b"\n")
                    .unwrap_or(true);
            carry = if partial {
                lines.first().cloned().unwrap_or_default()
            } else {
                String::new()
            };
            for line in lines.iter().rev() {
                if let Some(rl) = Self::parse_rate_limit_line(line) {
                    return Some(rl);
                }
            }
            scanned += length as u64;
            end = start;
        }
        None
    }

    pub fn parse_rate_limit_line(line: &str) -> Option<OpenCodeRateLimit> {
        if !line.contains(Self::LOG_MARKER) || !line.contains(Self::LOG_LEVEL) {
            return None;
        }
        let ts = logfmt_field("timestamp", line)?;
        let date = parse_flex_datetime(&ts)?;
        Some(OpenCodeRateLimit {
            date,
            model_id: logfmt_field("modelID", line),
        })
    }

    fn parse_openrouter_env_text(text: &str) -> Option<String> {
        let mut last_key: Option<String> = None;
        for line in text.lines() {
            let trimmed = line.trim();
            if trimmed.is_empty() || trimmed.starts_with('#') {
                continue;
            }
            let stripped = if let Some(after) = trimmed.strip_prefix("export") {
                if after.starts_with(char::is_whitespace) {
                    after.trim_start()
                } else {
                    trimmed
                }
            } else {
                trimmed
            };
            let Some((k, raw)) = stripped.split_once('=') else {
                continue;
            };
            if k.trim() != "OPENROUTER_API_KEY" {
                continue;
            }
            let raw_trimmed = raw.trim();
            let val = if let Some(quote) = raw_trimmed
                .chars()
                .next()
                .filter(|&c| c == '"' || c == '\'')
            {
                raw_trimmed[quote.len_utf8()..]
                    .split(quote)
                    .next()
                    .unwrap_or("")
                    .trim()
            } else {
                // Strip inline `#` comment when at start or preceded by whitespace.
                let mut end = raw_trimmed.len();
                let mut prev_ws = true;
                for (idx, ch) in raw_trimmed.char_indices() {
                    if ch == '#' && prev_ws {
                        end = idx;
                        break;
                    }
                    prev_ws = ch.is_whitespace();
                }
                raw_trimmed[..end].trim()
            };
            last_key = if val.is_empty() {
                None
            } else {
                Some(val.to_string())
            };
        }
        last_key
    }

    fn read_bounded_file(path: &Path, env: &ProviderEnv) -> Option<Vec<u8>> {
        let bytes = env
            .files
            .read_range(path, 0, Self::MAX_KEYS_FILE_BYTES + 1)
            .ok()?;
        if bytes.len() > Self::MAX_KEYS_FILE_BYTES {
            return None;
        }
        Some(bytes)
    }

    fn read_openrouter_key(account: &AgentAccount, env: &ProviderEnv) -> Option<SecretString> {
        let mut candidates = Vec::new();
        if let Some(custom) = account.setting(ProviderSettingKey::KEYS_FILE_PATH) {
            candidates.push(env.expand_tilde(custom));
        }
        candidates.push(Self::default_keys_file(env));

        for path in candidates {
            if let Some(bytes) = Self::read_bounded_file(&path, env) {
                let text = String::from_utf8_lossy(&bytes);
                if let Some(key) = Self::parse_openrouter_env_text(&text) {
                    return Some(SecretString::new(key));
                }
            }
        }
        if let Some(bytes) = Self::read_bounded_file(&Self::default_auth_file(env), env) {
            if let Ok(root) = serde_json::from_slice::<Value>(&bytes) {
                let entry = root.get("openrouter");
                let is_api = entry
                    .and_then(|e| e.get("type"))
                    .and_then(|v| v.as_str())
                    .is_some_and(|t| t == "api");
                if is_api {
                    if let Some(key) = entry
                        .and_then(|e| e.get("key"))
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                    {
                        return Some(SecretString::new(key));
                    }
                }
            }
        }
        if let Some(env_val) = env.env_var("OPENROUTER_API_KEY") {
            let trimmed = env_val.trim();
            if !trimmed.is_empty() {
                return Some(SecretString::new(trimmed));
            }
        }
        None
    }

    fn format_period_fact(p: &PeriodTotals) -> String {
        let tokens = TokenFormatter::format(p.tally.fresh());
        if p.cost_usd > 0.0 {
            format!("{tokens} tokens · {}", MoneyFormat::dollars(p.cost_usd))
        } else {
            format!("{tokens} tokens")
        }
    }
}

fn build_sql(
    table: &str,
    role_expr: &str,
    provider_json_path: &str,
    start_5h: i64,
    start_today: i64,
    start_week: i64,
    earliest: i64,
) -> String {
    let cols = |suffix: &str, start: i64| -> String {
        let cond = format!("CASE WHEN role = 'assistant' AND created >= {start} THEN");
        format!(
            "COALESCE(SUM({cond} input_tokens END), 0) AS input_{suffix},
             COALESCE(SUM({cond} output_tokens END), 0) AS output_{suffix},
             COALESCE(SUM({cond} cache_read_tokens END), 0) AS cache_read_{suffix},
             COALESCE(SUM({cond} cache_write_tokens END), 0) AS cache_write_{suffix},
             COALESCE(SUM({cond} cost_usd END), 0) AS cost_{suffix},
             COUNT(CASE WHEN role = 'assistant' AND created >= {start} THEN 1 END) AS messages_{suffix}"
        )
    };
    format!(
        "SELECT
            {},
            {},
            {},
            COUNT(CASE WHEN role = 'assistant' AND created >= {start_today} AND provider = 'openrouter' THEN 1 END) AS openrouter_today
        FROM (
            SELECT time_created AS created,
                {role_expr} AS role,
                json_extract(data, {provider_json_path}) AS provider,
                COALESCE(json_extract(data, '$.tokens.input'), 0) AS input_tokens,
                COALESCE(json_extract(data, '$.tokens.output'), 0) AS output_tokens,
                COALESCE(json_extract(data, '$.tokens.cache.read'), 0) AS cache_read_tokens,
                COALESCE(json_extract(data, '$.tokens.cache.write'), 0) AS cache_write_tokens,
                COALESCE(json_extract(data, '$.cost'), 0) AS cost_usd
            FROM {table}
            WHERE time_created >= {earliest} AND json_valid(data)
        )",
        cols("5h", start_5h),
        cols("today", start_today),
        cols("week", start_week),
    )
}

fn run_summary_query(conn: &Connection, sql: &str) -> Result<OpenCodeDbReport, rusqlite::Error> {
    let mut stmt = conn.prepare(sql)?;
    stmt.query_row([], |row| {
        let read_period = |base: usize| -> Result<PeriodTotals, rusqlite::Error> {
            let input = row.get::<_, f64>(base)?.max(0.0) as u64;
            let output = row.get::<_, f64>(base + 1)?.max(0.0) as u64;
            let cache_read = row.get::<_, f64>(base + 2)?.max(0.0) as u64;
            let cache_write = row.get::<_, f64>(base + 3)?.max(0.0) as u64;
            let cost_usd = row.get::<_, f64>(base + 4)?;
            let messages = row.get::<_, i64>(base + 5)?.max(0) as u64;
            Ok(PeriodTotals {
                tally: TokenTally::new(input, output, cache_read, cache_write),
                cost_usd: if cost_usd.is_finite() {
                    cost_usd.max(0.0)
                } else {
                    0.0
                },
                messages,
            })
        };
        Ok(OpenCodeDbReport {
            last_5h: read_period(0)?,
            today: read_period(6)?,
            week: read_period(12)?,
            openrouter_today: row.get::<_, i64>(18)?.max(0) as u64,
        })
    })
}

fn logfmt_field(name: &str, line: &str) -> Option<String> {
    let needle = format!("{name}=");
    let mut search_from = 0usize;
    while let Some(pos) = line[search_from..].find(&needle) {
        let abs = search_from + pos;
        let boundary_ok = abs == 0
            || line[..abs]
                .chars()
                .next_back()
                .is_some_and(char::is_whitespace);
        if boundary_ok {
            let val_start = abs + needle.len();
            let rest = &line[val_start..];
            if let Some(after_quote) = rest.strip_prefix('"') {
                let end = after_quote.find('"')?;
                if end > 0 {
                    return Some(after_quote[..end].to_string());
                }
                return None;
            }
            let end = rest.find(char::is_whitespace).unwrap_or(rest.len());
            if end > 0 {
                return Some(rest[..end].to_string());
            }
            return None;
        }
        search_from = abs + needle.len();
    }
    None
}

#[async_trait]
impl UsageProvider for OpenCodeProvider {
    fn kind(&self) -> ProviderKind {
        ProviderKind::OpenCode
    }

    async fn detect(&self, env: &ProviderEnv) -> DetectionResult {
        if env.files.exists(&Self::default_database_path(env)) {
            DetectionResult::found("OpenCode database is present.")
        } else {
            DetectionResult::not_found("Run `opencode` once so that it creates its database.")
        }
    }

    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError> {
        let db_path = account
            .setting(ProviderSettingKey::DATABASE_PATH)
            .map(|p| env.expand_tilde(p))
            .unwrap_or_else(|| Self::default_database_path(env));
        if !env.files.exists(&db_path) {
            return Err(ProviderError::NotInstalled(
                "Run `opencode` once so that it creates its database.".into(),
            ));
        }
        let now = env.now();
        let db_path_clone = db_path.clone();
        let report = tokio::task::spawn_blocking(move || Self::query_database(&db_path_clone, now))
            .await
            .map_err(|_| {
                ProviderError::InvalidResponse("Failed reading OpenCode database.".into())
            })??;

        let mut facts = vec![
            UsageFact::new("Last 5 hours", Self::format_period_fact(&report.last_5h)),
            UsageFact::new("Today", Self::format_period_fact(&report.today)),
            UsageFact::new("This week", Self::format_period_fact(&report.week)),
        ];
        let mut windows = Vec::new();

        // Check OpenCode log for a recent rate-limit failure within 24h.
        if let Some(rl) = Self::newest_rate_limit(&Self::default_log_path(env), env) {
            if (now - rl.date).num_seconds() <= 86_400 {
                let model = rl.model_id.unwrap_or_else(|| "free model".to_string());
                facts.push(UsageFact::new(
                    "Recent rate limit",
                    format!(
                        "{model} at {}",
                        rl.date.to_rfc3339_opts(chrono::SecondsFormat::Secs, true)
                    ),
                ));
            }
        }

        // Optional OpenRouter key check.
        if let Some(or_key) = Self::read_openrouter_key(account, env) {
            let mut headers = BTreeMap::new();
            headers.insert(
                "Authorization".to_string(),
                format!("Bearer {}", or_key.expose()),
            );
            headers.insert("Accept".to_string(), "application/json".to_string());
            headers.insert("User-Agent".to_string(), env.user_agent.clone());
            if let Ok(resp) = env
                .http
                .send(HttpRequest::get(Self::OPENROUTER_KEY_URL, headers))
                .await
            {
                if resp.status == 200 {
                    if let Ok(val) = serde_json::from_slice::<Value>(&resp.body) {
                        if let Some(data) = val.get("data") {
                            let is_free =
                                data.get("is_free_tier").and_then(Value::as_bool) == Some(true);
                            facts.push(UsageFact::new(
                                "OpenRouter plan",
                                if is_free { "Free tier" } else { "Paid tier" },
                            ));
                            if is_free && report.openrouter_today > 0 {
                                let daily_limit = 50.0;
                                let used = (report.openrouter_today as f64).min(daily_limit);
                                let left = (daily_limit - used).max(0.0) as u64;
                                let next_midnight = Utc
                                    .with_ymd_and_hms(now.year(), now.month(), now.day(), 0, 0, 0)
                                    .single()
                                    .map(|d| d + Duration::days(1));
                                let mut w = QuotaWindow::new(
                                    "openrouter_free_daily",
                                    WindowKind::Daily,
                                    "OpenRouter free requests",
                                    used / daily_limit,
                                );
                                w.resets_at = next_midnight;
                                w.duration = Some(StandardWindow::Daily.duration());
                                w.note = Some(format!("{left} of 50 requests left today"));
                                windows.push(w);
                            } else if let Some(limit) =
                                data.get("limit").and_then(json_f64).filter(|&l| l > 0.0)
                            {
                                let rem = data.get("limit_remaining").and_then(json_f64);
                                let used_frac = match rem {
                                    Some(r) => QuotaWindow::clamp(1.0 - r / limit),
                                    None => data
                                        .get("usage")
                                        .and_then(json_f64)
                                        .map(|u| QuotaWindow::clamp(u / limit))
                                        .unwrap_or(0.0),
                                };
                                let mut w = QuotaWindow::new(
                                    "openrouter_key_limit",
                                    WindowKind::Monthly,
                                    "OpenRouter key limit",
                                    used_frac,
                                );
                                w.duration = Some(StandardWindow::Monthly.duration());
                                windows.push(w);
                            }
                        }
                    }
                }
            }
        }

        // User-defined daily & weekly token budgets.
        let next_midnight = Utc
            .with_ymd_and_hms(now.year(), now.month(), now.day(), 0, 0, 0)
            .single()
            .map(|d| d + Duration::days(1));
        if let Some(daily_budget) = account
            .setting(ProviderSettingKey::DAILY_TOKEN_BUDGET)
            .and_then(Self::parse_token_budget)
        {
            let used = report.today.tally.fresh();
            let mut w = QuotaWindow::new(
                "budget_daily",
                WindowKind::Daily,
                "Daily token budget",
                (used as f64) / (daily_budget as f64),
            );
            w.resets_at = next_midnight;
            w.duration = Some(StandardWindow::Daily.duration());
            w.tokens_used = Some(used);
            w.token_breakdown = Some(report.today.tally);
            w.estimated_tokens_left = Some(daily_budget.saturating_sub(used));
            w.tokens_left_is_exact = true;
            windows.push(w);
        }

        if let Some(weekly_budget) = account
            .setting(ProviderSettingKey::WEEKLY_TOKEN_BUDGET)
            .and_then(Self::parse_token_budget)
        {
            let used = report.week.tally.fresh();
            let weekday_offset = i64::from(now.weekday().num_days_from_monday());
            let next_monday = Utc
                .with_ymd_and_hms(now.year(), now.month(), now.day(), 0, 0, 0)
                .single()
                .map(|d| d + Duration::days(7 - weekday_offset));
            let mut w = QuotaWindow::new(
                "budget_weekly",
                WindowKind::Weekly,
                "Weekly token budget",
                (used as f64) / (weekly_budget as f64),
            );
            w.resets_at = next_monday;
            w.duration = Some(StandardWindow::Weekly.duration());
            w.tokens_used = Some(used);
            w.token_breakdown = Some(report.week.tally);
            w.estimated_tokens_left = Some(weekly_budget.saturating_sub(used));
            w.tokens_left_is_exact = true;
            windows.push(w);
        }

        Ok(ProviderReading {
            windows,
            plan_name: None,
            account_label: None,
            facts,
            source: SnapshotSource::LocalCache,
            data_as_of: None,
        })
    }
}
