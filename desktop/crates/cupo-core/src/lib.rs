//! Core domain models, presentation math, storage, token scanning, notifications,
//! demo environment, Omarchy theme parsing, and AI-Rewire bridge for Cupo.

pub mod ai_rewire;
pub mod backup;
pub mod catalog;
pub mod demo;
pub mod models;
pub mod notifications;
pub mod omarchy;
pub mod presentation;
pub mod redactor;
pub mod settings;
pub mod storage;
pub mod tokens;

pub use ai_rewire::{
    is_valid_skill_name, AiRewireBridge, AiRewireError, AiRewireOutput, AiRewireSharedDraft,
    AiRewireSkillEntry, AiRewireStatusSummary,
};
pub use backup::{BackupBundle, BackupDocument, BackupError, CupoBackup};
pub use catalog::{
    AgentMark, AgentTemplate, AgentTemplateCatalog, ProviderCatalog, ProviderDescriptor,
    ProviderSettingField, ProviderSettingKey, TemplateWindow,
};
pub use demo::{DemoBehavior, DemoCatalog, DemoData, DemoEnvironment, DemoHistory};
pub use models::{
    Account, AgentAccount, DetectionResult, HistoryPoint, ManualWindow, ProviderError,
    ProviderKind, ProviderReading, QuotaWindow, ReadingState, SnapshotSource, SnapshotStatus,
    TokenBreakdown, TokenSample, TokenTally, UsageFact, UsageSample, UsageSnapshot, WindowKind,
};
pub use notifications::{
    NotificationEvaluator, NotificationKind, NotificationPlanner, UsageNotificationEvent,
};
pub use omarchy::{OmarchyTheme, RgbColor};
pub use presentation::{
    CountdownFormatter, CountdownStyle, Forecast, ForecastOutlook, PercentFormatter, ResetInstant,
    Severity, StandardWindow, TokenEstimate, TokenFormatter, TokenSummary, WindowGroup,
    WindowNotes, WindowRanking,
};
pub use redactor::{DiagnosticsFormatter, SecretRedactor};
pub use settings::{
    AppAppearance, AppSettings, ClockFormat, MenuBarStyle, NotificationLedger, TrayMode,
    UsageDisplayMode,
};
pub use storage::{AppStorage, FileAppStorage, InMemoryAppStorage, PersistenceError, Storage};
pub use tokens::{
    ClaudeCodeTokenLog, CodexTokenLog, TokenCountResult, TokenLedger, TokenLedgerDocument,
    TokenLogReader, TokenLogRegistry, TokenScanner,
};
