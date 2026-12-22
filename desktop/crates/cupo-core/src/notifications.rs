//! Usage notification evaluator matching macOS `NotificationPlanner.swift`.

use std::collections::HashSet;

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::models::{AgentAccount, HistoryPoint, QuotaWindow, SnapshotSource, UsageSnapshot};
use crate::presentation::{Forecast, ForecastOutlook, WindowRanking};
use crate::settings::{AppSettings, NotificationLedger};

/// Kind of notification Cupo emits for a usage window.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum NotificationKind {
    ThresholdCrossed { percent_used: u8 },
    WindowReset,
    PaceWarning { runs_out_at: DateTime<Utc> },
}

/// A single de-duplicated notification event ready for OS notification dispatch.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UsageNotificationEvent {
    pub id: String,
    pub kind: NotificationKind,
    pub account_id: Uuid,
    pub account_name: String,
    pub window_id: String,
    pub window_title: String,
    pub window_group: Option<String>,
    pub used_fraction: f64,
    pub resets_at: Option<DateTime<Utc>>,
}

/// Evaluates threshold, reset, and pace notifications once per period,
/// suppressed on first reading and in demo mode.
pub struct NotificationPlanner;

/// Alias matching cross-platform engine naming.
pub type NotificationEvaluator = NotificationPlanner;

impl NotificationPlanner {
    const SAME_PERIOD_TOLERANCE_SECS: f64 = 120.0;
    const RESET_NOTIFICATION_MIN_USAGE: f64 = 0.5;
    const PACE_MINIMUM_USAGE: f64 = 0.25;
    const PACE_MINIMUM_LEAD_SECS: i64 = 10 * 60;
    const PACE_MINIMUM_MARGIN_SECS: i64 = 15 * 60;
    const LEDGER_RETENTION_SECS: i64 = 45 * 24 * 3600;
    const COMPARISON_TOLERANCE: f64 = 1e-9;

    /// Evaluates notifications for a refresh without history (thresholds + resets).
    pub fn events(
        account: &AgentAccount,
        previous: Option<&UsageSnapshot>,
        current: &UsageSnapshot,
        settings: &AppSettings,
        ledger: &NotificationLedger,
        now: DateTime<Utc>,
    ) -> Vec<UsageNotificationEvent> {
        Self::planned(
            account, previous, current, settings, ledger, now, None, false,
        )
    }

    /// Evaluates notifications including pace warnings from `history`.
    /// Suppressed when `is_demo` is `true` or `current.source == SnapshotSource::Demo`.
    #[allow(clippy::too_many_arguments)]
    pub fn events_with_history(
        account: &AgentAccount,
        previous: Option<&UsageSnapshot>,
        current: &UsageSnapshot,
        settings: &AppSettings,
        ledger: &NotificationLedger,
        now: DateTime<Utc>,
        history: &[HistoryPoint],
        is_demo: bool,
    ) -> Vec<UsageNotificationEvent> {
        Self::planned(
            account,
            previous,
            current,
            settings,
            ledger,
            now,
            Some(history),
            is_demo,
        )
    }

    /// Records delivered events in `ledger` at `now` and prunes entries older than 45 days.
    pub fn recording(
        events: &[UsageNotificationEvent],
        ledger: &NotificationLedger,
        now: DateTime<Utc>,
    ) -> NotificationLedger {
        let mut updated = ledger.clone();
        for event in events {
            updated.delivered.entry(event.id.clone()).or_insert(now);
        }
        let cutoff = now - chrono::Duration::seconds(Self::LEDGER_RETENTION_SECS);
        updated.delivered.retain(|_, ts| *ts >= cutoff);
        updated
    }

    #[allow(clippy::too_many_arguments)]
    fn planned(
        account: &AgentAccount,
        previous: Option<&UsageSnapshot>,
        current: &UsageSnapshot,
        settings: &AppSettings,
        ledger: &NotificationLedger,
        now: DateTime<Utc>,
        history: Option<&[HistoryPoint]>,
        is_demo: bool,
    ) -> Vec<UsageNotificationEvent> {
        if is_demo
            || current.source == SnapshotSource::Demo
            || !settings.notifications_enabled
            || !current.status.is_ok()
        {
            return Vec::new();
        }
        let Some(previous) = previous.filter(|p| !p.windows.is_empty()) else {
            // Suppress on first reading.
            return Vec::new();
        };

        let thresholds = settings.normalized_warning_thresholds();
        let mut result = Vec::new();
        let mut seen_ids = HashSet::new();

        for window in current.windows.iter().filter(|w| !w.is_disabled) {
            let before = previous
                .windows
                .iter()
                .find(|w| w.id == window.id && !w.is_disabled);
            let is_comparable = WindowRanking::reports_usage(window)
                && before.is_none_or(WindowRanking::reports_usage);

            let mut candidates: Vec<UsageNotificationEvent> = Vec::new();
            if is_comparable {
                if let Some(ev) = Self::threshold_event(account, window, before, &thresholds) {
                    candidates.push(ev);
                }
            }
            if let Some(ev) = Self::reset_event(account, window, before, settings) {
                candidates.push(ev);
            }
            if is_comparable {
                if let Some(hist) = history {
                    if let Some(ev) =
                        Self::pace_event(account, window, current, hist, settings, now)
                    {
                        candidates.push(ev);
                    }
                }
            }

            for event in candidates {
                if !ledger.delivered.contains_key(&event.id) && seen_ids.insert(event.id.clone()) {
                    result.push(event);
                }
            }
        }
        result
    }

    fn threshold_event(
        account: &AgentAccount,
        window: &QuotaWindow,
        before: Option<&QuotaWindow>,
        thresholds: &[u8],
    ) -> Option<UsageNotificationEvent> {
        let crossed = thresholds
            .iter()
            .copied()
            .filter(|&pct| {
                window.used_fraction + Self::COMPARISON_TOLERANCE >= f64::from(pct) / 100.0
            })
            .max()?;

        let threshold_frac = f64::from(crossed) / 100.0;
        let was_below =
            before.is_none_or(|b| b.used_fraction + Self::COMPARISON_TOLERANCE < threshold_frac);
        let started_new_period =
            before.is_none_or(|b| !Self::same_period(b.resets_at, window.resets_at));

        if !was_below && !started_new_period {
            return None;
        }

        let id = format!(
            "threshold|{}|{}|{}|{}",
            account
                .id
                .hyphenated()
                .encode_upper(&mut Uuid::encode_buffer()),
            window.id,
            crossed,
            Self::period_key(window.resets_at)
        );
        Some(UsageNotificationEvent {
            id,
            kind: NotificationKind::ThresholdCrossed {
                percent_used: crossed,
            },
            account_id: account.id,
            account_name: account.name.clone(),
            window_id: window.id.clone(),
            window_title: window.title.clone(),
            window_group: window.group.clone(),
            used_fraction: window.used_fraction,
            resets_at: window.resets_at,
        })
    }

    fn reset_event(
        account: &AgentAccount,
        window: &QuotaWindow,
        before: Option<&QuotaWindow>,
        settings: &AppSettings,
    ) -> Option<UsageNotificationEvent> {
        if !settings.notify_on_reset {
            return None;
        }
        let before = before?;
        if !WindowRanking::reports_usage(before)
            || before.used_fraction < Self::RESET_NOTIFICATION_MIN_USAGE
            || Self::same_period(before.resets_at, window.resets_at)
            || window.used_fraction >= before.used_fraction
        {
            return None;
        }
        let id = format!(
            "reset|{}|{}|{}",
            account
                .id
                .hyphenated()
                .encode_upper(&mut Uuid::encode_buffer()),
            window.id,
            Self::period_key(before.resets_at)
        );
        Some(UsageNotificationEvent {
            id,
            kind: NotificationKind::WindowReset,
            account_id: account.id,
            account_name: account.name.clone(),
            window_id: window.id.clone(),
            window_title: window.title.clone(),
            window_group: window.group.clone(),
            used_fraction: window.used_fraction,
            resets_at: window.resets_at,
        })
    }

    fn pace_event(
        account: &AgentAccount,
        window: &QuotaWindow,
        current: &UsageSnapshot,
        history: &[HistoryPoint],
        settings: &AppSettings,
        now: DateTime<Utc>,
    ) -> Option<UsageNotificationEvent> {
        if !settings.notify_on_pace {
            return None;
        }
        let resets_at = window.resets_at?;
        if window.used_fraction + Self::COMPARISON_TOLERANCE < Self::PACE_MINIMUM_USAGE {
            return None;
        }
        if let Some(highest) = settings.normalized_warning_thresholds().into_iter().max() {
            if window.used_fraction + Self::COMPARISON_TOLERANCE >= f64::from(highest) / 100.0 {
                return None;
            }
        }
        let forecast = Forecast::make(window, history, now, current.effective_data_date());
        if forecast.outlook != ForecastOutlook::WillRunOut {
            return None;
        }
        let runs_out_at = forecast.runs_out_at?;
        let min_lead = now + chrono::Duration::seconds(Self::PACE_MINIMUM_LEAD_SECS);
        let max_before_reset =
            resets_at - chrono::Duration::seconds(Self::PACE_MINIMUM_MARGIN_SECS);
        if runs_out_at < min_lead || runs_out_at > max_before_reset {
            return None;
        }

        let id = format!(
            "pace|{}|{}|{}",
            account
                .id
                .hyphenated()
                .encode_upper(&mut Uuid::encode_buffer()),
            window.id,
            Self::period_key(Some(resets_at))
        );
        Some(UsageNotificationEvent {
            id,
            kind: NotificationKind::PaceWarning { runs_out_at },
            account_id: account.id,
            account_name: account.name.clone(),
            window_id: window.id.clone(),
            window_title: window.title.clone(),
            window_group: window.group.clone(),
            used_fraction: window.used_fraction,
            resets_at: window.resets_at,
        })
    }

    fn same_period(lhs: Option<DateTime<Utc>>, rhs: Option<DateTime<Utc>>) -> bool {
        match (lhs, rhs) {
            (None, None) => true,
            (Some(l), Some(r)) => {
                ((l - r).num_milliseconds() as f64 / 1000.0).abs()
                    <= Self::SAME_PERIOD_TOLERANCE_SECS
            }
            _ => false,
        }
    }

    fn period_key(resets_at: Option<DateTime<Utc>>) -> String {
        let Some(dt) = resets_at else {
            return "none".to_string();
        };
        let mins = dt.timestamp().div_euclid(60);
        mins.to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{ProviderKind, SnapshotStatus, WindowKind};
    use chrono::TimeZone;

    fn make_snap(
        account_id: Uuid,
        used: f64,
        resets_at: DateTime<Utc>,
        source: SnapshotSource,
    ) -> UsageSnapshot {
        let mut w = QuotaWindow::new("five_hour", WindowKind::FiveHour, "5-hour window", used);
        w.resets_at = Some(resets_at);
        w.duration = Some(18_000.0);
        UsageSnapshot {
            account_id,
            fetched_at: resets_at - chrono::Duration::hours(2),
            last_success_at: Some(resets_at - chrono::Duration::hours(2)),
            data_as_of: None,
            status: SnapshotStatus::Ok,
            source,
            plan_name: None,
            account_label: None,
            windows: vec![w],
            facts: vec![],
        }
    }

    #[test]
    fn suppresses_first_reading_and_demo_mode_then_fires_threshold_reset_and_pace() {
        let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
        let reset1 = now + chrono::Duration::hours(2);
        let reset2 = now + chrono::Duration::hours(7);
        let account = AgentAccount::new("Claude Code", ProviderKind::ClaudeCode);
        let settings = AppSettings::default();
        let ledger = NotificationLedger::default();

        // First reading suppressed.
        let s_high = make_snap(account.id, 0.85, reset1, SnapshotSource::LiveApi);
        assert!(
            NotificationEvaluator::events(&account, None, &s_high, &settings, &ledger, now)
                .is_empty()
        );

        // Demo mode suppressed.
        let s_prev = make_snap(account.id, 0.50, reset1, SnapshotSource::Demo);
        let s_demo = make_snap(account.id, 0.90, reset1, SnapshotSource::Demo);
        assert!(NotificationEvaluator::events(
            &account,
            Some(&s_prev),
            &s_demo,
            &settings,
            &ledger,
            now
        )
        .is_empty());

        // Crossing 80% fires once.
        let s_prev_live = make_snap(account.id, 0.55, reset1, SnapshotSource::LiveApi);
        let evs = NotificationEvaluator::events(
            &account,
            Some(&s_prev_live),
            &s_high,
            &settings,
            &ledger,
            now,
        );
        assert_eq!(evs.len(), 1);
        assert_eq!(
            evs[0].kind,
            NotificationKind::ThresholdCrossed { percent_used: 80 }
        );

        // Recording prevents duplicates in same period.
        let ledger = NotificationEvaluator::recording(&evs, &ledger, now);
        let evs_again = NotificationEvaluator::events(
            &account,
            Some(&s_prev_live),
            &s_high,
            &settings,
            &ledger,
            now,
        );
        assert!(evs_again.is_empty());

        // Reset notification fires when previously >= 50% and reset moved to a new period with lower usage.
        let s_reset = make_snap(account.id, 0.05, reset2, SnapshotSource::LiveApi);
        let evs_reset = NotificationEvaluator::events(
            &account,
            Some(&s_high),
            &s_reset,
            &settings,
            &ledger,
            now,
        );
        assert_eq!(evs_reset.len(), 1);
        assert_eq!(evs_reset[0].kind, NotificationKind::WindowReset);

        // Pace warning fires when >= 25%, < 95%, and projected to run out before reset with >=10m lead & >=15m margin.
        let s_fast_prev = make_snap(account.id, 0.30, reset1, SnapshotSource::LiveApi);
        let s_fast_now = make_snap(account.id, 0.60, reset1, SnapshotSource::LiveApi);
        let hist = vec![HistoryPoint::new(
            "five_hour",
            now - chrono::Duration::minutes(30),
            0.30,
            Some(reset1),
        )];
        let evs_pace = NotificationEvaluator::events_with_history(
            &account,
            Some(&s_fast_prev),
            &s_fast_now,
            &settings,
            &ledger,
            now,
            &hist,
            false,
        );
        assert!(evs_pace
            .iter()
            .any(|e| matches!(e.kind, NotificationKind::PaceWarning { .. })));
    }
}
