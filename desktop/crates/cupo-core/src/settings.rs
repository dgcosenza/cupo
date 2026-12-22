//! User preferences and notification ledger, 100% JSON-compatible with macOS Cupo.

use std::collections::{BTreeMap, BTreeSet};

use chrono::{DateTime, Utc};
use serde::{Deserialize, Deserializer, Serialize};
use uuid::Uuid;

use crate::catalog::{AgentTemplate, AgentTemplateCatalog, ProviderCatalog};
use crate::models::{serde_flex_date, serde_upper_uuid, ProviderKind};

/// Which number the UI emphasizes for a window.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum UsageDisplayMode {
    /// "78% left" — the default.
    #[default]
    Remaining,
    /// "22% used".
    Used,
}

/// The app's appearance, including Omarchy dynamic theme support on Linux.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AppAppearance {
    #[default]
    System,
    Light,
    Dark,
    Omarchy,
}

/// What the menu bar / system tray shows next to its gauge icon.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum MenuBarStyle {
    IconOnly,
    #[default]
    MostConstrained,
    PinnedAccount,
}

/// Alias matching desktop tray terminology.
pub type TrayMode = MenuBarStyle;

/// How clock times are formatted.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ClockFormat {
    #[default]
    System,
    TwelveHour,
    TwentyFourHour,
}

/// User preferences with tolerant per-field deserialization matching macOS `AppSettings`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AppSettings {
    pub refresh_interval_seconds: u32,
    pub display_mode: UsageDisplayMode,
    pub appearance: AppAppearance,
    pub clock_format: ClockFormat,
    pub menu_bar_style: MenuBarStyle,
    #[serde(
        rename = "menuBarAccountID",
        skip_serializing_if = "Option::is_none",
        serialize_with = "serialize_opt_upper_uuid"
    )]
    pub menu_bar_account_id: Option<Uuid>,
    pub notifications_enabled: bool,
    pub warning_thresholds: Vec<u8>,
    pub notify_on_reset: bool,
    pub notify_on_pace: bool,
    pub show_dock_badge: bool,
    pub hide_account_labels: bool,
    pub show_dock_icon: bool,
    pub launch_at_login: bool,
    pub has_completed_onboarding: bool,
    pub offered_providers: Vec<String>,
    pub offered_templates: Vec<String>,
}

fn serialize_opt_upper_uuid<S: serde::Serializer>(
    id: &Option<Uuid>,
    serializer: S,
) -> Result<S::Ok, S::Error> {
    match id {
        Some(u) => serde_upper_uuid::serialize(u, serializer),
        None => serializer.serialize_none(),
    }
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            refresh_interval_seconds: Self::DEFAULT_REFRESH_INTERVAL,
            display_mode: UsageDisplayMode::Remaining,
            appearance: AppAppearance::System,
            clock_format: ClockFormat::System,
            menu_bar_style: MenuBarStyle::MostConstrained,
            menu_bar_account_id: None,
            notifications_enabled: true,
            warning_thresholds: Self::DEFAULT_WARNING_THRESHOLDS.to_vec(),
            notify_on_reset: true,
            notify_on_pace: true,
            show_dock_badge: false,
            hide_account_labels: true,
            show_dock_icon: true,
            launch_at_login: false,
            has_completed_onboarding: false,
            offered_providers: Vec::new(),
            offered_templates: Vec::new(),
        }
    }
}

impl<'de> Deserialize<'de> for AppSettings {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let obj = serde_json::Map::<String, serde_json::Value>::deserialize(deserializer)?;
        let d = Self::default();

        let get_field = |k: &str| obj.get(k).cloned();

        let refresh_interval_seconds = get_field("refreshIntervalSeconds")
            .and_then(|v| serde_json::from_value::<u32>(v).ok())
            .or_else(|| {
                get_field("refreshIntervalMins")
                    .and_then(|v| serde_json::from_value::<u32>(v).ok())
                    .map(|m| m.saturating_mul(60))
            })
            .unwrap_or(d.refresh_interval_seconds);

        let display_mode = get_field("displayMode")
            .and_then(|v| serde_json::from_value::<UsageDisplayMode>(v).ok())
            .or_else(|| {
                get_field("showLeft")
                    .and_then(|v| v.as_bool())
                    .map(|left| {
                        if left {
                            UsageDisplayMode::Remaining
                        } else {
                            UsageDisplayMode::Used
                        }
                    })
            })
            .unwrap_or(d.display_mode);

        let appearance = get_field("appearance")
            .and_then(|v| serde_json::from_value::<AppAppearance>(v).ok())
            .unwrap_or(d.appearance);

        let clock_format = get_field("clockFormat")
            .and_then(|v| serde_json::from_value::<ClockFormat>(v).ok())
            .unwrap_or(d.clock_format);

        let menu_bar_style = get_field("menuBarStyle")
            .or_else(|| get_field("trayMode"))
            .and_then(|v| serde_json::from_value::<MenuBarStyle>(v).ok())
            .unwrap_or(d.menu_bar_style);

        let menu_bar_account_id = get_field("menuBarAccountID")
            .and_then(|v| v.as_str().and_then(|s| Uuid::parse_str(s).ok()));

        let notifications_enabled = get_field("notificationsEnabled")
            .and_then(|v| v.as_bool())
            .unwrap_or(d.notifications_enabled);

        let warning_thresholds = get_field("warningThresholds")
            .or_else(|| get_field("warnThresholds"))
            .and_then(|v| serde_json::from_value::<Vec<u8>>(v).ok())
            .unwrap_or(d.warning_thresholds);

        let notify_on_reset = get_field("notifyOnReset")
            .or_else(|| get_field("notifyReset"))
            .and_then(|v| v.as_bool())
            .unwrap_or(d.notify_on_reset);

        let notify_on_pace = get_field("notifyOnPace")
            .or_else(|| get_field("notifyPace"))
            .and_then(|v| v.as_bool())
            .unwrap_or(d.notify_on_pace);

        let show_dock_badge = get_field("showDockBadge")
            .and_then(|v| v.as_bool())
            .unwrap_or(d.show_dock_badge);

        let hide_account_labels = get_field("hideAccountLabels")
            .or_else(|| get_field("hideEmails"))
            .and_then(|v| v.as_bool())
            .unwrap_or(d.hide_account_labels);

        let show_dock_icon = get_field("showDockIcon")
            .and_then(|v| v.as_bool())
            .unwrap_or(d.show_dock_icon);

        let launch_at_login = get_field("launchAtLogin")
            .or_else(|| get_field("openAtLogin"))
            .and_then(|v| v.as_bool())
            .unwrap_or(d.launch_at_login);

        let has_completed_onboarding = get_field("hasCompletedOnboarding")
            .and_then(|v| v.as_bool())
            .unwrap_or(d.has_completed_onboarding);

        let offered_providers = get_field("offeredProviders")
            .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
            .unwrap_or(d.offered_providers);

        let offered_templates = get_field("offeredTemplates")
            .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
            .unwrap_or(d.offered_templates);

        Ok(Self {
            refresh_interval_seconds,
            display_mode,
            appearance,
            clock_format,
            menu_bar_style,
            menu_bar_account_id,
            notifications_enabled,
            warning_thresholds,
            notify_on_reset,
            notify_on_pace,
            show_dock_badge,
            hide_account_labels,
            show_dock_icon,
            launch_at_login,
            has_completed_onboarding,
            offered_providers,
            offered_templates,
        })
    }
}

impl AppSettings {
    pub const ALLOWED_REFRESH_INTERVALS: &'static [u32] = &[60, 120, 300, 600, 900, 1800];
    pub const DEFAULT_REFRESH_INTERVAL: u32 = 300;
    pub const DEFAULT_WARNING_THRESHOLDS: &'static [u8] = &[80, 95];

    /// Known persisted setting keys (used by storage foreign-document guard).
    pub const KNOWN_KEYS: &'static [&'static str] = &[
        "refreshIntervalSeconds",
        "displayMode",
        "appearance",
        "clockFormat",
        "menuBarStyle",
        "menuBarAccountID",
        "notificationsEnabled",
        "warningThresholds",
        "notifyOnReset",
        "notifyOnPace",
        "showDockBadge",
        "hideAccountLabels",
        "showDockIcon",
        "launchAtLogin",
        "hasCompletedOnboarding",
        "offeredProviders",
        "offeredTemplates",
    ];

    /// Refresh interval clamped to `60..=1800` seconds.
    pub fn effective_refresh_interval_secs(&self) -> u32 {
        self.refresh_interval_seconds.clamp(60, 1800)
    }

    pub fn refresh_interval_mins(&self) -> u32 {
        self.effective_refresh_interval_secs() / 60
    }

    pub fn show_left(&self) -> bool {
        self.display_mode == UsageDisplayMode::Remaining
    }

    /// Warning thresholds de-duplicated, limited to `1..=100`, sorted ascending.
    pub fn normalized_thresholds(&self) -> Vec<u8> {
        let unique: BTreeSet<u8> = self
            .warning_thresholds
            .iter()
            .copied()
            .filter(|&v| (1..=100).contains(&v))
            .collect();
        unique.into_iter().collect()
    }

    /// Warning thresholds strictly in the UI warning range `50..=99`, de-duplicated & sorted.
    pub fn normalized_warning_thresholds(&self) -> Vec<u8> {
        let unique: BTreeSet<u8> = self
            .warning_thresholds
            .iter()
            .copied()
            .filter(|&v| (50..=99).contains(&v))
            .collect();
        unique.into_iter().collect()
    }

    pub fn providers_not_yet_offered(&self) -> Vec<ProviderKind> {
        let offered: BTreeSet<&str> = self.offered_providers.iter().map(String::as_str).collect();
        ProviderCatalog::all()
            .iter()
            .map(|d| d.kind)
            .filter(|&k| k != ProviderKind::Manual && !offered.contains(k.raw_value()))
            .collect()
    }

    pub fn mark_all_providers_offered(&mut self) {
        for descriptor in ProviderCatalog::all() {
            let raw = descriptor.kind.raw_value();
            if !self.offered_providers.iter().any(|s| s == raw) {
                self.offered_providers.push(raw.to_string());
            }
        }
    }

    pub fn templates_not_yet_offered(&self) -> Vec<&'static AgentTemplate> {
        let offered: BTreeSet<&str> = self.offered_templates.iter().map(String::as_str).collect();
        AgentTemplateCatalog::all()
            .iter()
            .filter(|t| !offered.contains(t.id))
            .collect()
    }

    pub fn mark_all_templates_offered(&mut self) {
        for template in AgentTemplateCatalog::all() {
            if !self.offered_templates.iter().any(|s| s == template.id) {
                self.offered_templates.push(template.id.to_string());
            }
        }
    }
}

/// Remembers which notifications were already delivered so none repeats within a period.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct NotificationLedger {
    #[serde(default, with = "serde_date_map")]
    pub delivered: BTreeMap<String, DateTime<Utc>>,
}

mod serde_date_map {
    use super::*;
    use serde::ser::SerializeMap;

    pub fn serialize<S: serde::Serializer>(
        map: &BTreeMap<String, DateTime<Utc>>,
        serializer: S,
    ) -> Result<S::Ok, S::Error> {
        let mut s = serializer.serialize_map(Some(map.len()))?;
        for (k, v) in map {
            s.serialize_entry(k, &v.to_rfc3339_opts(chrono::SecondsFormat::Secs, true))?;
        }
        s.end()
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<BTreeMap<String, DateTime<Utc>>, D::Error> {
        let raw = BTreeMap::<String, serde_json::Value>::deserialize(deserializer)?;
        let mut out = BTreeMap::new();
        for (k, v) in raw {
            if let Ok(dt) = serde_flex_date::deserialize(v) {
                out.insert(k, dt);
            }
        }
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_deserialization_tolerates_unknown_future_values() {
        let raw = r#"{
            "refreshIntervalSeconds": 600,
            "appearance": "futureTheme",
            "warningThresholds": [95, 80, 80, 0, 105],
            "hideAccountLabels": false
        }"#;
        let parsed: AppSettings = serde_json::from_str(raw).unwrap();
        assert_eq!(parsed.refresh_interval_seconds, 600);
        assert_eq!(parsed.appearance, AppAppearance::System);
        assert_eq!(parsed.normalized_thresholds(), vec![80, 95]);
        assert!(!parsed.hide_account_labels);
        assert!(parsed.notifications_enabled);
    }

    #[test]
    fn settings_supports_omarchy_appearance() {
        let s = AppSettings {
            appearance: AppAppearance::Omarchy,
            ..Default::default()
        };
        let json = serde_json::to_string(&s).unwrap();
        assert!(json.contains("\"appearance\":\"omarchy\""));
        let back: AppSettings = serde_json::from_str(&json).unwrap();
        assert_eq!(back.appearance, AppAppearance::Omarchy);
    }
}
