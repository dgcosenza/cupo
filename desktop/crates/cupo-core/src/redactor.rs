//! Credential redaction and sanitized bug-report formatting.

use std::sync::OnceLock;

use chrono::{DateTime, Utc};
use regex::Regex;

use crate::models::{AgentAccount, UsageSnapshot};
use crate::presentation::PercentFormatter;

/// Removes credential-shaped values from text before it leaves the app.
/// Mirrors `Sources/CupoCore/Infrastructure/SecretRedactor.swift` 1:1.
pub struct SecretRedactor;

struct RedactRule {
    regex: Regex,
    replacement: &'static str,
}

impl SecretRedactor {
    pub const MASK: &'static str = "[REDACTED]";

    fn rules() -> &'static [RedactRule] {
        static RULES: OnceLock<Vec<RedactRule>> = OnceLock::new();
        RULES.get_or_init(|| {
            let specs: &[(&str, &str)] = &[
                (r"(?i)(\bBearer\s+)([A-Za-z0-9._~+/:=-]{6,})", "${1}[REDACTED]"),
                (
                    r#"(?i)(\bAuthorization["']?\s*:\s*["']?)(?:(?:Bearer|Basic|Token|Digest|MAC)[ \t]+)?[^\s"',;]+"#,
                    "${1}[REDACTED]",
                ),
                (r"(?i)\bsk-(?:or-v1-|ant-)?[A-Za-z0-9_-]{4,}", "[REDACTED]"),
                (r"(?i)\bdca:[A-Za-z0-9._~+/:=-]{6,}", "[REDACTED]"),
                (r"(?i)\bLLM_[A-Za-z0-9._~+/=-]{6,}", "[REDACTED]"),
                (r"(?i)\bgh[pous]_[A-Za-z0-9]{8,}", "[REDACTED]"),
                (r"(?i)\bgithub_pat_[A-Za-z0-9_]{8,}", "[REDACTED]"),
                (r"(?i)\bxai-[A-Za-z0-9_-]{8,}", "[REDACTED]"),
                (r"(?i)\bya29\.[A-Za-z0-9_-]{8,}", "[REDACTED]"),
                (r"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", "[REDACTED]"),
                (
                    r#"(?i)([?&](?:access_token|refresh_token|client_secret|api_key|apikey|token|key)=)([^&\s"']+)"#,
                    "${1}[REDACTED]",
                ),
            ];
            specs
                .iter()
                .map(|(pattern, replacement)| RedactRule {
                    regex: Regex::new(pattern).expect("static SecretRedactor regex must compile"),
                    replacement,
                })
                .collect()
        })
    }

    /// Returns `text` with every credential-shaped value replaced by `[REDACTED]`.
    /// Idempotent.
    pub fn redact(text: &str) -> String {
        let mut out = text.to_string();
        for rule in Self::rules() {
            out = rule.regex.replace_all(&out, rule.replacement).into_owned();
        }
        out
    }
}

/// Builds a sanitized bug-report summary stripping all secrets, account labels, and freeform notes.
pub struct DiagnosticsFormatter;

impl DiagnosticsFormatter {
    pub fn format_report(
        app_version: &str,
        accounts: &[AgentAccount],
        snapshots: &std::collections::BTreeMap<uuid::Uuid, UsageSnapshot>,
        storage_warnings: &[String],
        now: DateTime<Utc>,
    ) -> String {
        let mut lines = Vec::new();
        lines.push(format!("Cupo Diagnostics Report (v{app_version})"));
        lines.push(format!(
            "Generated: {}",
            now.to_rfc3339_opts(chrono::SecondsFormat::Secs, true)
        ));
        lines.push(format!(
            "Platform: {} / {}",
            std::env::consts::OS,
            std::env::consts::ARCH
        ));
        lines.push(format!("Accounts configured: {}", accounts.len()));

        if !storage_warnings.is_empty() {
            lines.push(String::new());
            lines.push("Storage notices:".to_string());
            for warning in storage_warnings {
                lines.push(format!("  - {}", SecretRedactor::redact(warning)));
            }
        }

        lines.push(String::new());
        lines.push("Agents (account labels and user notes omitted):".to_string());
        for (idx, account) in accounts.iter().enumerate() {
            let state = if account.is_enabled {
                "enabled"
            } else {
                "paused"
            };
            lines.push(format!(
                "  #{}: provider={} state={}",
                idx + 1,
                account.provider.raw_value(),
                state
            ));
            if let Some(snap) = snapshots.get(&account.id) {
                let status_str = match snap.status.message() {
                    Some(msg) => format!("error({})", SecretRedactor::redact(msg)),
                    None => "ok".to_string(),
                };
                lines.push(format!(
                    "      source={} status={} plan={} windows={}",
                    snap.source.raw_value(),
                    status_str,
                    snap.plan_name.as_deref().unwrap_or("none"),
                    snap.windows.len()
                ));
                for w in &snap.windows {
                    lines.push(format!(
                        "      - {} ({}): used={} reading={} disabled={}",
                        w.id,
                        w.kind.raw_value(),
                        PercentFormatter::percent(w.used_fraction),
                        w.reading.raw_value(),
                        w.is_disabled
                    ));
                }
            } else {
                lines.push("      snapshot=none".to_string());
            }
        }

        SecretRedactor::redact(&lines.join("\n")) + "\n"
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{ProviderKind, SnapshotSource, SnapshotStatus};
    use std::collections::BTreeMap;

    #[test]
    fn redacts_all_known_credential_patterns_and_is_idempotent() {
        let sample = "Authorization: Bearer sk-ant-api03-secret12345 \
            dca:test_secret_token_999 LLM_test_secret_key_888 \
            ghp_1234567890abcdef xai-secret987654321 \
            ya29.a0AfB_byC123456789 \
            eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123 \
            https://example.com/v1?api_key=supersecret&ok=1";
        let redacted = SecretRedactor::redact(sample);
        assert!(!redacted.contains("sk-ant-api03"));
        assert!(!redacted.contains("test_secret_token_999"));
        assert!(!redacted.contains("test_secret_key_888"));
        assert!(!redacted.contains("ghp_1234567890"));
        assert!(!redacted.contains("xai-secret"));
        assert!(!redacted.contains("ya29."));
        assert!(!redacted.contains("eyJhbGciOiJIUzI1NiJ9"));
        assert!(!redacted.contains("supersecret"));
        assert!(redacted.contains("ok=1"));
        assert_eq!(redacted, SecretRedactor::redact(&redacted));
    }

    #[test]
    fn diagnostics_strips_account_labels_notes_and_secrets() {
        let mut account = AgentAccount::new("Personal Secret Name", ProviderKind::ClaudeCode);
        account.notes = "My private note with sk-ant-12345678".to_string();
        let snap = UsageSnapshot {
            account_id: account.id,
            fetched_at: Utc::now(),
            last_success_at: None,
            data_as_of: None,
            status: SnapshotStatus::Failed("Authorization: Bearer topsecretvalue".into()),
            source: SnapshotSource::LiveApi,
            plan_name: Some("Max".into()),
            account_label: Some("alice@example.com".into()),
            windows: vec![],
            facts: vec![],
        };
        let mut snaps = BTreeMap::new();
        snaps.insert(account.id, snap);
        let report =
            DiagnosticsFormatter::format_report("1.0.0", &[account], &snaps, &[], Utc::now());
        assert!(!report.contains("alice@example.com"));
        assert!(!report.contains("My private note"));
        assert!(!report.contains("Personal Secret Name"));
        assert!(!report.contains("topsecretvalue"));
        assert!(report.contains("[REDACTED]"));
    }
}
