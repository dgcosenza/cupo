//! Shared money formatting, `Retry-After` parsing, and flexible JSON helpers.

use chrono::{DateTime, Utc};
use serde_json::Value;

use cupo_core::models::{datetime_from_unix_f64, parse_flex_datetime, ProviderError};

/// Parses a `Retry-After` header value (integer/float seconds or HTTP-date RFC 2822)
/// relative to `now`, clamped/sanitized to `0..=604800`.
pub fn parse_retry_after(raw: &str, now: DateTime<Utc>) -> Option<f64> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Ok(secs) = trimmed.parse::<f64>() {
        return ProviderError::sanitized_retry_after(Some(secs));
    }
    if let Ok(dt) = DateTime::parse_from_rfc2822(trimmed) {
        let delta = (dt.with_timezone(&Utc) - now).num_milliseconds() as f64 / 1000.0;
        let clamped = if delta < 0.0 { 0.0 } else { delta };
        return ProviderError::sanitized_retry_after(Some(clamped));
    }
    None
}

/// Extracts a finite `f64` from either a JSON number or a numeric string (`"110.00"`).
pub fn json_f64(value: &Value) -> Option<f64> {
    match value {
        Value::Number(n) => n.as_f64().filter(|v| v.is_finite()),
        Value::String(s) => s.trim().parse::<f64>().ok().filter(|v| v.is_finite()),
        _ => None,
    }
}

/// Extracts a non-blank string (trimmed check, returns original or trimmed).
pub fn non_blank_str(value: &Value) -> Option<&str> {
    let s = value.as_str()?;
    let trimmed = s.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed)
    }
}

/// Flexible JSON timestamp parser (RFC 3339, Unix seconds, or Unix milliseconds).
pub fn parse_json_date(value: &Value) -> Option<DateTime<Utc>> {
    match value {
        Value::String(s) => parse_flex_datetime(s),
        Value::Number(n) => {
            let num = n.as_f64()?;
            if !num.is_finite() {
                return None;
            }
            let secs = if num.abs() >= 1e12 { num / 1000.0 } else { num };
            datetime_from_unix_f64(secs)
        }
        _ => None,
    }
}

/// Locale-independent currency/money formatting helpers.
pub struct MoneyFormat;

impl MoneyFormat {
    pub fn dollars(amount: f64) -> String {
        Self::money(amount, "USD")
    }

    pub fn amount(value: f64) -> String {
        if !value.is_finite() {
            return "0.00".to_string();
        }
        let rounded = (value * 100.0).round() / 100.0;
        format!("{rounded:.2}")
    }

    pub fn money(amount: f64, currency: &str) -> String {
        if !amount.is_finite() {
            return "0.00".to_string();
        }
        let neg = amount < 0.0;
        let abs_val = amount.abs();
        let formatted = format_grouped_2(abs_val);
        let sign = if neg { "-" } else { "" };
        match currency.trim().to_ascii_uppercase().as_str() {
            "USD" => format!("{sign}${formatted}"),
            "EUR" => format!("{sign}€{formatted}"),
            "CNY" | "JPY" => format!("{sign}¥{formatted}"),
            "GBP" => format!("{sign}£{formatted}"),
            other if !other.is_empty() => format!("{sign}{other} {formatted}"),
            _ => format!("{sign}{formatted}"),
        }
    }
}

pub fn format_grouped_2(abs_val: f64) -> String {
    let fixed = format!("{abs_val:.2}");
    let (int_part, frac_part) = fixed.split_once('.').unwrap_or((&fixed, "00"));
    format!("{}.{}", group_commas(int_part), frac_part)
}

pub fn group_commas(digits: &str) -> String {
    let bytes = digits.as_bytes();
    let len = bytes.len();
    if len <= 3 {
        return digits.to_string();
    }
    let mut out = String::with_capacity(len + len / 3);
    for (i, &b) in bytes.iter().enumerate() {
        if i > 0 && (len - i) % 3 == 0 {
            out.push(',');
        }
        out.push(b as char);
    }
    out
}
