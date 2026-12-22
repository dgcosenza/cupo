//! Waybar custom module JSON generator engineered for Hyprland on Omarchy & CachyOS.
//!
//! Emits exact Waybar JSON: `{"text", "alt", "tooltip", "class", "percentage"}`
//! with Nerd Font glyph, severity CSS class (`cupo-normal`, `cupo-elevated`,
//! `cupo-warning`, `cupo-critical`, `cupo-offline`), and crisp Pango markup tooltip.

use std::collections::BTreeMap;

use chrono::{DateTime, Utc};
use serde::Serialize;
use uuid::Uuid;

use cupo_core::models::{AgentAccount, QuotaWindow, UsageSnapshot};
use cupo_core::omarchy::OmarchyTheme;
use cupo_core::presentation::{
    CountdownFormatter, CountdownStyle, PercentFormatter, ResetInstant, Severity, WindowRanking,
};
use cupo_core::redactor::SecretRedactor;

/// Nerd Font robot/gauge icon (`nf-md-robot_outline` / `󰚩`).
pub const WAYBAR_GLYPH: &str = "󰚩";

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct WaybarOutput {
    pub text: String,
    pub alt: String,
    pub tooltip: String,
    pub class: String,
    pub percentage: u8,
}

/// Builds a Waybar JSON payload for the provided accounts & snapshots.
pub fn build_waybar_output(
    accounts: &[AgentAccount],
    snapshots: &BTreeMap<Uuid, UsageSnapshot>,
    now: DateTime<Utc>,
    show_used: bool,
    agent_filter: Option<&str>,
    theme: &OmarchyTheme,
) -> WaybarOutput {
    let active_accounts: Vec<&AgentAccount> = accounts
        .iter()
        .filter(|a| a.is_enabled)
        .filter(|a| match agent_filter {
            None => true,
            Some(filter) => matches_agent_filter(a, filter),
        })
        .collect();

    // Determine most constrained window across all active accounts (projected at `now`).
    let mut worst: Option<(&AgentAccount, QuotaWindow, Severity)> = None;
    let mut tooltip_lines: Vec<String> = Vec::new();

    let header_title = if let Some(f) = agent_filter {
        format!("Cupo · {}", escape_pango(f))
    } else {
        "Cupo · AI Quota Monitor".to_string()
    };
    tooltip_lines.push(format!(
        "<span color='{}'><b>{}</b></span>",
        theme.accent_hex, header_title
    ));
    tooltip_lines.push(format!(
        "<span color='{}'>{}</span>",
        theme.muted_hex, "────────────────────────────────────────"
    ));

    for account in &active_accounts {
        let snap = snapshots.get(&account.id);
        let projected_windows: Vec<QuotaWindow> = snap
            .map(|s| s.windows.iter().map(|w| w.projected(now)).collect())
            .unwrap_or_default();

        if let Some(most) = WindowRanking::most_constrained(&projected_windows) {
            let sev = Severity::from_used_fraction(most.used_fraction);
            let replace = match &worst {
                None => true,
                Some((_, cur_w, _)) => {
                    most.used_fraction > cur_w.used_fraction
                        || ((most.used_fraction - cur_w.used_fraction).abs() <= f64::EPSILON
                            && most.resets_at < cur_w.resets_at)
                }
            };
            if replace {
                worst = Some((account, most.clone(), sev));
            }
        }

        // Format agent section in tooltip.
        let plan_suffix = snap
            .and_then(|s| s.plan_name.as_deref())
            .map(|p| {
                format!(
                    " <span color='{}'>({})</span>",
                    theme.muted_hex,
                    escape_pango(p)
                )
            })
            .unwrap_or_default();
        let status_badge = match snap.and_then(|s| s.status.message()) {
            Some(_) => format!(" <span color='{}'>[!]</span>", theme.critical_hex),
            None => String::new(),
        };
        tooltip_lines.push(format!(
            "<b>{}</b>{}{}",
            escape_pango(&account.name),
            plan_suffix,
            status_badge
        ));

        if projected_windows.is_empty() {
            let reason = snap
                .and_then(|s| s.status.message())
                .unwrap_or("No active usage windows");
            tooltip_lines.push(format!(
                "  <span color='{}'>{}</span>",
                theme.muted_hex,
                escape_pango(reason)
            ));
            continue;
        }

        for w in &projected_windows {
            if w.is_disabled {
                continue;
            }
            let label = match &w.group {
                Some(g) => format!("{g} · {}", w.title),
                None => w.title.clone(),
            };
            if !w.has_current_reading() {
                tooltip_lines.push(format!(
                    "  <tt>{:<20}</tt> <span color='{}'>— ({})</span>",
                    escape_pango(&truncate(&label, 20)),
                    theme.muted_hex,
                    escape_pango(w.note.as_deref().unwrap_or(w.reading.raw_value()))
                ));
                continue;
            }

            let sev = Severity::from_used_fraction(w.used_fraction);
            let color = severity_hex(sev, theme);
            let frac = if show_used {
                w.used_fraction
            } else {
                w.remaining_fraction()
            };
            let suffix = if show_used { "used" } else { "left" };
            let bar = progress_bar(w.used_fraction, 10);
            let reset_part = match w.resets_at {
                Some(r) => {
                    let rounded = ResetInstant::rounded(r);
                    format!(
                        "  ↻ {}",
                        CountdownFormatter::format(now, rounded, CountdownStyle::Compact)
                    )
                }
                None => w
                    .note
                    .as_deref()
                    .map(|n| format!("  · {n}"))
                    .unwrap_or_default(),
            };

            tooltip_lines.push(format!(
                "  <tt>{:<20}</tt> <span color='{color}'><tt>{bar}</tt> {:>4} {suffix}</span><span color='{}'>{}</span>",
                escape_pango(&truncate(&label, 20)),
                PercentFormatter::percent(frac),
                theme.muted_hex,
                escape_pango(&reset_part)
            ));
        }
    }

    if active_accounts.is_empty() {
        tooltip_lines.push(format!(
            "<span color='{}'>No matching active agents configured.</span>",
            theme.muted_hex
        ));
    }

    let (text, alt, class, percentage) = match worst {
        Some((acc, win, sev)) => {
            let shown_frac = if show_used {
                win.used_fraction
            } else {
                win.remaining_fraction()
            };
            let pct = (shown_frac.clamp(0.0, 1.0) * 100.0).round() as u8;
            let short_name = truncate(&acc.name, 14);
            let label = if show_used {
                format!("{WAYBAR_GLYPH} {pct}% used")
            } else {
                format!("{WAYBAR_GLYPH} {pct}%")
            };
            let text = if agent_filter.is_some() {
                format!("{WAYBAR_GLYPH} {short_name} {pct}%")
            } else {
                label
            };
            let alt = match sev {
                Severity::Normal => "normal",
                Severity::Elevated => "elevated",
                Severity::Warning => "warning",
                Severity::Critical | Severity::Exhausted => "critical",
            };
            (text, alt.to_string(), sev.waybar_class().to_string(), pct)
        }
        None => (
            format!("{WAYBAR_GLYPH} --"),
            "offline".to_string(),
            "cupo-offline".to_string(),
            0,
        ),
    };

    let tooltip = SecretRedactor::redact(&tooltip_lines.join("\n"));

    WaybarOutput {
        text: SecretRedactor::redact(&text),
        alt,
        tooltip,
        class,
        percentage,
    }
}

fn matches_agent_filter(account: &AgentAccount, filter: &str) -> bool {
    let f = filter.trim();
    if f.is_empty() {
        return true;
    }
    if let Ok(uuid) = Uuid::parse_str(f) {
        if account.id == uuid {
            return true;
        }
    }
    if account.provider.raw_value().eq_ignore_ascii_case(f) {
        return true;
    }
    account
        .name
        .to_ascii_lowercase()
        .contains(&f.to_ascii_lowercase())
}

fn severity_hex(sev: Severity, theme: &OmarchyTheme) -> &str {
    match sev {
        Severity::Normal => &theme.normal_hex,
        Severity::Elevated => &theme.elevated_hex,
        Severity::Warning => &theme.warning_hex,
        Severity::Critical | Severity::Exhausted => &theme.critical_hex,
    }
}

fn progress_bar(used_fraction: f64, width: usize) -> String {
    let filled = (used_fraction.clamp(0.0, 1.0) * (width as f64)).round() as usize;
    let empty = width.saturating_sub(filled);
    format!("{}{}", "█".repeat(filled), "░".repeat(empty))
}

fn truncate(s: &str, max_chars: usize) -> String {
    let count = s.chars().count();
    if count <= max_chars {
        return s.to_string();
    }
    if max_chars <= 1 {
        return "…".to_string();
    }
    let prefix: String = s.chars().take(max_chars - 1).collect();
    format!("{prefix}…")
}

fn escape_pango(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(ch),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use cupo_core::demo::DemoEnvironment;

    #[test]
    fn demo_waybar_output_is_valid_json_with_expected_fields() {
        let env = DemoEnvironment::build(Utc::now());
        let theme = OmarchyTheme::fallback_dark();
        let out = build_waybar_output(&env.accounts, &env.snapshots, env.now, false, None, &theme);
        assert_eq!(out.class, "cupo-critical"); // Grok Build / Antigravity weekly at 100%
        assert_eq!(out.alt, "critical");
        assert_eq!(out.percentage, 0);
        assert!(out.text.contains(WAYBAR_GLYPH));
        assert!(out.tooltip.contains("Claude Code"));
        assert!(out.tooltip.contains("█"));

        // Filtering to Claude Code yields elevated (61% weekly used -> 39% left).
        let claude_out = build_waybar_output(
            &env.accounts,
            &env.snapshots,
            env.now,
            false,
            Some("CA5E0000-0000-4000-8000-000000000001"),
            &theme,
        );
        assert_eq!(claude_out.class, "cupo-elevated");
        assert_eq!(claude_out.percentage, 39);
    }
}
