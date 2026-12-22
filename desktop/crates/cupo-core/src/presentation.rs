//! Presentation math: Severity, Forecast, ResetInstant, TokenEstimate, TokenFormatter,
//! StandardWindow, WindowRanking, CountdownFormatter, PercentFormatter.

use std::collections::BTreeMap;

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};

use crate::models::{HistoryPoint, QuotaWindow, WindowKind};

/// The four standard usage windows and their canonical identity.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StandardWindow {
    FiveHour,
    Weekly,
    Daily,
    Monthly,
}

impl StandardWindow {
    pub const fn id(self) -> &'static str {
        match self {
            Self::FiveHour => "five_hour",
            Self::Weekly => "weekly",
            Self::Daily => "daily",
            Self::Monthly => "monthly",
        }
    }

    pub const fn kind(self) -> WindowKind {
        match self {
            Self::FiveHour => WindowKind::FiveHour,
            Self::Weekly => WindowKind::Weekly,
            Self::Daily => WindowKind::Daily,
            Self::Monthly => WindowKind::Monthly,
        }
    }

    pub const fn title(self) -> &'static str {
        match self {
            Self::FiveHour => "5-hour window",
            Self::Weekly => "Weekly",
            Self::Daily => "Daily",
            Self::Monthly => "Monthly",
        }
    }

    pub const fn duration(self) -> f64 {
        match self {
            Self::FiveHour => 18_000.0,
            Self::Weekly => 604_800.0,
            Self::Daily => 86_400.0,
            Self::Monthly => 2_592_000.0,
        }
    }
}

/// Shared window notes matching macOS `WindowNotes`.
pub struct WindowNotes;

impl WindowNotes {
    pub const NOT_STARTED: &'static str = "Starts with your next request";
    pub const DISABLED: &'static str = "Not applicable right now";
    pub const NOT_ENTERED: &'static str = "Not entered yet";
    pub const NOT_UPDATED_SINCE_RESET: &'static str = "Not updated since the last reset";
}

/// How alarming a window's usage is, ordered from calm to exhausted.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Severity {
    Normal = 0,
    Elevated = 1,
    Warning = 2,
    Critical = 3,
    Exhausted = 4,
}

impl Severity {
    /// Under 60% normal, under 80% elevated, under 90% warning, under 99.5% critical, else exhausted.
    pub fn from_used_fraction(used_fraction: f64) -> Self {
        let value = QuotaWindow::clamp(used_fraction);
        if value < 0.60 {
            Self::Normal
        } else if value < 0.80 {
            Self::Elevated
        } else if value < 0.90 {
            Self::Warning
        } else if value < 0.995 {
            Self::Critical
        } else {
            Self::Exhausted
        }
    }

    pub fn from_window(window: &QuotaWindow) -> Option<Self> {
        if !WindowRanking::reports_usage(window) {
            return None;
        }
        Some(Self::from_used_fraction(window.used_fraction))
    }

    /// CSS class name used by Waybar and UI badges.
    pub const fn waybar_class(self) -> &'static str {
        match self {
            Self::Normal => "cupo-normal",
            Self::Elevated => "cupo-elevated",
            Self::Warning => "cupo-warning",
            Self::Critical | Self::Exhausted => "cupo-critical",
        }
    }
}

/// Rounds reset instants to the nearest whole minute (half-up / away from zero),
/// so clock times and countdowns always agree.
pub struct ResetInstant;

impl ResetInstant {
    pub fn rounded(date: DateTime<Utc>) -> DateTime<Utc> {
        let secs = date.timestamp() as f64 + f64::from(date.timestamp_subsec_nanos()) / 1e9;
        if !secs.is_finite() {
            return date;
        }
        // `f64::round` is round-half-away-from-zero, matching Swift `.rounded(.toNearestOrAwayFromZero)`.
        let rounded_secs = (secs / 60.0).round() * 60.0;
        DateTime::from_timestamp(rounded_secs as i64, 0).unwrap_or(date)
    }
}

/// Extrapolated tokens left in a window, shown strictly between 5% and 99.5% used.
pub struct TokenEstimate;

impl TokenEstimate {
    pub const MINIMUM_USED_FRACTION: f64 = 0.05;
    pub const MAXIMUM_USED_FRACTION: f64 = 0.995;

    pub fn tokens_left(tokens_used: Option<u64>, used_fraction: f64) -> Option<u64> {
        let used = tokens_used?;
        if used == 0
            || !used_fraction.is_finite()
            || used_fraction < Self::MINIMUM_USED_FRACTION
            || used_fraction >= Self::MAXIMUM_USED_FRACTION
        {
            return None;
        }
        let left = ((used as f64) * (1.0 - used_fraction) / used_fraction).round();
        if !left.is_finite() || left < 0.0 || left > (u64::MAX as f64) {
            return None;
        }
        Some(left as u64)
    }
}

/// Compact token formatting: 3 significant digits + unit letter (`0`, `950`, `1.2k`, `14.2M`, `1.39B`, `2.4T`).
pub struct TokenFormatter;

impl TokenFormatter {
    pub fn format(count: u64) -> String {
        if count < 1000 {
            return count.to_string();
        }
        const UNITS: &[(f64, u32, &str)] =
            &[(1e12, 12, "T"), (1e9, 9, "B"), (1e6, 6, "M"), (1e3, 3, "k")];
        let value = count as f64;
        for (index, &(threshold, exponent, letter)) in UNITS.iter().enumerate() {
            if value >= threshold {
                let text = Self::significant(count, value / threshold, exponent);
                if text == "1000" && index > 0 {
                    return format!("1{}", UNITS[index - 1].2);
                }
                return format!("{text}{letter}");
            }
        }
        count.to_string()
    }

    fn significant(count: u64, scaled: f64, exponent: u32) -> String {
        let decimals: u32 = if scaled >= 100.0 {
            0
        } else if scaled >= 10.0 {
            1
        } else {
            2
        };
        let digits = if decimals == 0 {
            Self::round_half_even_f64(scaled)
        } else {
            Self::round_digits(count, exponent - decimals)
        };
        let unit = 10u64.pow(decimals);
        let whole = digits / unit;
        if decimals == 0 {
            return whole.to_string();
        }
        let mut frac = format!("{:0width$}", digits % unit, width = decimals as usize);
        while frac.ends_with('0') {
            frac.pop();
        }
        if frac.is_empty() {
            whole.to_string()
        } else {
            format!("{whole}.{frac}")
        }
    }

    fn round_half_even_f64(value: f64) -> u64 {
        let floored = value.floor();
        let diff = value - floored;
        let base = floored as u64;
        if diff > 0.5 || (diff == 0.5 && base % 2 == 1) {
            base + 1
        } else {
            base
        }
    }

    fn round_digits(count: u64, dropped_digits: u32) -> u64 {
        let divisor = 10u64.pow(dropped_digits);
        let quotient = count / divisor;
        let remainder = count % divisor;
        let doubled = remainder.saturating_mul(2);
        if doubled > divisor || (doubled == divisor && quotient % 2 == 1) {
            quotient + 1
        } else {
            quotient
        }
    }
}

/// One-line token summary for a window.
pub struct TokenSummary;

impl TokenSummary {
    pub fn line(window: &QuotaWindow) -> Option<String> {
        if window.is_disabled || !window.has_current_reading() {
            return None;
        }
        let used = window.tokens_used.filter(|&u| u > 0)?;
        let used_text = TokenFormatter::format(used);
        match window.estimated_tokens_left {
            None => Some(format!("{used_text} tokens used locally")),
            Some(left) => {
                let left_text = TokenFormatter::format(left);
                if window.tokens_left_is_exact {
                    Some(format!(
                        "{left_text} tokens left · {used_text} used locally"
                    ))
                } else {
                    Some(format!(
                        "≈ {left_text} tokens left · {used_text} used locally"
                    ))
                }
            }
        }
    }
}

/// Percent formatting matching macOS `PercentFormatter`.
pub struct PercentFormatter;

impl PercentFormatter {
    pub fn percent(fraction: f64) -> String {
        let clamped = QuotaWindow::clamp(fraction);
        let whole = (clamped * 100.0).round() as u32;
        format!("{whole}%")
    }
}

/// Countdown wording style.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CountdownStyle {
    Compact,
    Spoken,
}

/// Formats remaining time until a reset instant, matching macOS `CountdownFormatter`.
pub struct CountdownFormatter;

impl CountdownFormatter {
    const LONGEST_SPAN: f64 = 1e12;

    pub fn format(now: DateTime<Utc>, target: DateTime<Utc>, style: CountdownStyle) -> String {
        let remaining = (target - now).num_milliseconds() as f64 / 1000.0;
        let seconds = if !remaining.is_finite() || remaining <= 0.0 {
            0u64
        } else {
            remaining.min(Self::LONGEST_SPAN).ceil() as u64
        };
        match style {
            CountdownStyle::Compact => Self::compact(seconds),
            CountdownStyle::Spoken => Self::spoken(seconds),
        }
    }

    fn compact(seconds: u64) -> String {
        if seconds == 0 {
            return "now".to_string();
        }
        if seconds < 60 {
            return format!("{seconds}s");
        }
        if seconds < 3600 {
            return format!("{}m {:02}s", seconds / 60, seconds % 60);
        }
        if seconds < 86_400 {
            return format!("{}h {:02}m", seconds / 3600, (seconds % 3600) / 60);
        }
        format!("{}d {:02}h", seconds / 86_400, (seconds % 86_400) / 3600)
    }

    fn spoken(seconds: u64) -> String {
        if seconds == 0 {
            return "now".to_string();
        }
        if seconds < 60 {
            return if seconds == 1 {
                "1 second".to_string()
            } else {
                format!("{seconds} seconds")
            };
        }
        if seconds < 3600 {
            let mins = seconds / 60;
            return if mins == 1 {
                "1 minute".to_string()
            } else {
                format!("{mins} minutes")
            };
        }
        if seconds < 86_400 {
            let hours = seconds / 3600;
            let mins = (seconds % 3600) / 60;
            return match (hours, mins) {
                (1, 0) => "1 hour".to_string(),
                (h, 0) => format!("{h} hours"),
                (1, 1) => "1 hour 1 minute".to_string(),
                (1, m) => format!("1 hour {m} minutes"),
                (h, 1) => format!("{h} hours 1 minute"),
                (h, m) => format!("{h} hours {m} minutes"),
            };
        }
        let days = seconds / 86_400;
        let hours = (seconds % 86_400) / 3600;
        match (days, hours) {
            (1, 0) => "1 day".to_string(),
            (d, 0) => format!("{d} days"),
            (1, 1) => "1 day 1 hour".to_string(),
            (1, h) => format!("1 day {h} hours"),
            (d, 1) => format!("{d} days 1 hour"),
            (d, h) => format!("{d} days {h} hours"),
        }
    }
}

/// Windows grouped by label.
#[derive(Debug, Clone, PartialEq)]
pub struct WindowGroup {
    pub id: String,
    pub name: Option<String>,
    pub windows: Vec<QuotaWindow>,
}

/// Window selection and grouping rules matching macOS `WindowRanking`.
pub struct WindowRanking;

impl WindowRanking {
    pub fn reports_usage(window: &QuotaWindow) -> bool {
        !window.is_disabled && window.has_current_reading()
    }

    pub fn most_constrained(windows: &[QuotaWindow]) -> Option<&QuotaWindow> {
        let mut best: Option<&QuotaWindow> = None;
        for window in windows.iter().filter(|w| Self::reports_usage(w)) {
            if let Some(current) = best {
                if !Self::is_more_constrained(window, current) {
                    continue;
                }
            }
            best = Some(window);
        }
        best
    }

    pub fn next_reset(windows: &[QuotaWindow], now: DateTime<Utc>) -> Option<&QuotaWindow> {
        let mut best: Option<&QuotaWindow> = None;
        let mut best_reset: Option<DateTime<Utc>> = None;
        for window in windows
            .iter()
            .filter(|w| Self::reports_usage(w) && w.used_fraction > 0.0)
        {
            let Some(resets_at) = window.resets_at.filter(|&r| r > now) else {
                continue;
            };
            if best_reset.is_some_and(|cur| cur <= resets_at) {
                continue;
            }
            best = Some(window);
            best_reset = Some(resets_at);
        }
        best
    }

    pub fn grouped(windows: &[QuotaWindow]) -> Vec<WindowGroup> {
        let mut order: Vec<Option<String>> = Vec::new();
        let mut members: BTreeMap<Option<String>, Vec<QuotaWindow>> = BTreeMap::new();
        for window in windows {
            let name = window
                .group
                .as_ref()
                .filter(|g| !g.trim().is_empty())
                .cloned();
            if !members.contains_key(&name) {
                order.push(name.clone());
            }
            members.entry(name).or_default().push(window.clone());
        }
        order
            .into_iter()
            .map(|name| {
                let mut list = members.remove(&name).unwrap_or_default();
                // Stable sort by kind rank.
                list.sort_by_key(|w| w.kind.sort_rank());
                let id = match &name {
                    Some(n) => format!("group:{n}"),
                    None => "ungrouped".to_string(),
                };
                WindowGroup {
                    id,
                    name,
                    windows: list,
                }
            })
            .collect()
    }

    fn is_more_constrained(lhs: &QuotaWindow, rhs: &QuotaWindow) -> bool {
        let lhs_used = QuotaWindow::clamp(lhs.used_fraction);
        let rhs_used = QuotaWindow::clamp(rhs.used_fraction);
        if (lhs_used - rhs_used).abs() > f64::EPSILON {
            return lhs_used > rhs_used;
        }
        match (lhs.resets_at, rhs.resets_at) {
            (None, _) => false,
            (Some(_), None) => true,
            (Some(l), Some(r)) => l < r,
        }
    }
}

/// Outlook of a forecast at reset time.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ForecastOutlook {
    NotEnoughData,
    Idle,
    OnTrack,
    Tight,
    WillRunOut,
    Exhausted,
}

/// Pace projection for one window up to its reset, matching macOS `Forecast` exactly.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Forecast {
    pub outlook: ForecastOutlook,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub burn_per_hour: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub projected_used_at_reset: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub runs_out_at: Option<DateTime<Utc>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub elapsed_fraction: Option<f64>,
    pub not_started: bool,
}

impl Forecast {
    const EXHAUSTED_LEVEL: f64 = 0.995;
    const TIGHT_LEVEL: f64 = 0.85;
    /// Two samples closer together than 10 minutes cannot give a trustworthy rate.
    const MINIMUM_SPAN_SECS: f64 = 600.0;
    /// Long windows (weekly/monthly) require up to 1 hour of history so single 1% integer ticks
    /// do not produce wildly inflated burn-rate spikes.
    const MAXIMUM_MIN_SPAN_SECS: f64 = 3600.0;
    const MIN_SPAN_SHARE: f64 = 0.01;
    /// 5% of window must have elapsed before average since start is trusted.
    const AVERAGE_START_SHARE: f64 = 0.05;
    const PERIOD_TOLERANCE_SECS: f64 = 120.0;
    const MINIMUM_LOOKBACK_SECS: f64 = 1800.0;
    const MAXIMUM_LOOKBACK_SECS: f64 = 86_400.0;
    const UNKNOWN_DURATION_LOOKBACK_SECS: f64 = 7200.0;

    fn empty(outlook: ForecastOutlook) -> Self {
        Self {
            outlook,
            burn_per_hour: None,
            projected_used_at_reset: None,
            runs_out_at: None,
            elapsed_fraction: None,
            not_started: false,
        }
    }

    pub fn make(
        window: &QuotaWindow,
        history: &[HistoryPoint],
        now: DateTime<Utc>,
        reading_date: Option<DateTime<Utc>>,
    ) -> Self {
        if !WindowRanking::reports_usage(window) {
            return Self::empty(ForecastOutlook::NotEnoughData);
        }
        if window.resets_at.is_none() && window.note.as_deref() == Some(WindowNotes::NOT_STARTED) {
            let mut f = Self::empty(ForecastOutlook::NotEnoughData);
            f.not_started = true;
            return f;
        }
        let Some(resets_at) = window.resets_at.filter(|&r| r > now) else {
            return Self::empty(ForecastOutlook::NotEnoughData);
        };

        let anchor = reading_date.filter(|&rd| rd < now).unwrap_or(now);
        let used = QuotaWindow::clamp(window.used_fraction);
        let duration = window.duration.filter(|&d| d.is_finite() && d > 0.0);
        let elapsed = duration.map(|d| {
            let rem = (resets_at - now).num_milliseconds() as f64 / 1000.0;
            QuotaWindow::clamp(1.0 - rem / d)
        });

        if used >= Self::EXHAUSTED_LEVEL {
            return Self {
                outlook: ForecastOutlook::Exhausted,
                burn_per_hour: None,
                projected_used_at_reset: Some(used),
                runs_out_at: None,
                elapsed_fraction: elapsed,
                not_started: false,
            };
        }

        let Some(rate) = Self::burn_rate(window, used, resets_at, duration, history, anchor) else {
            return Self {
                outlook: ForecastOutlook::NotEnoughData,
                burn_per_hour: None,
                projected_used_at_reset: None,
                runs_out_at: None,
                elapsed_fraction: elapsed,
                not_started: false,
            };
        };

        if !rate.is_finite() || rate <= 0.0 {
            return Self {
                outlook: ForecastOutlook::Idle,
                burn_per_hour: Some(0.0),
                projected_used_at_reset: Some(used),
                runs_out_at: None,
                elapsed_fraction: elapsed,
                not_started: false,
            };
        }

        let hours_remaining = ((resets_at - anchor).num_milliseconds() as f64 / 1000.0) / 3600.0;
        if !hours_remaining.is_finite() || hours_remaining <= 0.0 {
            return Self {
                outlook: ForecastOutlook::NotEnoughData,
                burn_per_hour: None,
                projected_used_at_reset: None,
                runs_out_at: None,
                elapsed_fraction: elapsed,
                not_started: false,
            };
        }

        let projected = used + rate * hours_remaining;
        if !projected.is_finite() {
            return Self {
                outlook: ForecastOutlook::NotEnoughData,
                burn_per_hour: Some(rate),
                projected_used_at_reset: None,
                runs_out_at: None,
                elapsed_fraction: elapsed,
                not_started: false,
            };
        }

        if projected < 1.0 {
            let outlook = if projected >= Self::TIGHT_LEVEL {
                ForecastOutlook::Tight
            } else {
                ForecastOutlook::OnTrack
            };
            return Self {
                outlook,
                burn_per_hour: Some(rate),
                projected_used_at_reset: Some(projected),
                runs_out_at: None,
                elapsed_fraction: elapsed,
                not_started: false,
            };
        }

        let seconds_until_exhausted = (1.0 - used) / rate * 3600.0;
        let runs_out_at = if seconds_until_exhausted.is_finite() && seconds_until_exhausted >= 0.0 {
            let ms = (seconds_until_exhausted * 1000.0).round() as i64;
            Some(anchor + chrono::Duration::milliseconds(ms))
        } else {
            None
        };

        // Guard boundary rounding: never report "runs out before reset" if runs_out_at >= resets_at.
        if runs_out_at.is_some_and(|ro| ro >= resets_at) {
            return Self {
                outlook: ForecastOutlook::Tight,
                burn_per_hour: Some(rate),
                projected_used_at_reset: Some(0.999),
                runs_out_at: None,
                elapsed_fraction: elapsed,
                not_started: false,
            };
        }

        Self {
            outlook: ForecastOutlook::WillRunOut,
            burn_per_hour: Some(rate),
            projected_used_at_reset: Some(projected),
            runs_out_at,
            elapsed_fraction: elapsed,
            not_started: false,
        }
    }

    fn min_history_span(duration: Option<f64>) -> f64 {
        match duration {
            Some(d) if d.is_finite() && d > 0.0 => (Self::MIN_SPAN_SHARE * d)
                .clamp(Self::MINIMUM_SPAN_SECS, Self::MAXIMUM_MIN_SPAN_SECS),
            _ => Self::MINIMUM_SPAN_SECS,
        }
    }

    fn burn_rate(
        window: &QuotaWindow,
        used: f64,
        resets_at: DateTime<Utc>,
        duration: Option<f64>,
        history: &[HistoryPoint],
        anchor: DateTime<Utc>,
    ) -> Option<f64> {
        let lookback_secs = match duration {
            Some(d) => (0.2 * d).clamp(Self::MINIMUM_LOOKBACK_SECS, Self::MAXIMUM_LOOKBACK_SECS),
            None => Self::UNKNOWN_DURATION_LOOKBACK_SECS,
        };
        let cutoff =
            anchor - chrono::Duration::milliseconds((lookback_secs * 1000.0).round() as i64);

        let mut samples: Vec<HistoryPoint> = history
            .iter()
            .filter(|p| {
                p.window_id == window.id
                    && p.used_fraction.is_finite()
                    && p.timestamp <= anchor
                    && p.timestamp >= cutoff
                    && p.resets_at.is_some_and(|pr| {
                        ((pr - resets_at).num_milliseconds() as f64 / 1000.0).abs()
                            <= Self::PERIOD_TOLERANCE_SECS
                    })
            })
            .cloned()
            .collect();

        samples.push(HistoryPoint::new(
            window.id.clone(),
            anchor,
            used,
            Some(resets_at),
        ));
        samples.sort_by_key(|p| p.timestamp);

        let min_span = Self::min_history_span(duration);
        if samples.len() >= 2 {
            if let Some(oldest) = samples.first() {
                let span = (anchor - oldest.timestamp).num_milliseconds() as f64 / 1000.0;
                if span >= min_span {
                    return Some((used - oldest.used_fraction) / (span / 3600.0));
                }
            }
        }

        let dur = duration?;
        let start = resets_at - chrono::Duration::milliseconds((dur * 1000.0).round() as i64);
        let since_start = (anchor - start).num_milliseconds() as f64 / 1000.0;
        if since_start >= Self::AVERAGE_START_SHARE * dur {
            return Some(used / (since_start / 3600.0));
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;

    #[test]
    fn severity_thresholds_match_macos() {
        assert_eq!(Severity::from_used_fraction(0.0), Severity::Normal);
        assert_eq!(Severity::from_used_fraction(0.599), Severity::Normal);
        assert_eq!(Severity::from_used_fraction(0.60), Severity::Elevated);
        assert_eq!(Severity::from_used_fraction(0.80), Severity::Warning);
        assert_eq!(Severity::from_used_fraction(0.90), Severity::Critical);
        assert_eq!(Severity::from_used_fraction(0.994), Severity::Critical);
        assert_eq!(Severity::from_used_fraction(0.995), Severity::Exhausted);
        assert_eq!(Severity::from_used_fraction(1.0), Severity::Exhausted);
    }

    #[test]
    fn reset_instant_rounds_half_minute_up() {
        let dt = Utc.with_ymd_and_hms(2026, 10, 12, 17, 39, 30).unwrap();
        assert_eq!(
            ResetInstant::rounded(dt),
            Utc.with_ymd_and_hms(2026, 10, 12, 17, 40, 0).unwrap()
        );
        let dt2 = Utc.with_ymd_and_hms(2026, 10, 12, 17, 38, 30).unwrap();
        // Even minute half-up too (not banker's rounding).
        assert_eq!(
            ResetInstant::rounded(dt2),
            Utc.with_ymd_and_hms(2026, 10, 12, 17, 39, 0).unwrap()
        );
    }

    #[test]
    fn token_estimate_strict_bounds_and_formatter() {
        assert_eq!(TokenEstimate::tokens_left(Some(1_000_000), 0.049), None);
        assert_eq!(
            TokenEstimate::tokens_left(Some(1_000_000), 0.05),
            Some(19_000_000)
        );
        assert_eq!(
            TokenEstimate::tokens_left(Some(1_000_000), 0.50),
            Some(1_000_000)
        );
        assert_eq!(TokenEstimate::tokens_left(Some(1_000_000), 0.995), None);

        assert_eq!(TokenFormatter::format(0), "0");
        assert_eq!(TokenFormatter::format(950), "950");
        assert_eq!(TokenFormatter::format(1_200), "1.2k");
        assert_eq!(TokenFormatter::format(12_400), "12.4k");
        assert_eq!(TokenFormatter::format(310_000), "310k");
        assert_eq!(TokenFormatter::format(999_600), "1M");
        assert_eq!(TokenFormatter::format(14_200_000), "14.2M");
        assert_eq!(TokenFormatter::format(1_390_000_000), "1.39B");
        assert_eq!(TokenFormatter::format(2_400_000_000_000), "2.4T");
    }

    #[test]
    fn forecast_uses_10_min_span_or_5_percent_elapsed() {
        let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
        let resets_at = now + chrono::Duration::hours(3);
        let mut w = QuotaWindow::new("five_hour", WindowKind::FiveHour, "5-hour window", 0.50);
        w.resets_at = Some(resets_at);
        w.duration = Some(18_000.0);

        // 2 hours elapsed (40% of 5h >= 5%) -> average rate = 0.25/hr -> 0.50 + 0.75 = 1.25 -> WillRunOut in 2h
        let f = Forecast::make(&w, &[], now, None);
        assert_eq!(f.outlook, ForecastOutlook::WillRunOut);
        assert!((f.burn_per_hour.unwrap() - 0.25).abs() < 1e-6);
        assert_eq!(f.runs_out_at, Some(now + chrono::Duration::hours(2)));

        // With 10-min history sample showing 0.05 gained in 30 min -> 0.10/hr -> 0.50 + 0.30 = 0.80 -> OnTrack
        let hist = vec![HistoryPoint::new(
            "five_hour",
            now - chrono::Duration::minutes(30),
            0.45,
            Some(resets_at),
        )];
        let f2 = Forecast::make(&w, &hist, now, None);
        assert_eq!(f2.outlook, ForecastOutlook::OnTrack);
        assert!((f2.burn_per_hour.unwrap() - 0.10).abs() < 1e-6);
    }

    #[test]
    fn weekly_forecast_ignores_short_quantization_tick_so_grok_bot_and_build_agree() {
        let now = Utc.with_ymd_and_hms(2026, 12, 22, 16, 50, 0).unwrap();
        let resets_at = now + chrono::Duration::minutes(270); // 4h 30m left
        let mut w = QuotaWindow::new("weekly", WindowKind::Weekly, "Weekly", 0.93);
        w.resets_at = Some(resets_at);
        w.duration = Some(StandardWindow::Weekly.duration());

        // A noisy 30-minute 1% integer tick on a 7-day weekly window must NOT trigger a bogus
        // "runs out in 3h 06m" forecast; it falls back to the 7-day average (~96% at reset).
        let reading_at = now - chrono::Duration::minutes(29);
        let noisy_hist = vec![HistoryPoint::new(
            "weekly",
            reading_at - chrono::Duration::minutes(30),
            0.92,
            Some(resets_at),
        )];
        let bot_fc = Forecast::make(&w, &noisy_hist, now, Some(reading_at));
        let build_fc = Forecast::make(&w, &[], now, None);

        assert_eq!(bot_fc.outlook, ForecastOutlook::Tight);
        assert_eq!(build_fc.outlook, ForecastOutlook::Tight);
        assert!(
            (bot_fc.projected_used_at_reset.unwrap() - build_fc.projected_used_at_reset.unwrap())
                .abs()
                < 0.01
        );
        assert!(bot_fc.runs_out_at.is_none());
    }
}
