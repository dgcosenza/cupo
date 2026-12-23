//! Core data models with 100% algorithmic and JSON interoperability parity with macOS Cupo.

use std::collections::BTreeMap;
use std::fmt;
use std::str::FromStr;

use chrono::{DateTime, Datelike, NaiveDate, TimeZone, Timelike, Utc};
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use thiserror::Error;
use uuid::Uuid;

use crate::redactor::SecretRedactor;

/// Serde helper that serializes `DateTime<Utc>` as RFC 3339 (`YYYY-MM-DDTHH:MM:SSZ`)
/// and deserializes from either RFC 3339 strings OR Unix epoch seconds (int or float),
/// ensuring seamless interoperability with both macOS Cupo backups (ISO 8601) and storage (Unix seconds).
pub mod serde_flex_date {
    use super::*;
    use serde::de::{self, Visitor};

    pub fn serialize<S: Serializer>(
        date: &DateTime<Utc>,
        serializer: S,
    ) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(&date.to_rfc3339_opts(chrono::SecondsFormat::Secs, true))
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<DateTime<Utc>, D::Error> {
        struct FlexDateVisitor;

        impl<'de> Visitor<'de> for FlexDateVisitor {
            type Value = DateTime<Utc>;

            fn expecting(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
                formatter.write_str("an RFC 3339 timestamp string or Unix epoch seconds")
            }

            fn visit_str<E: de::Error>(self, v: &str) -> Result<Self::Value, E> {
                parse_flex_datetime(v).ok_or_else(|| E::custom(format!("invalid timestamp: {v}")))
            }

            fn visit_i64<E: de::Error>(self, v: i64) -> Result<Self::Value, E> {
                DateTime::from_timestamp(v, 0)
                    .ok_or_else(|| E::custom(format!("timestamp out of range: {v}")))
            }

            fn visit_u64<E: de::Error>(self, v: u64) -> Result<Self::Value, E> {
                let secs = i64::try_from(v).map_err(|_| E::custom("timestamp overflow"))?;
                DateTime::from_timestamp(secs, 0)
                    .ok_or_else(|| E::custom(format!("timestamp out of range: {v}")))
            }

            fn visit_f64<E: de::Error>(self, v: f64) -> Result<Self::Value, E> {
                datetime_from_unix_f64(v)
                    .ok_or_else(|| E::custom(format!("invalid float timestamp: {v}")))
            }
        }

        deserializer.deserialize_any(FlexDateVisitor)
    }
}

pub mod serde_opt_flex_date {
    use super::*;

    pub fn serialize<S: Serializer>(
        date: &Option<DateTime<Utc>>,
        serializer: S,
    ) -> Result<S::Ok, S::Error> {
        match date {
            Some(dt) => serde_flex_date::serialize(dt, serializer),
            None => serializer.serialize_none(),
        }
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<Option<DateTime<Utc>>, D::Error> {
        let val: Option<serde_json::Value> = Option::deserialize(deserializer)?;
        match val {
            None | Some(serde_json::Value::Null) => Ok(None),
            Some(serde_json::Value::String(s)) => Ok(parse_flex_datetime(&s)),
            Some(serde_json::Value::Number(n)) => {
                if let Some(i) = n.as_i64() {
                    Ok(DateTime::from_timestamp(i, 0))
                } else if let Some(f) = n.as_f64() {
                    Ok(datetime_from_unix_f64(f))
                } else {
                    Ok(None)
                }
            }
            Some(_) => Ok(None),
        }
    }
}

/// Convert Unix epoch seconds (`f64`) to `DateTime<Utc>`.
pub fn datetime_from_unix_f64(secs: f64) -> Option<DateTime<Utc>> {
    if !secs.is_finite() {
        return None;
    }
    // Clamp absurdly large timestamps (e.g. Swift's distantPast/distantFuture outside i64/chrono range).
    let clamped = secs.clamp(-62_135_596_800.0, 253_402_300_799.0);
    let whole = clamped.floor() as i64;
    let frac = clamped - (whole as f64);
    let nanos = (frac * 1_000_000_000.0).round() as u32;
    let (adj_secs, adj_nanos) = if nanos >= 1_000_000_000 {
        (whole.checked_add(1)?, nanos - 1_000_000_000)
    } else {
        (whole, nanos)
    };
    DateTime::from_timestamp(adj_secs, adj_nanos)
}

/// Parse an RFC 3339 / ISO 8601 string or numeric Unix seconds/milliseconds string into `DateTime<Utc>`.
pub fn parse_flex_datetime(raw: &str) -> Option<DateTime<Utc>> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Ok(dt) = DateTime::parse_from_rfc3339(trimmed) {
        return Some(dt.with_timezone(&Utc));
    }
    if let Ok(num) = trimmed.parse::<f64>() {
        if num.is_finite() {
            // Heuristic matching FlexibleDateParser: > 1e12 is milliseconds.
            let secs = if num.abs() >= 1e12 { num / 1000.0 } else { num };
            return datetime_from_unix_f64(secs);
        }
    }
    None
}

/// Uppercase UUID serializer matching macOS Foundation `UUID.uuidString`.
pub mod serde_upper_uuid {
    use super::*;

    pub fn serialize<S: Serializer>(uuid: &Uuid, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(uuid.hyphenated().encode_upper(&mut Uuid::encode_buffer()))
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(deserializer: D) -> Result<Uuid, D::Error> {
        let s = String::deserialize(deserializer)?;
        Uuid::parse_str(&s).map_err(serde::de::Error::custom)
    }
}

/// The kinds of AI agent Cupo can read usage for.
/// Raw string values match macOS `ProviderKind.rawValue` 1:1.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub enum ProviderKind {
    #[serde(rename = "claudeCode")]
    ClaudeCode,
    #[serde(rename = "codex")]
    Codex,
    #[serde(rename = "antigravity")]
    Antigravity,
    #[serde(rename = "geminiApp")]
    GeminiApp,
    #[serde(rename = "geminiCLI")]
    GeminiCli,
    #[serde(rename = "grokBuild")]
    GrokBuild,
    #[serde(rename = "grokBot")]
    GrokBot,
    #[serde(rename = "openCode")]
    OpenCode,
    #[serde(rename = "gitHubCopilot")]
    GitHubCopilot,
    #[serde(rename = "museCode")]
    MuseCode,
    #[serde(rename = "openRouter")]
    OpenRouter,
    #[serde(rename = "deepSeek")]
    DeepSeek,
    #[serde(rename = "moonshot")]
    Moonshot,
    #[serde(rename = "siliconFlow")]
    SiliconFlow,
    #[serde(rename = "synthetic")]
    Synthetic,
    #[serde(rename = "deepInfra")]
    DeepInfra,
    #[serde(rename = "stepFun")]
    StepFun,
    #[serde(rename = "resembleAI")]
    ResembleAi,
    #[serde(rename = "vercelAIGateway")]
    VercelAiGateway,
    #[serde(rename = "zai")]
    Zai,
    #[serde(rename = "hyperbolic")]
    Hyperbolic,
    #[serde(rename = "xaiPrepaidBalance")]
    XaiPrepaidBalance,
    #[serde(rename = "novita")]
    Novita,
    #[serde(rename = "anthropicCostReport")]
    AnthropicCostReport,
    #[serde(rename = "cartesia")]
    Cartesia,
    #[serde(rename = "deepgram")]
    Deepgram,
    #[serde(rename = "deeplFree")]
    DeeplFree,
    #[serde(rename = "deeplPro")]
    DeeplPro,
    #[serde(rename = "deepseekAccount")]
    DeepseekAccount,
    #[serde(rename = "elevenLabs")]
    ElevenLabs,
    #[serde(rename = "featherlessCredits")]
    FeatherlessCredits,
    #[serde(rename = "linkup")]
    Linkup,
    #[serde(rename = "mistralSpendLimit")]
    MistralSpendLimit,
    #[serde(rename = "moonshotCN")]
    MoonshotCn,
    #[serde(rename = "moonshotInternational")]
    MoonshotInternational,
    #[serde(rename = "openRouterCredits")]
    OpenRouterCredits,
    #[serde(rename = "openRouterKey")]
    OpenRouterKey,
    #[serde(rename = "poe")]
    Poe,
    #[serde(rename = "requesty")]
    Requesty,
    #[serde(rename = "revAI")]
    RevAi,
    #[serde(rename = "siliconFlowAccount")]
    SiliconFlowAccount,
    #[serde(rename = "tavily")]
    Tavily,
    #[serde(rename = "venice")]
    Venice,
    #[serde(rename = "zhipuBigModel")]
    ZhipuBigModel,
    #[serde(rename = "manual", alias = "custom")]
    Manual,
}

impl ProviderKind {
    /// All provider kinds in macOS `ProviderKind.allCases` order.
    pub const ALL: &'static [ProviderKind] = &[
        Self::ClaudeCode,
        Self::Codex,
        Self::Antigravity,
        Self::GeminiApp,
        Self::GeminiCli,
        Self::GrokBuild,
        Self::GrokBot,
        Self::OpenCode,
        Self::GitHubCopilot,
        Self::MuseCode,
        Self::OpenRouter,
        Self::DeepSeek,
        Self::Moonshot,
        Self::SiliconFlow,
        Self::Synthetic,
        Self::DeepInfra,
        Self::StepFun,
        Self::ResembleAi,
        Self::VercelAiGateway,
        Self::Zai,
        Self::Hyperbolic,
        Self::XaiPrepaidBalance,
        Self::Novita,
        Self::AnthropicCostReport,
        Self::Cartesia,
        Self::Deepgram,
        Self::DeeplFree,
        Self::DeeplPro,
        Self::DeepseekAccount,
        Self::ElevenLabs,
        Self::FeatherlessCredits,
        Self::Linkup,
        Self::MistralSpendLimit,
        Self::MoonshotCn,
        Self::MoonshotInternational,
        Self::OpenRouterCredits,
        Self::OpenRouterKey,
        Self::Poe,
        Self::Requesty,
        Self::RevAi,
        Self::SiliconFlowAccount,
        Self::Tavily,
        Self::Venice,
        Self::ZhipuBigModel,
        Self::Manual,
    ];

    /// Exact raw wire string matching macOS `ProviderKind.rawValue`.
    pub const fn raw_value(self) -> &'static str {
        match self {
            Self::ClaudeCode => "claudeCode",
            Self::Codex => "codex",
            Self::Antigravity => "antigravity",
            Self::GeminiApp => "geminiApp",
            Self::GeminiCli => "geminiCLI",
            Self::GrokBuild => "grokBuild",
            Self::GrokBot => "grokBot",
            Self::OpenCode => "openCode",
            Self::GitHubCopilot => "gitHubCopilot",
            Self::MuseCode => "museCode",
            Self::OpenRouter => "openRouter",
            Self::DeepSeek => "deepSeek",
            Self::Moonshot => "moonshot",
            Self::SiliconFlow => "siliconFlow",
            Self::Synthetic => "synthetic",
            Self::DeepInfra => "deepInfra",
            Self::StepFun => "stepFun",
            Self::ResembleAi => "resembleAI",
            Self::VercelAiGateway => "vercelAIGateway",
            Self::Zai => "zai",
            Self::Hyperbolic => "hyperbolic",
            Self::XaiPrepaidBalance => "xaiPrepaidBalance",
            Self::Novita => "novita",
            Self::AnthropicCostReport => "anthropicCostReport",
            Self::Cartesia => "cartesia",
            Self::Deepgram => "deepgram",
            Self::DeeplFree => "deeplFree",
            Self::DeeplPro => "deeplPro",
            Self::DeepseekAccount => "deepseekAccount",
            Self::ElevenLabs => "elevenLabs",
            Self::FeatherlessCredits => "featherlessCredits",
            Self::Linkup => "linkup",
            Self::MistralSpendLimit => "mistralSpendLimit",
            Self::MoonshotCn => "moonshotCN",
            Self::MoonshotInternational => "moonshotInternational",
            Self::OpenRouterCredits => "openRouterCredits",
            Self::OpenRouterKey => "openRouterKey",
            Self::Poe => "poe",
            Self::Requesty => "requesty",
            Self::RevAi => "revAI",
            Self::SiliconFlowAccount => "siliconFlowAccount",
            Self::Tavily => "tavily",
            Self::Venice => "venice",
            Self::ZhipuBigModel => "zhipuBigModel",
            Self::Manual => "manual",
        }
    }
}

impl fmt::Display for ProviderKind {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.raw_value())
    }
}

impl FromStr for ProviderKind {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        if s == "custom" {
            return Ok(Self::Manual);
        }
        Self::ALL
            .iter()
            .copied()
            .find(|k| k.raw_value() == s)
            .ok_or_else(|| format!("unknown provider kind: {s}"))
    }
}

/// The semantic type of a usage window. Drives labels, icons, and sort order.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WindowKind {
    FiveHour,
    Daily,
    Weekly,
    Monthly,
    Custom,
}

impl WindowKind {
    pub const fn sort_rank(self) -> u8 {
        match self {
            Self::FiveHour => 0,
            Self::Daily => 1,
            Self::Weekly => 2,
            Self::Monthly => 3,
            Self::Custom => 4,
        }
    }

    pub const fn nominal_duration_secs(self) -> Option<f64> {
        match self {
            Self::FiveHour => Some(5.0 * 3600.0),
            Self::Daily => Some(24.0 * 3600.0),
            Self::Weekly => Some(7.0 * 24.0 * 3600.0),
            Self::Monthly => Some(30.0 * 24.0 * 3600.0),
            Self::Custom => None,
        }
    }

    pub const fn raw_value(self) -> &'static str {
        match self {
            Self::FiveHour => "fiveHour",
            Self::Daily => "daily",
            Self::Weekly => "weekly",
            Self::Monthly => "monthly",
            Self::Custom => "custom",
        }
    }
}

/// What is known about a window's usage right now.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ReadingState {
    #[default]
    Current,
    Missing,
    Outdated,
}

impl ReadingState {
    pub const fn raw_value(self) -> &'static str {
        match self {
            Self::Current => "current",
            Self::Missing => "missing",
            Self::Outdated => "outdated",
        }
    }
}

/// Token counts of one request, or of many added together.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TokenTally {
    #[serde(default)]
    pub input: u64,
    #[serde(default)]
    pub output: u64,
    #[serde(default)]
    pub cache_read: u64,
    #[serde(default)]
    pub cache_write: u64,
}

/// Alias matching cross-platform terminology.
pub type TokenBreakdown = TokenTally;

impl TokenTally {
    pub const ZERO: Self = Self {
        input: 0,
        output: 0,
        cache_read: 0,
        cache_write: 0,
    };

    pub const fn new(input: u64, output: u64, cache_read: u64, cache_write: u64) -> Self {
        Self {
            input,
            output,
            cache_read,
            cache_write,
        }
    }

    /// Every token the requests processed.
    pub const fn total(self) -> u64 {
        self.input
            .saturating_add(self.output)
            .saturating_add(self.cache_read)
            .saturating_add(self.cache_write)
    }

    /// Newly processed tokens: fresh input + output + cache writes (excludes cache reads).
    pub const fn fresh(self) -> u64 {
        self.input
            .saturating_add(self.output)
            .saturating_add(self.cache_write)
    }

    pub const fn saturating_add(self, rhs: Self) -> Self {
        Self {
            input: self.input.saturating_add(rhs.input),
            output: self.output.saturating_add(rhs.output),
            cache_read: self.cache_read.saturating_add(rhs.cache_read),
            cache_write: self.cache_write.saturating_add(rhs.cache_write),
        }
    }

    pub const fn component_max(self, rhs: Self) -> Self {
        Self {
            input: if self.input > rhs.input {
                self.input
            } else {
                rhs.input
            },
            output: if self.output > rhs.output {
                self.output
            } else {
                rhs.output
            },
            cache_read: if self.cache_read > rhs.cache_read {
                self.cache_read
            } else {
                rhs.cache_read
            },
            cache_write: if self.cache_write > rhs.cache_write {
                self.cache_write
            } else {
                rhs.cache_write
            },
        }
    }

    pub const fn saturating_sub(self, rhs: Self) -> Self {
        Self {
            input: self.input.saturating_sub(rhs.input),
            output: self.output.saturating_sub(rhs.output),
            cache_read: self.cache_read.saturating_sub(rhs.cache_read),
            cache_write: self.cache_write.saturating_sub(rhs.cache_write),
        }
    }
}

/// The token counts one log line reports.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TokenSample {
    pub timestamp: DateTime<Utc>,
    pub tally: TokenTally,
    pub id: Option<String>,
}

/// One rate-limit window of one agent account: how much of it is used and when it resets.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct QuotaWindow {
    pub id: String,
    pub kind: WindowKind,
    pub title: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub group: Option<String>,
    pub used_fraction: f64,
    #[serde(with = "serde_opt_flex_date", skip_serializing_if = "Option::is_none")]
    pub resets_at: Option<DateTime<Utc>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub duration: Option<f64>,
    pub is_disabled: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tokens_used: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub token_breakdown: Option<TokenTally>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub estimated_tokens_left: Option<u64>,
    pub tokens_left_is_exact: bool,
    pub reading: ReadingState,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawQuotaWindow {
    id: String,
    kind: WindowKind,
    title: String,
    #[serde(default)]
    group: Option<String>,
    used_fraction: f64,
    #[serde(default, with = "serde_opt_flex_date")]
    resets_at: Option<DateTime<Utc>>,
    #[serde(default)]
    duration: Option<f64>,
    #[serde(default)]
    is_disabled: bool,
    #[serde(default)]
    tokens_used: Option<u64>,
    #[serde(default)]
    token_breakdown: Option<TokenTally>,
    #[serde(default)]
    estimated_tokens_left: Option<u64>,
    #[serde(default)]
    tokens_left_is_exact: bool,
    #[serde(default)]
    reading: Option<String>,
    #[serde(default)]
    note: Option<String>,
}

impl<'de> Deserialize<'de> for QuotaWindow {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let raw = RawQuotaWindow::deserialize(deserializer)?;
        let reading = match raw.reading.as_deref() {
            Some("missing") => ReadingState::Missing,
            Some("outdated") => ReadingState::Outdated,
            _ => ReadingState::Current,
        };
        let used_fraction = if reading == ReadingState::Current {
            Self::clamp(raw.used_fraction)
        } else {
            0.0
        };
        Ok(Self {
            id: raw.id,
            kind: raw.kind,
            title: raw.title,
            group: raw.group,
            used_fraction,
            resets_at: raw.resets_at,
            duration: raw.duration,
            is_disabled: raw.is_disabled,
            tokens_used: raw.tokens_used,
            token_breakdown: raw.token_breakdown,
            estimated_tokens_left: raw.estimated_tokens_left,
            tokens_left_is_exact: raw.tokens_left_is_exact,
            reading,
            note: raw.note,
        })
    }
}

impl QuotaWindow {
    pub const RESET_SINCE_READING_NOTE: &'static str = "Reset since the last reading";

    pub fn new(
        id: impl Into<String>,
        kind: WindowKind,
        title: impl Into<String>,
        used_fraction: f64,
    ) -> Self {
        Self {
            id: id.into(),
            kind,
            title: title.into(),
            group: None,
            used_fraction: Self::clamp(used_fraction),
            resets_at: None,
            duration: None,
            is_disabled: false,
            tokens_used: None,
            token_breakdown: None,
            estimated_tokens_left: None,
            tokens_left_is_exact: false,
            reading: ReadingState::Current,
            note: None,
        }
    }

    pub fn with_reading(mut self, reading: ReadingState) -> Self {
        self.reading = reading;
        if reading != ReadingState::Current {
            self.used_fraction = 0.0;
        }
        self
    }

    /// Clamps any number (including NaN and infinities) into `0.0..=1.0`.
    pub fn clamp(value: f64) -> f64 {
        if !value.is_finite() {
            return 0.0;
        }
        value.clamp(0.0, 1.0)
    }

    pub fn has_current_reading(&self) -> bool {
        self.reading == ReadingState::Current
    }

    pub fn remaining_fraction(&self) -> f64 {
        1.0 - self.used_fraction
    }

    pub fn starts_at(&self) -> Option<DateTime<Utc>> {
        let resets_at = self.resets_at?;
        let duration = self.duration?;
        if !duration.is_finite() {
            return None;
        }
        let millis = (duration * 1000.0).round() as i64;
        Some(resets_at - chrono::Duration::milliseconds(millis))
    }

    pub fn has_reset(&self, now: DateTime<Utc>) -> bool {
        self.resets_at.is_some_and(|r| r <= now)
    }

    /// Projects the window at `now`, matching macOS `QuotaWindow.projected(at:)`.
    pub fn projected(&self, now: DateTime<Utc>) -> Self {
        if !self.has_reset(now) {
            return self.clone();
        }
        let mut copy = self.clone();
        copy.used_fraction = 0.0;

        if let (Some(duration), Some(old_reset)) = (copy.duration, copy.resets_at) {
            if duration > 0.0
                && duration.is_finite()
                && matches!(copy.kind, WindowKind::Daily | WindowKind::Weekly)
            {
                let elapsed = (now - old_reset).num_milliseconds() as f64 / 1000.0;
                let step = ((elapsed / duration).floor() + 1.0) * duration;
                if elapsed.is_finite() && step.is_finite() {
                    let step_ms = (step * 1000.0).round() as i64;
                    copy.resets_at = Some(old_reset + chrono::Duration::milliseconds(step_ms));
                } else {
                    copy.resets_at = None;
                }
            } else {
                copy.resets_at = None;
            }
        } else {
            copy.resets_at = None;
        }

        copy.tokens_used = None;
        copy.token_breakdown = None;
        copy.estimated_tokens_left = None;
        copy.tokens_left_is_exact = false;
        if self.reading == ReadingState::Current {
            copy.reading = ReadingState::Outdated;
            copy.note = Some(Self::RESET_SINCE_READING_NOTE.to_string());
        }
        copy
    }
}

/// A labelled extra fact shown in an agent's detail view.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct UsageFact {
    pub label: String,
    pub value: String,
}

impl UsageFact {
    pub fn new(label: impl Into<String>, value: impl Into<String>) -> Self {
        Self {
            label: label.into(),
            value: value.into(),
        }
    }
}

/// A hand-maintained window of a `manual` or `geminiApp` agent.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ManualWindow {
    #[serde(with = "serde_upper_uuid")]
    pub id: Uuid,
    pub title: String,
    pub kind: WindowKind,
    pub period_seconds: f64,
    #[serde(with = "serde_flex_date")]
    pub anchor: DateTime<Utc>,
    pub used_percent: f64,
    #[serde(with = "serde_flex_date")]
    pub used_updated_at: DateTime<Utc>,
    pub follows_calendar_month: bool,
    pub schedule_is_placeholder: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawManualWindow {
    #[serde(with = "serde_upper_uuid")]
    id: Uuid,
    title: String,
    kind: WindowKind,
    period_seconds: f64,
    #[serde(with = "serde_flex_date")]
    anchor: DateTime<Utc>,
    #[serde(default)]
    used_percent: Option<f64>,
    #[serde(default, with = "serde_opt_flex_date")]
    used_updated_at: Option<DateTime<Utc>>,
    #[serde(default)]
    follows_calendar_month: bool,
    #[serde(default)]
    schedule_is_placeholder: bool,
}

impl<'de> Deserialize<'de> for ManualWindow {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let raw = RawManualWindow::deserialize(deserializer)?;
        Ok(Self {
            id: raw.id,
            title: raw.title,
            kind: raw.kind,
            period_seconds: Self::normalized_period(raw.period_seconds),
            anchor: raw.anchor,
            used_percent: Self::normalized_percent(raw.used_percent.unwrap_or(0.0)),
            used_updated_at: raw.used_updated_at.unwrap_or(raw.anchor),
            follows_calendar_month: raw.follows_calendar_month,
            schedule_is_placeholder: raw.schedule_is_placeholder,
        })
    }
}

impl ManualWindow {
    pub const MAXIMUM_SCHEDULE_DISTANCE: f64 = 1e15;

    /// Sentinel timestamp for a window whose usage has never been entered (`0001-01-01T00:00:00Z`).
    pub fn never_entered() -> DateTime<Utc> {
        Utc.with_ymd_and_hms(1, 1, 1, 0, 0, 0)
            .single()
            .expect("0001-01-01T00:00:00Z is valid")
    }

    pub fn normalized_period(seconds: f64) -> f64 {
        if !seconds.is_finite() {
            return 60.0;
        }
        seconds.clamp(60.0, Self::MAXIMUM_SCHEDULE_DISTANCE)
    }

    pub fn normalized_percent(percent: f64) -> f64 {
        if !percent.is_finite() {
            return 0.0;
        }
        percent.clamp(0.0, 100.0)
    }

    pub fn has_entered_usage(&self) -> bool {
        self.used_updated_at > Self::never_entered()
    }

    pub fn known_next_reset(&self, now: DateTime<Utc>) -> Option<DateTime<Utc>> {
        if self.schedule_is_placeholder {
            return None;
        }
        let elapsed = (now - self.anchor).num_milliseconds() as f64 / 1000.0;
        if !elapsed.is_finite() || elapsed.abs() > Self::MAXIMUM_SCHEDULE_DISTANCE {
            return None;
        }
        let period = Self::normalized_period(self.period_seconds);
        let steps = (elapsed / period).floor() + 1.0;
        if !(steps * period).is_finite() {
            return None;
        }
        Some(self.next_reset(now))
    }

    pub fn next_reset(&self, now: DateTime<Utc>) -> DateTime<Utc> {
        if let Some((_, next)) = self.calendar_month_bounds(now) {
            return next;
        }
        let period = Self::normalized_period(self.period_seconds);
        let elapsed = (now - self.anchor).num_milliseconds() as f64 / 1000.0;
        if !elapsed.is_finite() || elapsed.abs() > Self::MAXIMUM_SCHEDULE_DISTANCE {
            return now + chrono::Duration::milliseconds((period * 1000.0).round() as i64);
        }
        let k = (elapsed / period).floor() + 1.0;
        let offset = k * period;
        if !offset.is_finite() {
            return now + chrono::Duration::milliseconds((period * 1000.0).round() as i64);
        }
        self.anchor + chrono::Duration::milliseconds((offset * 1000.0).round() as i64)
    }

    pub fn period_start(&self, now: DateTime<Utc>) -> DateTime<Utc> {
        if let Some((start, _)) = self.calendar_month_bounds(now) {
            return start;
        }
        let period_ms = (Self::normalized_period(self.period_seconds) * 1000.0).round() as i64;
        self.next_reset(now) - chrono::Duration::milliseconds(period_ms)
    }

    pub fn period_length(&self, now: DateTime<Utc>) -> f64 {
        if let Some((start, next)) = self.calendar_month_bounds(now) {
            return (next - start).num_milliseconds() as f64 / 1000.0;
        }
        Self::normalized_period(self.period_seconds)
    }

    /// Exact Gregorian UTC monthly bounds matching macOS `ManualWindow.calendarMonthBounds(at:)`.
    fn calendar_month_bounds(&self, now: DateTime<Utc>) -> Option<(DateTime<Utc>, DateTime<Utc>)> {
        if !self.follows_calendar_month {
            return None;
        }
        let diff_secs = (now - self.anchor).num_seconds().abs();
        if diff_secs >= 400 * 366 * 86_400 {
            return None;
        }
        let estimate = (now.year() - self.anchor.year()) * 12
            + (now.month() as i32 - self.anchor.month() as i32);
        for k in (estimate - 1)..=(estimate + 2) {
            let next = add_utc_months(self.anchor, k)?;
            let start = add_utc_months(self.anchor, k - 1)?;
            if next > now && start <= now {
                return Some((start, next));
            }
        }
        None
    }

    pub fn reading(&self, now: DateTime<Utc>) -> ReadingState {
        if !self.has_entered_usage() {
            return ReadingState::Missing;
        }
        if self.used_updated_at >= self.period_start(now) {
            ReadingState::Current
        } else {
            ReadingState::Outdated
        }
    }

    pub fn current_used_percent(&self, now: DateTime<Utc>) -> f64 {
        if !self.has_entered_usage() || self.used_updated_at < self.period_start(now) {
            return 0.0;
        }
        Self::normalized_percent(self.used_percent)
    }
}

/// Add `delta_months` to a UTC timestamp, clamping the day to the target month's last day
/// (so Jan 31 + 1 month = Feb 28/29, Jan 31 + 2 months = Mar 31).
pub fn add_utc_months(dt: DateTime<Utc>, delta_months: i32) -> Option<DateTime<Utc>> {
    let total_months = dt.year() * 12 + (dt.month() as i32 - 1) + delta_months;
    let target_year = total_months.div_euclid(12);
    let target_month = (total_months.rem_euclid(12) + 1) as u32;
    let max_day = days_in_month(target_year, target_month)?;
    let day = dt.day().min(max_day);
    let date = NaiveDate::from_ymd_opt(target_year, target_month, day)?;
    let time = date.and_hms_nano_opt(dt.hour(), dt.minute(), dt.second(), dt.nanosecond())?;
    Some(DateTime::<Utc>::from_naive_utc_and_offset(time, Utc))
}

/// Number of days in a Gregorian `(year, month)` (`month` in `1..=12`).
pub fn days_in_month(year: i32, month: u32) -> Option<u32> {
    let (next_year, next_month) = if month == 12 {
        (year.checked_add(1)?, 1)
    } else {
        (year, month + 1)
    };
    let first_of_month = NaiveDate::from_ymd_opt(year, month, 1)?;
    let first_of_next = NaiveDate::from_ymd_opt(next_year, next_month, 1)?;
    u32::try_from((first_of_next - first_of_month).num_days()).ok()
}

/// An agent the user tracks.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentAccount {
    #[serde(with = "serde_upper_uuid")]
    pub id: Uuid,
    pub name: String,
    pub provider: ProviderKind,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub symbol_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tint_hex: Option<String>,
    pub is_enabled: bool,
    pub notes: String,
    pub settings: BTreeMap<String, String>,
    pub manual_windows: Vec<ManualWindow>,
    #[serde(with = "serde_flex_date")]
    pub created_at: DateTime<Utc>,
    pub sort_index: i32,
}

/// Alias matching cross-platform terminology.
pub type Account = AgentAccount;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawAgentAccount {
    #[serde(with = "serde_upper_uuid")]
    id: Uuid,
    name: String,
    provider: ProviderKind,
    #[serde(default)]
    symbol_name: Option<String>,
    #[serde(default)]
    tint_hex: Option<String>,
    #[serde(default = "default_true")]
    is_enabled: bool,
    #[serde(default)]
    notes: String,
    #[serde(default)]
    settings: BTreeMap<String, String>,
    #[serde(default)]
    manual_windows: Vec<serde_json::Value>,
    #[serde(default, with = "serde_opt_flex_date")]
    created_at: Option<DateTime<Utc>>,
    #[serde(default)]
    sort_index: i32,
}

fn default_true() -> bool {
    true
}

impl<'de> Deserialize<'de> for AgentAccount {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let raw = RawAgentAccount::deserialize(deserializer)?;
        // Tolerant per-window decoding matching macOS LossyEntry<ManualWindow>.
        let manual_windows = raw
            .manual_windows
            .into_iter()
            .filter_map(|v| serde_json::from_value::<ManualWindow>(v).ok())
            .collect();
        Ok(Self {
            id: raw.id,
            name: raw.name,
            provider: raw.provider,
            symbol_name: raw.symbol_name,
            tint_hex: raw.tint_hex,
            is_enabled: raw.is_enabled,
            notes: raw.notes,
            settings: raw.settings,
            manual_windows,
            created_at: raw
                .created_at
                .unwrap_or_else(|| DateTime::from_timestamp(0, 0).expect("epoch valid")),
            sort_index: raw.sort_index,
        })
    }
}

impl AgentAccount {
    pub fn new(name: impl Into<String>, provider: ProviderKind) -> Self {
        let now = Utc::now();
        let created_at = DateTime::from_timestamp(now.timestamp(), 0).unwrap_or(now);
        Self {
            id: Uuid::new_v4(),
            name: name.into(),
            provider,
            symbol_name: None,
            tint_hex: None,
            is_enabled: true,
            notes: String::new(),
            settings: BTreeMap::new(),
            manual_windows: Vec::new(),
            created_at,
            sort_index: 0,
        }
    }

    /// Trimmed, non-empty setting override for `key`, or `None` when default applies.
    pub fn setting(&self, key: &str) -> Option<&str> {
        let raw = self.settings.get(key)?;
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            None
        } else {
            Some(trimmed)
        }
    }
}

/// Where a reading came from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SnapshotSource {
    #[serde(rename = "liveAPI")]
    LiveApi,
    #[serde(rename = "cliBridge")]
    CliBridge,
    LocalCache,
    Manual,
    Demo,
}

impl SnapshotSource {
    pub const fn raw_value(self) -> &'static str {
        match self {
            Self::LiveApi => "liveAPI",
            Self::CliBridge => "cliBridge",
            Self::LocalCache => "localCache",
            Self::Manual => "manual",
            Self::Demo => "demo",
        }
    }
}

/// What a provider returns for one account when a fetch succeeds.
#[derive(Debug, Clone, PartialEq)]
pub struct ProviderReading {
    pub windows: Vec<QuotaWindow>,
    pub plan_name: Option<String>,
    pub account_label: Option<String>,
    pub facts: Vec<UsageFact>,
    pub source: SnapshotSource,
    pub data_as_of: Option<DateTime<Utc>>,
}

impl ProviderReading {
    pub fn new(windows: Vec<QuotaWindow>, source: SnapshotSource) -> Self {
        Self {
            windows,
            plan_name: None,
            account_label: None,
            facts: Vec::new(),
            source,
            data_as_of: None,
        }
    }
}

/// Why a provider could not produce a reading. Every message is redacted before display.
#[derive(Debug, Clone, PartialEq, Error)]
pub enum ProviderError {
    #[error("{0}")]
    NotInstalled(String),
    #[error("{0}")]
    NeedsAuthentication(String),
    #[error("{0}")]
    Unavailable(String),
    #[error("rate limited")]
    RateLimited { retry_after: Option<f64> },
    #[error("{0}")]
    Network(String),
    #[error("{0}")]
    InvalidResponse(String),
}

impl ProviderError {
    /// Sanitized `Retry-After` seconds (`0..=604800`, finite), matching macOS `HTTPResponse.sanitizedRetryAfter`.
    pub fn sanitized_retry_after(seconds: Option<f64>) -> Option<f64> {
        let s = seconds?;
        if !s.is_finite() || !(0.0..=604_800.0).contains(&s) {
            return None;
        }
        Some(s)
    }

    /// User-presentable redacted sentence.
    pub fn message(&self) -> String {
        match self {
            Self::NotInstalled(m)
            | Self::NeedsAuthentication(m)
            | Self::Unavailable(m)
            | Self::Network(m)
            | Self::InvalidResponse(m) => SecretRedactor::redact(m),
            Self::RateLimited { retry_after } => {
                if let Some(secs) = Self::sanitized_retry_after(*retry_after).filter(|&s| s >= 1.0)
                {
                    let count = secs.round() as i64;
                    SecretRedactor::redact(&format!(
                        "The provider asked Cupo to wait {count} seconds before retrying."
                    ))
                } else {
                    SecretRedactor::redact(
                        "The provider asked Cupo to slow down. It will retry shortly.",
                    )
                }
            }
        }
    }

    pub fn is_transient(&self) -> bool {
        matches!(self, Self::Network(_) | Self::RateLimited { .. })
    }

    pub const fn case_name(&self) -> &'static str {
        match self {
            Self::NotInstalled(_) => "notInstalled",
            Self::NeedsAuthentication(_) => "needsAuthentication",
            Self::Unavailable(_) => "unavailable",
            Self::RateLimited { .. } => "rateLimited",
            Self::Network(_) => "network",
            Self::InvalidResponse(_) => "invalidResponse",
        }
    }
}

/// Outcome of the most recent refresh attempt for an account.
/// Encoded/decoded cleanly in JSON (accepts both Rust externally-tagged and Swift Codable `{"_0": ...}`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SnapshotStatus {
    Ok,
    NeedsAuthentication(String),
    Unavailable(String),
    Failed(String),
}

impl SnapshotStatus {
    pub fn is_ok(&self) -> bool {
        matches!(self, Self::Ok)
    }

    pub fn message(&self) -> Option<&str> {
        match self {
            Self::Ok => None,
            Self::NeedsAuthentication(m) | Self::Unavailable(m) | Self::Failed(m) => Some(m),
        }
    }

    pub fn from_error(err: &ProviderError) -> Self {
        match err {
            ProviderError::NeedsAuthentication(_) => Self::NeedsAuthentication(err.message()),
            ProviderError::NotInstalled(_) | ProviderError::Unavailable(_) => {
                Self::Unavailable(err.message())
            }
            ProviderError::RateLimited { .. }
            | ProviderError::Network(_)
            | ProviderError::InvalidResponse(_) => Self::Failed(err.message()),
        }
    }
}

impl Serialize for SnapshotStatus {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        use serde::ser::SerializeMap;
        let mut map = serializer.serialize_map(Some(1))?;
        match self {
            Self::Ok => map.serialize_entry("ok", &serde_json::json!({}))?,
            Self::NeedsAuthentication(m) => {
                map.serialize_entry("needsAuthentication", &serde_json::json!({ "_0": m }))?
            }
            Self::Unavailable(m) => {
                map.serialize_entry("unavailable", &serde_json::json!({ "_0": m }))?
            }
            Self::Failed(m) => map.serialize_entry("failed", &serde_json::json!({ "_0": m }))?,
        }
        map.end()
    }
}

impl<'de> Deserialize<'de> for SnapshotStatus {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let value = serde_json::Value::deserialize(deserializer)?;
        if let Some(s) = value.as_str() {
            if s == "ok" {
                return Ok(Self::Ok);
            }
        }
        let obj = value
            .as_object()
            .ok_or_else(|| serde::de::Error::custom("expected SnapshotStatus object"))?;
        if obj.contains_key("ok") {
            return Ok(Self::Ok);
        }
        let extract = |v: &serde_json::Value| -> Option<String> {
            v.as_str().map(str::to_string).or_else(|| {
                v.get("_0")
                    .and_then(|inner| inner.as_str())
                    .map(str::to_string)
            })
        };
        if let Some(v) = obj.get("needsAuthentication").and_then(extract) {
            return Ok(Self::NeedsAuthentication(v));
        }
        if let Some(v) = obj.get("unavailable").and_then(extract) {
            return Ok(Self::Unavailable(v));
        }
        if let Some(v) = obj.get("failed").and_then(extract) {
            return Ok(Self::Failed(v));
        }
        Err(serde::de::Error::custom(
            "unrecognized SnapshotStatus variant",
        ))
    }
}

/// Everything Cupo knows about one account's usage at a point in time.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UsageSnapshot {
    #[serde(rename = "accountID", with = "serde_upper_uuid")]
    pub account_id: Uuid,
    #[serde(with = "serde_flex_date")]
    pub fetched_at: DateTime<Utc>,
    #[serde(
        default,
        with = "serde_opt_flex_date",
        skip_serializing_if = "Option::is_none"
    )]
    pub last_success_at: Option<DateTime<Utc>>,
    #[serde(
        default,
        with = "serde_opt_flex_date",
        skip_serializing_if = "Option::is_none"
    )]
    pub data_as_of: Option<DateTime<Utc>>,
    pub status: SnapshotStatus,
    pub source: SnapshotSource,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub plan_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub account_label: Option<String>,
    #[serde(default)]
    pub windows: Vec<QuotaWindow>,
    #[serde(default)]
    pub facts: Vec<UsageFact>,
}

impl UsageSnapshot {
    pub fn effective_data_date(&self) -> Option<DateTime<Utc>> {
        self.data_as_of.or(self.last_success_at)
    }
}

/// One sample of a window's usage, recorded after a successful refresh. Feeds charts and forecasts.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryPoint {
    #[serde(rename = "windowID")]
    pub window_id: String,
    #[serde(with = "serde_flex_date")]
    pub timestamp: DateTime<Utc>,
    pub used_fraction: f64,
    #[serde(
        default,
        with = "serde_opt_flex_date",
        skip_serializing_if = "Option::is_none"
    )]
    pub resets_at: Option<DateTime<Utc>>,
}

/// Alias matching cross-platform terminology.
pub type UsageSample = HistoryPoint;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawHistoryPoint {
    #[serde(rename = "windowID")]
    window_id: String,
    #[serde(with = "serde_flex_date")]
    timestamp: DateTime<Utc>,
    used_fraction: f64,
    #[serde(default, with = "serde_opt_flex_date")]
    resets_at: Option<DateTime<Utc>>,
}

impl<'de> Deserialize<'de> for HistoryPoint {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let raw = RawHistoryPoint::deserialize(deserializer)?;
        Ok(Self {
            window_id: raw.window_id,
            timestamp: raw.timestamp,
            used_fraction: QuotaWindow::clamp(raw.used_fraction),
            resets_at: raw.resets_at,
        })
    }
}

impl HistoryPoint {
    pub fn new(
        window_id: impl Into<String>,
        timestamp: DateTime<Utc>,
        used_fraction: f64,
        resets_at: Option<DateTime<Utc>>,
    ) -> Self {
        Self {
            window_id: window_id.into(),
            timestamp,
            used_fraction: QuotaWindow::clamp(used_fraction),
            resets_at,
        }
    }
}

/// Result of a provider's cheap, offline detection check.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DetectionResult {
    pub is_detected: bool,
    pub summary: String,
}

impl DetectionResult {
    pub fn found(summary: impl Into<String>) -> Self {
        Self {
            is_detected: true,
            summary: summary.into(),
        }
    }

    pub fn not_found(summary: impl Into<String>) -> Self {
        Self {
            is_detected: false,
            summary: summary.into(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn quota_window_clamps_and_projects_daily_rollover() {
        let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
        let past_reset = Utc.with_ymd_and_hms(2026, 10, 12, 12, 0, 0).unwrap();
        let mut w = QuotaWindow::new("daily", WindowKind::Daily, "Daily", 1.5);
        assert_eq!(w.used_fraction, 1.0);
        w.resets_at = Some(past_reset);
        w.duration = Some(86_400.0);

        let projected = w.projected(now);
        assert_eq!(projected.used_fraction, 0.0);
        assert_eq!(projected.reading, ReadingState::Outdated);
        assert_eq!(
            projected.resets_at,
            Some(Utc.with_ymd_and_hms(2026, 10, 13, 12, 0, 0).unwrap())
        );
        assert_eq!(
            projected.note.as_deref(),
            Some(QuotaWindow::RESET_SINCE_READING_NOTE)
        );
    }

    #[test]
    fn manual_window_calendar_month_clamps_short_months_and_recovers() {
        // Anchor on Jan 31 UTC; Feb 2026 has 28 days, Mar 2026 has 31 days.
        let anchor = Utc.with_ymd_and_hms(2026, 1, 31, 0, 0, 0).unwrap();
        let mw = ManualWindow {
            id: Uuid::new_v4(),
            title: "Included usage".into(),
            kind: WindowKind::Monthly,
            period_seconds: 30.0 * 86_400.0,
            anchor,
            used_percent: 40.0,
            used_updated_at: Utc.with_ymd_and_hms(2026, 2, 15, 0, 0, 0).unwrap(),
            follows_calendar_month: true,
            schedule_is_placeholder: false,
        };
        let mid_feb = Utc.with_ymd_and_hms(2026, 2, 20, 0, 0, 0).unwrap();
        assert_eq!(
            mw.next_reset(mid_feb),
            Utc.with_ymd_and_hms(2026, 2, 28, 0, 0, 0).unwrap()
        );
        assert_eq!(mw.period_length(mid_feb), 28.0 * 86_400.0);
        assert_eq!(mw.reading(mid_feb), ReadingState::Current);

        let mid_mar = Utc.with_ymd_and_hms(2026, 3, 15, 0, 0, 0).unwrap();
        assert_eq!(
            mw.next_reset(mid_mar),
            Utc.with_ymd_and_hms(2026, 3, 31, 0, 0, 0).unwrap()
        );
        assert_eq!(mw.period_length(mid_mar), 31.0 * 86_400.0);
        assert_eq!(mw.reading(mid_mar), ReadingState::Outdated);
    }

    #[test]
    fn provider_kind_all_round_trip() {
        assert_eq!(ProviderKind::ALL.len(), 45);
        for &kind in ProviderKind::ALL {
            let json = serde_json::to_string(&kind).unwrap();
            let back: ProviderKind = serde_json::from_str(&json).unwrap();
            assert_eq!(kind, back);
            assert_eq!(ProviderKind::from_str(kind.raw_value()).unwrap(), kind);
        }
        // Custom alias accepted.
        assert_eq!(
            ProviderKind::from_str("custom").unwrap(),
            ProviderKind::Manual
        );
    }
}
