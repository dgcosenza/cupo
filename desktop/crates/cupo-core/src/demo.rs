//! Exact 13-agent deterministic demo environment matching macOS `DemoCatalog` / `DemoData` / `DemoHistory`.

use std::collections::BTreeMap;

use chrono::{DateTime, Duration, Utc};
use uuid::Uuid;

use crate::catalog::{ProviderCatalog, ProviderSettingKey};
use crate::models::{
    AgentAccount, HistoryPoint, ManualWindow, ProviderError, ProviderKind, ProviderReading,
    QuotaWindow, ReadingState, SnapshotSource, SnapshotStatus, TokenTally, UsageFact,
    UsageSnapshot, WindowKind,
};
use crate::presentation::{StandardWindow, TokenEstimate, WindowNotes};

/// How a synthetic demo account answers a refresh.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum DemoBehavior {
    Live,
    Cached { age_secs: f64 },
    SignedOut,
    Unreachable { last_success_age_secs: f64 },
}

#[derive(Debug, Clone)]
pub struct DemoWindowSpec {
    pub id: &'static str,
    pub kind: WindowKind,
    pub title: &'static str,
    pub group: Option<&'static str>,
    pub duration: f64,
    pub resets_in: Option<f64>,
    pub used_fraction: f64,
    pub is_disabled: bool,
    pub note: Option<&'static str>,
    pub tokens: Option<TokenTally>,
    pub tokens_left: Option<u64>,
    pub reading: ReadingState,
    pub follows_calendar_month: bool,
    pub tokens_left_is_exact: bool,
}

#[derive(Debug, Clone)]
pub struct DemoManualSpec {
    pub id: Uuid,
    pub title: &'static str,
    pub kind: WindowKind,
    pub period: f64,
    pub resets_in: f64,
    pub used_fraction: Option<f64>,
    pub follows_calendar_month: bool,
}

#[derive(Debug, Clone)]
pub struct DemoAccountSpec {
    pub id: Uuid,
    pub kind: ProviderKind,
    pub name: Option<&'static str>,
    pub is_enabled: bool,
    pub behavior: DemoBehavior,
    pub plan_name: Option<&'static str>,
    pub facts: Vec<UsageFact>,
    pub windows: Vec<DemoWindowSpec>,
    pub manual_specs: Vec<DemoManualSpec>,
    pub template_id: Option<&'static str>,
}

impl DemoAccountSpec {
    pub fn reading_age_secs(&self) -> f64 {
        match self.behavior {
            DemoBehavior::Live | DemoBehavior::SignedOut => 0.0,
            DemoBehavior::Cached { age_secs } => age_secs,
            DemoBehavior::Unreachable {
                last_success_age_secs,
            } => last_success_age_secs,
        }
    }

    pub fn is_unreachable(&self) -> bool {
        matches!(self.behavior, DemoBehavior::Unreachable { .. })
    }
}

fn fixed_uuid(s: &str) -> Uuid {
    Uuid::parse_str(s).expect("valid fixed demo UUID")
}

fn manual_window_spec(spec: &DemoManualSpec) -> DemoWindowSpec {
    let entered = spec.used_fraction.is_some();
    DemoWindowSpec {
        // Static leaks avoided by returning owned ids via `windows_for` when mapping; we map manual specs directly.
        id: "manual",
        kind: spec.kind,
        title: spec.title,
        group: None,
        duration: spec.period,
        resets_in: if entered { Some(spec.resets_in) } else { None },
        used_fraction: spec.used_fraction.unwrap_or(0.0),
        is_disabled: false,
        note: if entered {
            None
        } else {
            Some(WindowNotes::NOT_ENTERED)
        },
        tokens: None,
        tokens_left: None,
        reading: if entered {
            ReadingState::Current
        } else {
            ReadingState::Missing
        },
        follows_calendar_month: spec.follows_calendar_month,
        tokens_left_is_exact: false,
    }
}

/// The 13 fixed demo accounts matching macOS `DemoCatalog.accounts` 1:1.
pub struct DemoCatalog;

impl DemoCatalog {
    pub const GROK_BOT_READING_AGE_SECS: f64 = 3.0 * 3600.0 + 600.0;

    #[allow(clippy::too_many_lines)]
    pub fn accounts() -> Vec<DemoAccountSpec> {
        let gemini_manual = vec![
            DemoManualSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000121"),
                title: StandardWindow::FiveHour.title(),
                kind: WindowKind::FiveHour,
                period: StandardWindow::FiveHour.duration(),
                resets_in: 9_000.0,
                used_fraction: Some(0.23),
                follows_calendar_month: false,
            },
            DemoManualSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000122"),
                title: StandardWindow::Weekly.title(),
                kind: WindowKind::Weekly,
                period: StandardWindow::Weekly.duration(),
                resets_in: 388_800.0,
                used_fraction: None,
                follows_calendar_month: false,
            },
        ];

        let cursor_manual = vec![DemoManualSpec {
            id: fixed_uuid("CA5E0000-0000-4000-8000-000000000131"),
            title: "Included usage",
            kind: WindowKind::Monthly,
            period: 30.0 * 86_400.0,
            resets_in: 12.0 * 86_400.0,
            used_fraction: Some(0.41),
            follows_calendar_month: true,
        }];

        let custom_manual = vec![
            DemoManualSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000101"),
                title: StandardWindow::FiveHour.title(),
                kind: WindowKind::FiveHour,
                period: StandardWindow::FiveHour.duration(),
                resets_in: 10_800.0,
                used_fraction: Some(0.35),
                follows_calendar_month: false,
            },
            DemoManualSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000102"),
                title: StandardWindow::Weekly.title(),
                kind: WindowKind::Weekly,
                period: StandardWindow::Weekly.duration(),
                resets_in: 432_000.0,
                used_fraction: Some(0.20),
                follows_calendar_month: false,
            },
        ];

        vec![
            // 1. Claude Code
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000001"),
                kind: ProviderKind::ClaudeCode,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: Some("Max"),
                facts: vec![],
                windows: vec![
                    DemoWindowSpec {
                        id: StandardWindow::FiveHour.id(),
                        kind: WindowKind::FiveHour,
                        title: StandardWindow::FiveHour.title(),
                        group: None,
                        duration: StandardWindow::FiveHour.duration(),
                        resets_in: Some(7_800.0),
                        used_fraction: 0.42,
                        is_disabled: false,
                        note: None,
                        tokens: Some(TokenTally::new(
                            2_100_000,
                            9_300_000,
                            268_000_000,
                            2_800_000,
                        )),
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: StandardWindow::Weekly.id(),
                        kind: WindowKind::Weekly,
                        title: StandardWindow::Weekly.title(),
                        group: None,
                        duration: StandardWindow::Weekly.duration(),
                        resets_in: Some(273_600.0),
                        used_fraction: 0.61,
                        is_disabled: false,
                        note: None,
                        tokens: Some(TokenTally::new(
                            9_400_000,
                            31_000_000,
                            3_090_000_000,
                            21_000_000,
                        )),
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                ],
                manual_specs: vec![],
                template_id: None,
            },
            // 2. Claude Code Work (long title)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000008"),
                kind: ProviderKind::ClaudeCode,
                name: Some("Claude Code — Work account for the organization"),
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: Some("Team"),
                facts: vec![],
                windows: vec![
                    DemoWindowSpec {
                        id: StandardWindow::FiveHour.id(),
                        kind: WindowKind::FiveHour,
                        title: StandardWindow::FiveHour.title(),
                        group: None,
                        duration: StandardWindow::FiveHour.duration(),
                        resets_in: Some(13_200.0),
                        used_fraction: 0.18,
                        is_disabled: false,
                        note: None,
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: StandardWindow::Weekly.id(),
                        kind: WindowKind::Weekly,
                        title: StandardWindow::Weekly.title(),
                        group: None,
                        duration: StandardWindow::Weekly.duration(),
                        resets_in: Some(300_000.0),
                        used_fraction: 0.53,
                        is_disabled: false,
                        note: None,
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                ],
                manual_specs: vec![],
                template_id: None,
            },
            // 3. Codex
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000002"),
                kind: ProviderKind::Codex,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: Some("Plus"),
                facts: vec![UsageFact::new("Reset credits", "2 available")],
                windows: vec![
                    DemoWindowSpec {
                        id: StandardWindow::FiveHour.id(),
                        kind: WindowKind::FiveHour,
                        title: StandardWindow::FiveHour.title(),
                        group: None,
                        duration: StandardWindow::FiveHour.duration(),
                        resets_in: Some(5_700.0),
                        used_fraction: 0.88,
                        is_disabled: false,
                        note: None,
                        tokens: Some(TokenTally::new(
                            1_100_000,
                            2_400_000,
                            118_000_000,
                            6_300_000,
                        )),
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: StandardWindow::Weekly.id(),
                        kind: WindowKind::Weekly,
                        title: StandardWindow::Weekly.title(),
                        group: None,
                        duration: StandardWindow::Weekly.duration(),
                        resets_in: Some(352_800.0),
                        used_fraction: 0.35,
                        is_disabled: false,
                        note: None,
                        tokens: Some(TokenTally::new(
                            6_000_000,
                            14_000_000,
                            1_480_000_000,
                            98_000_000,
                        )),
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                ],
                manual_specs: vec![],
                template_id: None,
            },
            // 4. Codex Team (unreachable / failed refresh, keeps stale snapshot)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000009"),
                kind: ProviderKind::Codex,
                name: Some("Codex — Team account"),
                is_enabled: true,
                behavior: DemoBehavior::Unreachable {
                    last_success_age_secs: 3.0 * 3600.0,
                },
                plan_name: Some("Team"),
                facts: vec![],
                windows: vec![
                    DemoWindowSpec {
                        id: StandardWindow::FiveHour.id(),
                        kind: WindowKind::FiveHour,
                        title: StandardWindow::FiveHour.title(),
                        group: None,
                        duration: StandardWindow::FiveHour.duration(),
                        resets_in: Some(5_100.0),
                        used_fraction: 0.64,
                        is_disabled: false,
                        note: None,
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: StandardWindow::Weekly.id(),
                        kind: WindowKind::Weekly,
                        title: StandardWindow::Weekly.title(),
                        group: None,
                        duration: StandardWindow::Weekly.duration(),
                        resets_in: Some(259_200.0),
                        used_fraction: 0.41,
                        is_disabled: false,
                        note: None,
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                ],
                manual_specs: vec![],
                template_id: None,
            },
            // 5. Antigravity
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000003"),
                kind: ProviderKind::Antigravity,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: Some("Pro"),
                facts: vec![],
                windows: vec![
                    DemoWindowSpec {
                        id: "gemini-5h",
                        kind: WindowKind::FiveHour,
                        title: StandardWindow::FiveHour.title(),
                        group: Some("Gemini Models"),
                        duration: StandardWindow::FiveHour.duration(),
                        resets_in: None,
                        used_fraction: 0.0,
                        is_disabled: false,
                        note: Some(WindowNotes::NOT_STARTED),
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: "gemini-weekly",
                        kind: WindowKind::Weekly,
                        title: StandardWindow::Weekly.title(),
                        group: Some("Gemini Models"),
                        duration: StandardWindow::Weekly.duration(),
                        resets_in: Some(366_000.0),
                        used_fraction: 0.45,
                        is_disabled: false,
                        note: None,
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: "claude-5h",
                        kind: WindowKind::FiveHour,
                        title: StandardWindow::FiveHour.title(),
                        group: Some("Claude and GPT models"),
                        duration: StandardWindow::FiveHour.duration(),
                        resets_in: None,
                        used_fraction: 0.0,
                        is_disabled: true,
                        note: None,
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: "claude-weekly",
                        kind: WindowKind::Weekly,
                        title: StandardWindow::Weekly.title(),
                        group: Some("Claude and GPT models"),
                        duration: StandardWindow::Weekly.duration(),
                        resets_in: Some(111_600.0),
                        used_fraction: 1.0,
                        is_disabled: false,
                        note: None,
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                ],
                manual_specs: vec![],
                template_id: None,
            },
            // 6. Gemini App (manual with one not-entered window)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000011"),
                kind: ProviderKind::GeminiApp,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: None,
                facts: vec![],
                windows: gemini_manual.iter().map(manual_window_spec).collect(),
                manual_specs: gemini_manual,
                template_id: None,
            },
            // 7. Gemini CLI (signed out)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000004"),
                kind: ProviderKind::GeminiCli,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::SignedOut,
                plan_name: Some("Pro"),
                facts: vec![],
                windows: vec![],
                manual_specs: vec![],
                template_id: None,
            },
            // 8. Grok Build (exhausted weekly)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000005"),
                kind: ProviderKind::GrokBuild,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: Some("SuperGrok"),
                facts: vec![],
                windows: vec![DemoWindowSpec {
                    id: StandardWindow::Weekly.id(),
                    kind: WindowKind::Weekly,
                    title: StandardWindow::Weekly.title(),
                    group: None,
                    duration: StandardWindow::Weekly.duration(),
                    resets_in: Some(97_200.0),
                    used_fraction: 1.0,
                    is_disabled: false,
                    note: None,
                    tokens: None,
                    tokens_left: None,
                    reading: ReadingState::Current,
                    follows_calendar_month: false,
                    tokens_left_is_exact: false,
                }],
                manual_specs: vec![],
                template_id: None,
            },
            // 9. Grok Build Personal (paused)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000010"),
                kind: ProviderKind::GrokBuild,
                name: Some("Grok Build — Personal"),
                is_enabled: false,
                behavior: DemoBehavior::Live,
                plan_name: Some("SuperGrok"),
                facts: vec![],
                windows: vec![DemoWindowSpec {
                    id: StandardWindow::Weekly.id(),
                    kind: WindowKind::Weekly,
                    title: StandardWindow::Weekly.title(),
                    group: None,
                    duration: StandardWindow::Weekly.duration(),
                    resets_in: Some(180_000.0),
                    used_fraction: 0.27,
                    is_disabled: false,
                    note: None,
                    tokens: None,
                    tokens_left: None,
                    reading: ReadingState::Current,
                    follows_calendar_month: false,
                    tokens_left_is_exact: false,
                }],
                manual_specs: vec![],
                template_id: None,
            },
            // 10. Grok Bot (cached 3h 10m ago)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000006"),
                kind: ProviderKind::GrokBot,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Cached {
                    age_secs: Self::GROK_BOT_READING_AGE_SECS,
                },
                plan_name: Some("SuperGrok"),
                facts: vec![],
                windows: vec![DemoWindowSpec {
                    id: StandardWindow::Weekly.id(),
                    kind: WindowKind::Weekly,
                    title: StandardWindow::Weekly.title(),
                    group: None,
                    duration: StandardWindow::Weekly.duration(),
                    resets_in: Some(345_600.0),
                    used_fraction: 0.47,
                    is_disabled: false,
                    note: None,
                    tokens: None,
                    tokens_left: None,
                    reading: ReadingState::Current,
                    follows_calendar_month: false,
                    tokens_left_is_exact: false,
                }],
                manual_specs: vec![],
                template_id: None,
            },
            // 11. OpenCode
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000012"),
                kind: ProviderKind::OpenCode,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: None,
                facts: vec![
                    UsageFact::new("Last 5 hours", "1.25M tokens · $0.42"),
                    UsageFact::new("Today", "4.3M tokens · $1.37"),
                    UsageFact::new("This week", "286M tokens · $8.72"),
                    UsageFact::new("OpenRouter plan", "Free tier"),
                ],
                windows: vec![
                    DemoWindowSpec {
                        id: "openrouter_free_daily",
                        kind: WindowKind::Daily,
                        title: "OpenRouter free requests",
                        group: None,
                        duration: 86_400.0,
                        resets_in: Some(25_200.0),
                        used_fraction: 0.24,
                        is_disabled: false,
                        note: Some("38 of 50 requests left today"),
                        tokens: None,
                        tokens_left: None,
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: false,
                    },
                    DemoWindowSpec {
                        id: "budget_daily",
                        kind: WindowKind::Daily,
                        title: "Daily token budget",
                        group: None,
                        duration: 86_400.0,
                        resets_in: Some(25_200.0),
                        used_fraction: 0.86,
                        is_disabled: false,
                        note: None,
                        tokens: Some(TokenTally::new(1_200_000, 2_400_000, 38_000_000, 700_000)),
                        tokens_left: Some(700_000),
                        reading: ReadingState::Current,
                        follows_calendar_month: false,
                        tokens_left_is_exact: true,
                    },
                ],
                manual_specs: vec![],
                template_id: None,
            },
            // 12. Cursor (template manual agent with calendar month reset)
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000013"),
                kind: ProviderKind::Manual,
                name: Some("Cursor"),
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: None,
                facts: vec![],
                windows: cursor_manual.iter().map(manual_window_spec).collect(),
                manual_specs: cursor_manual,
                template_id: Some("cursor"),
            },
            // 13. Custom Agent
            DemoAccountSpec {
                id: fixed_uuid("CA5E0000-0000-4000-8000-000000000007"),
                kind: ProviderKind::Manual,
                name: None,
                is_enabled: true,
                behavior: DemoBehavior::Live,
                plan_name: None,
                facts: vec![],
                windows: custom_manual.iter().map(manual_window_spec).collect(),
                manual_specs: custom_manual,
                template_id: None,
            },
        ]
    }

    pub fn windows_for(spec: &DemoAccountSpec, now: DateTime<Utc>) -> Vec<QuotaWindow> {
        if !spec.manual_specs.is_empty() {
            return spec
                .manual_specs
                .iter()
                .map(|m| {
                    let entered = m.used_fraction.is_some();
                    let resets_at = if entered {
                        Some(now + Duration::seconds(m.resets_in.round() as i64))
                    } else {
                        None
                    };
                    let duration = if m.follows_calendar_month && entered {
                        let mw = ManualWindow {
                            id: m.id,
                            title: m.title.to_string(),
                            kind: m.kind,
                            period_seconds: m.period,
                            anchor: resets_at.unwrap_or(now),
                            used_percent: m.used_fraction.unwrap_or(0.0) * 100.0,
                            used_updated_at: now,
                            follows_calendar_month: true,
                            schedule_is_placeholder: false,
                        };
                        mw.period_length(now)
                    } else {
                        m.period
                    };
                    let mut w = QuotaWindow::new(
                        format!(
                            "manual:{}",
                            m.id.hyphenated().encode_upper(&mut Uuid::encode_buffer())
                        ),
                        m.kind,
                        m.title,
                        m.used_fraction.unwrap_or(0.0),
                    );
                    w.resets_at = resets_at;
                    w.duration = Some(duration);
                    if !entered {
                        w.reading = ReadingState::Missing;
                        w.used_fraction = 0.0;
                        w.note = Some(WindowNotes::NOT_ENTERED.to_string());
                    }
                    w
                })
                .collect();
        }

        spec.windows
            .iter()
            .map(|wspec| {
                let mut w =
                    QuotaWindow::new(wspec.id, wspec.kind, wspec.title, wspec.used_fraction);
                w.group = wspec.group.map(str::to_string);
                w.resets_at = wspec
                    .resets_in
                    .map(|s| now + Duration::seconds(s.round() as i64));
                w.duration = Some(wspec.duration);
                w.is_disabled = wspec.is_disabled;
                w.note = wspec.note.map(str::to_string);
                w.tokens_used = wspec.tokens.map(TokenTally::fresh);
                w.token_breakdown = wspec.tokens;
                w.estimated_tokens_left = wspec
                    .tokens_left
                    .or_else(|| TokenEstimate::tokens_left(w.tokens_used, wspec.used_fraction));
                w.tokens_left_is_exact = wspec.tokens_left_is_exact;
                w.reading = wspec.reading;
                if w.reading != ReadingState::Current {
                    w.used_fraction = 0.0;
                }
                w
            })
            .collect()
    }

    pub fn manual_windows_for(spec: &DemoAccountSpec, now: DateTime<Utc>) -> Vec<ManualWindow> {
        spec.manual_specs
            .iter()
            .map(|m| ManualWindow {
                id: m.id,
                title: m.title.to_string(),
                kind: m.kind,
                period_seconds: m.period,
                anchor: now + Duration::seconds(m.resets_in.round() as i64),
                used_percent: m.used_fraction.unwrap_or(0.0) * 100.0,
                used_updated_at: if m.used_fraction.is_none() {
                    ManualWindow::never_entered()
                } else {
                    now - Duration::seconds(1_200)
                },
                follows_calendar_month: m.follows_calendar_month,
                schedule_is_placeholder: m.used_fraction.is_none(),
            })
            .collect()
    }
}

/// Synthetic usage history generator matching macOS `DemoHistory`.
pub struct DemoHistory;

impl DemoHistory {
    const SAMPLES_PER_WINDOW: usize = 120;
    const CURVE_EXPONENT: f64 = 1.4;

    pub fn points(spec: &DemoAccountSpec, now: DateTime<Utc>) -> Vec<HistoryPoint> {
        let end = now - Duration::seconds(spec.reading_age_secs().round() as i64);
        let windows = DemoCatalog::windows_for(spec, now);
        let mut points = Vec::new();
        for w in windows {
            if w.is_disabled || w.reading != ReadingState::Current {
                continue;
            }
            let (Some(resets_at), Some(duration)) = (w.resets_at, w.duration) else {
                continue;
            };
            let start = resets_at - Duration::seconds(duration.round() as i64);
            let span = (end - start).num_milliseconds() as f64 / 1000.0;
            if span <= 0.0 {
                continue;
            }
            for idx in 0..Self::SAMPLES_PER_WINDOW {
                let progress = (idx as f64) / ((Self::SAMPLES_PER_WINDOW - 1) as f64);
                let ts = start + Duration::milliseconds((span * progress * 1000.0).round() as i64);
                points.push(HistoryPoint::new(
                    w.id.clone(),
                    ts,
                    w.used_fraction * progress.powf(Self::CURVE_EXPONENT),
                    Some(resets_at),
                ));
            }
        }
        points.sort_by_key(|p| p.timestamp);
        points
    }
}

/// Complete demo dataset builder matching macOS `DemoData`.
pub struct DemoData;

impl DemoData {
    pub fn accounts(now: DateTime<Utc>) -> Vec<AgentAccount> {
        let created_at = now - Duration::days(30);
        DemoCatalog::accounts()
            .into_iter()
            .enumerate()
            .map(|(index, demo)| {
                let mut settings = BTreeMap::new();
                if let Some(tid) = demo.template_id {
                    settings.insert(ProviderSettingKey::TEMPLATE_ID.to_string(), tid.to_string());
                }
                AgentAccount {
                    id: demo.id,
                    name: demo
                        .name
                        .unwrap_or_else(|| ProviderCatalog::descriptor(demo.kind).display_name)
                        .to_string(),
                    provider: demo.kind,
                    symbol_name: None,
                    tint_hex: None,
                    is_enabled: demo.is_enabled,
                    notes: String::new(),
                    settings,
                    manual_windows: DemoCatalog::manual_windows_for(&demo, now),
                    created_at,
                    sort_index: index as i32,
                }
            })
            .collect()
    }

    pub fn history(now: DateTime<Utc>) -> BTreeMap<Uuid, Vec<HistoryPoint>> {
        let mut out = BTreeMap::new();
        for spec in DemoCatalog::accounts() {
            let pts = DemoHistory::points(&spec, now);
            if !pts.is_empty() {
                out.insert(spec.id, pts);
            }
        }
        out
    }

    /// Evaluates one demo account's refresh result (reading or error).
    pub fn evaluate(
        spec: &DemoAccountSpec,
        now: DateTime<Utc>,
    ) -> Result<ProviderReading, ProviderError> {
        match spec.behavior {
            DemoBehavior::Live => Ok(ProviderReading {
                windows: DemoCatalog::windows_for(spec, now),
                plan_name: spec.plan_name.map(str::to_string),
                account_label: None,
                facts: spec.facts.clone(),
                source: SnapshotSource::Demo,
                data_as_of: None,
            }),
            DemoBehavior::Cached { age_secs } => Ok(ProviderReading {
                windows: DemoCatalog::windows_for(spec, now),
                plan_name: spec.plan_name.map(str::to_string),
                account_label: None,
                facts: spec.facts.clone(),
                source: SnapshotSource::Demo,
                data_as_of: Some(now - Duration::seconds(age_secs.round() as i64)),
            }),
            DemoBehavior::SignedOut => Err(ProviderError::NeedsAuthentication(
                ProviderCatalog::descriptor(spec.kind)
                    .sign_in_hint
                    .to_string(),
            )),
            DemoBehavior::Unreachable { .. } => Err(ProviderError::Network(
                "Could not reach the provider right now.".to_string(),
            )),
        }
    }

    /// Snapshots for all 13 demo agents at `now` (including cached/stale windows for unreachable & paused agents).
    pub fn snapshots(now: DateTime<Utc>) -> BTreeMap<Uuid, UsageSnapshot> {
        let mut out = BTreeMap::new();
        for spec in DemoCatalog::accounts() {
            let age = Duration::seconds(spec.reading_age_secs().round() as i64);
            let reading_time = now - age;
            let snap = match spec.behavior {
                DemoBehavior::Live if !spec.is_enabled => UsageSnapshot {
                    account_id: spec.id,
                    fetched_at: reading_time,
                    last_success_at: Some(reading_time),
                    data_as_of: None,
                    status: SnapshotStatus::Ok,
                    source: SnapshotSource::Demo,
                    plan_name: spec.plan_name.map(str::to_string),
                    account_label: None,
                    windows: DemoCatalog::windows_for(&spec, now),
                    facts: spec.facts.clone(),
                },
                DemoBehavior::Live => UsageSnapshot {
                    account_id: spec.id,
                    fetched_at: now,
                    last_success_at: Some(now),
                    data_as_of: None,
                    status: SnapshotStatus::Ok,
                    source: SnapshotSource::Demo,
                    plan_name: spec.plan_name.map(str::to_string),
                    account_label: None,
                    windows: DemoCatalog::windows_for(&spec, now),
                    facts: spec.facts.clone(),
                },
                DemoBehavior::Cached { .. } => UsageSnapshot {
                    account_id: spec.id,
                    fetched_at: now,
                    last_success_at: Some(now),
                    data_as_of: Some(reading_time),
                    status: SnapshotStatus::Ok,
                    source: SnapshotSource::Demo,
                    plan_name: spec.plan_name.map(str::to_string),
                    account_label: None,
                    windows: DemoCatalog::windows_for(&spec, now),
                    facts: spec.facts.clone(),
                },
                DemoBehavior::SignedOut => UsageSnapshot {
                    account_id: spec.id,
                    fetched_at: now,
                    last_success_at: None,
                    data_as_of: None,
                    status: SnapshotStatus::NeedsAuthentication(
                        ProviderCatalog::descriptor(spec.kind)
                            .sign_in_hint
                            .to_string(),
                    ),
                    source: SnapshotSource::Demo,
                    plan_name: spec.plan_name.map(str::to_string),
                    account_label: None,
                    windows: vec![],
                    facts: vec![],
                },
                DemoBehavior::Unreachable { .. } => UsageSnapshot {
                    account_id: spec.id,
                    fetched_at: now,
                    last_success_at: Some(reading_time),
                    data_as_of: None,
                    status: SnapshotStatus::Failed(
                        "Could not reach the provider right now.".to_string(),
                    ),
                    source: SnapshotSource::Demo,
                    plan_name: spec.plan_name.map(str::to_string),
                    account_label: None,
                    windows: DemoCatalog::windows_for(&spec, now),
                    facts: spec.facts.clone(),
                },
            };
            out.insert(spec.id, snap);
        }
        out
    }
}

/// Complete self-contained demo bundle.
#[derive(Debug, Clone)]
pub struct DemoEnvironment {
    pub now: DateTime<Utc>,
    pub accounts: Vec<AgentAccount>,
    pub snapshots: BTreeMap<Uuid, UsageSnapshot>,
    pub history: BTreeMap<Uuid, Vec<HistoryPoint>>,
}

impl DemoEnvironment {
    pub fn build(now: DateTime<Utc>) -> Self {
        Self {
            now,
            accounts: DemoData::accounts(now),
            snapshots: DemoData::snapshots(now),
            history: DemoData::history(now),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn demo_environment_has_exact_13_agents_and_special_states() {
        let env = DemoEnvironment::build(Utc::now());
        assert_eq!(env.accounts.len(), 13);
        assert_eq!(env.snapshots.len(), 13);

        // Paused agent
        assert!(env
            .accounts
            .iter()
            .any(|a| !a.is_enabled && a.name == "Grok Build — Personal"));
        // Failed refresh keeping previous windows
        let codex_team = env
            .accounts
            .iter()
            .find(|a| a.name == "Codex — Team account")
            .unwrap();
        let snap = env.snapshots.get(&codex_team.id).unwrap();
        assert!(matches!(snap.status, SnapshotStatus::Failed(_)));
        assert_eq!(snap.windows.len(), 2);

        // Not-entered window on Gemini app
        let gemini = env
            .accounts
            .iter()
            .find(|a| a.provider == ProviderKind::GeminiApp)
            .unwrap();
        let gsnap = env.snapshots.get(&gemini.id).unwrap();
        assert!(gsnap
            .windows
            .iter()
            .any(|w| w.reading == ReadingState::Missing));
    }
}
