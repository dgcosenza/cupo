//! Provider probe runner, token-log runner, offline scan runner, and text/JSON formatters
//! matching macOS `ProbeFormatter`, `ProbeTokenFormatter`, and `ProbeScanFormatter`.

use std::time::Instant;

use chrono::{DateTime, Duration, Utc};
use serde_json::{json, Value};

use cupo_core::catalog::{AgentTemplateCatalog, ProviderCatalog};
use cupo_core::demo::{DemoCatalog, DemoData};
use cupo_core::models::{
    AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading, QuotaWindow,
    TokenTally,
};
use cupo_core::presentation::{
    CountdownFormatter, CountdownStyle, PercentFormatter, ResetInstant, TokenFormatter,
};
use cupo_core::redactor::SecretRedactor;
use cupo_core::storage::InMemoryAppStorage;
use cupo_core::tokens::{TokenCountResult, TokenLedger, TokenLogRegistry};
use cupo_providers::{ProviderEnv, ProviderRegistry, TemplateDetector};

pub struct ProbeEntry {
    pub kind: ProviderKind,
    pub name: String,
    pub detection: DetectionResult,
    pub outcome: Result<ProviderReading, ProviderError>,
}

pub async fn run_probe(
    kinds: &[ProviderKind],
    registry: &ProviderRegistry,
    env: &ProviderEnv,
) -> Vec<ProbeEntry> {
    let mut entries = Vec::with_capacity(kinds.len());
    for &kind in kinds {
        let desc = ProviderCatalog::descriptor(kind);
        if let Some(provider) = registry.provider(kind) {
            let detection = provider.detect(env).await;
            let account = AgentAccount::new(desc.display_name, kind);
            let outcome = provider.fetch_usage(&account, env).await;
            entries.push(ProbeEntry {
                kind,
                name: desc.display_name.to_string(),
                detection,
                outcome,
            });
        } else {
            let msg = "No reader is registered for this provider kind.";
            entries.push(ProbeEntry {
                kind,
                name: desc.display_name.to_string(),
                detection: DetectionResult::not_found(msg),
                outcome: Err(ProviderError::Unavailable(msg.to_string())),
            });
        }
    }
    entries
}

pub fn run_demo_probe(kinds: Option<&[ProviderKind]>, now: DateTime<Utc>) -> Vec<ProbeEntry> {
    DemoCatalog::accounts()
        .into_iter()
        .filter(|spec| kinds.is_none_or(|list| list.contains(&spec.kind)))
        .map(|spec| {
            let name = spec
                .name
                .unwrap_or_else(|| ProviderCatalog::descriptor(spec.kind).display_name)
                .to_string();
            let outcome = DemoData::evaluate(&spec, now);
            let detection = if outcome.is_ok() {
                DetectionResult::found("Demo mode — synthetic reading.")
            } else {
                DetectionResult::found("Demo mode — synthetic error state.")
            };
            ProbeEntry {
                kind: spec.kind,
                name,
                detection,
                outcome,
            }
        })
        .collect()
}

pub fn format_probe_text(entries: &[ProbeEntry], now: DateTime<Utc>, show_account: bool) -> String {
    if entries.is_empty() {
        return String::new();
    }
    let blocks: Vec<String> = entries
        .iter()
        .map(|entry| {
            let mut lines = vec![format!("{} ({})", entry.name, entry.kind.raw_value())];
            let verdict = if entry.detection.is_detected {
                "yes"
            } else {
                "no"
            };
            lines.push(format!(
                "  Detected: {verdict}. {}",
                entry.detection.summary
            ));
            if show_account {
                let label = entry
                    .outcome
                    .as_ref()
                    .ok()
                    .and_then(|r| r.account_label.as_deref())
                    .unwrap_or("not reported");
                lines.push(format!("  Account: {label}"));
            }
            match &entry.outcome {
                Err(err) => {
                    lines.push(format!("  Error: {}", err.case_name()));
                    lines.push(format!("  Message: {}", err.message()));
                }
                Ok(reading) => {
                    lines.push(format!(
                        "  Plan: {}",
                        reading.plan_name.as_deref().unwrap_or("not reported")
                    ));
                    lines.push(format!("  Source: {}", reading.source.raw_value()));
                    if let Some(as_of) = reading.data_as_of {
                        lines.push(format!(
                            "  Data as of: {}",
                            as_of.to_rfc3339_opts(chrono::SecondsFormat::Secs, true)
                        ));
                    }
                    if reading.windows.is_empty() {
                        lines.push("  Windows: none".to_string());
                    } else {
                        lines.push("  Windows:".to_string());
                        for w in &reading.windows {
                            lines.push(format!("    {}", format_window_text(w, now)));
                        }
                    }
                    if reading.facts.is_empty() {
                        lines.push("  Facts: none".to_string());
                    } else {
                        lines.push("  Facts:".to_string());
                        for f in &reading.facts {
                            lines.push(format!("    {}: {}", f.label, f.value));
                        }
                    }
                }
            }
            lines.join("\n")
        })
        .collect();
    SecretRedactor::redact(&(blocks.join("\n\n") + "\n"))
}

fn format_window_text(window: &QuotaWindow, now: DateTime<Utc>) -> String {
    let title = match &window.group {
        Some(g) => format!("[{g}] {}", window.title),
        None => window.title.clone(),
    };
    let mut parts = vec![title];
    if window.has_current_reading() {
        parts.push(format!(
            "used {}",
            PercentFormatter::percent(window.used_fraction)
        ));
        parts.push(format!(
            "left {}",
            PercentFormatter::percent(window.remaining_fraction())
        ));
    } else {
        parts.push(format!("reading {}", window.reading.raw_value()));
    }
    if let Some(resets_at) = window.resets_at {
        let rounded = ResetInstant::rounded(resets_at);
        parts.push(format!(
            "resets {} ({})",
            rounded.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
            CountdownFormatter::format(now, rounded, CountdownStyle::Compact)
        ));
    } else {
        parts.push("reset unknown".to_string());
    }
    if let Some(used) = window.tokens_used {
        parts.push(format!("tokens used {}", TokenFormatter::format(used)));
    }
    if let Some(left) = window.estimated_tokens_left {
        if window.tokens_left_is_exact {
            parts.push(format!(
                "{} tokens left (exact)",
                TokenFormatter::format(left)
            ));
        } else {
            parts.push(format!("≈ {} tokens left", TokenFormatter::format(left)));
        }
    }
    if let Some(note) = &window.note {
        parts.push(note.clone());
    }
    parts.join(" | ")
}

pub fn format_probe_json(entries: &[ProbeEntry], show_account: bool) -> String {
    let items: Vec<Value> = entries
        .iter()
        .map(|entry| {
            let mut obj = serde_json::Map::new();
            obj.insert("kind".into(), json!(entry.kind.raw_value()));
            obj.insert("name".into(), json!(entry.name));
            obj.insert("detected".into(), json!(entry.detection.is_detected));
            obj.insert("detection".into(), json!(entry.detection.summary));

            match &entry.outcome {
                Err(err) => {
                    obj.insert(
                        "error".into(),
                        json!({ "case": err.case_name(), "message": err.message() }),
                    );
                    obj.insert("plan".into(), Value::Null);
                    obj.insert("source".into(), Value::Null);
                    obj.insert("dataAsOf".into(), Value::Null);
                    obj.insert("windows".into(), json!([]));
                    obj.insert("facts".into(), json!([]));
                    if show_account {
                        obj.insert("accountLabel".into(), Value::Null);
                    }
                }
                Ok(reading) => {
                    obj.insert("error".into(), Value::Null);
                    obj.insert("plan".into(), json!(reading.plan_name));
                    obj.insert("source".into(), json!(reading.source.raw_value()));
                    obj.insert(
                        "dataAsOf".into(),
                        json!(reading
                            .data_as_of
                            .map(|d| d.to_rfc3339_opts(chrono::SecondsFormat::Millis, true))),
                    );
                    let windows: Vec<Value> = reading
                        .windows
                        .iter()
                        .map(|w| {
                            json!({
                                "id": w.id,
                                "kind": w.kind.raw_value(),
                                "title": w.title,
                                "group": w.group,
                                "usedFraction": w.used_fraction,
                                "remainingFraction": if w.has_current_reading() { Some(w.remaining_fraction()) } else { None },
                                "resetsAt": w.resets_at.map(|d| d.to_rfc3339_opts(chrono::SecondsFormat::Millis, true)),
                                "duration": w.duration,
                                "isDisabled": w.is_disabled,
                                "reading": w.reading.raw_value(),
                                "tokensUsed": w.tokens_used,
                                "estimatedTokensLeft": w.estimated_tokens_left,
                                "tokensLeftIsExact": w.tokens_left_is_exact,
                                "note": w.note,
                            })
                        })
                        .collect();
                    let facts: Vec<Value> = reading
                        .facts
                        .iter()
                        .map(|f| json!({ "label": f.label, "value": f.value }))
                        .collect();
                    obj.insert("windows".into(), Value::Array(windows));
                    obj.insert("facts".into(), Value::Array(facts));
                    if show_account {
                        obj.insert("accountLabel".into(), json!(reading.account_label));
                    }
                }
            }
            Value::Object(obj)
        })
        .collect();
    let raw = serde_json::to_string_pretty(&items).unwrap_or_else(|_| "[]".to_string());
    SecretRedactor::redact(&(raw + "\n"))
}

// MARK: - Scan

pub async fn run_scan(registry: &ProviderRegistry, env: &ProviderEnv, json_out: bool) -> String {
    let kinds: Vec<ProviderKind> = ProviderKind::ALL
        .iter()
        .copied()
        .filter(|&k| k != ProviderKind::Manual)
        .collect();

    let mut set = tokio::task::JoinSet::new();
    for (idx, kind) in kinds.iter().copied().enumerate() {
        let provider = registry.provider(kind);
        let env_clone = env.clone();
        set.spawn(async move {
            let desc = ProviderCatalog::descriptor(kind);
            let detection = if let Some(provider) = provider {
                provider.detect(&env_clone).await
            } else {
                DetectionResult::not_found("No reader is registered for this provider kind.")
            };
            (idx, kind, desc.display_name, detection)
        });
    }

    let mut indexed = Vec::with_capacity(kinds.len());
    while let Some(res) = set.join_next().await {
        if let Ok(item) = res {
            indexed.push(item);
        }
    }
    indexed.sort_by_key(|(idx, _, _, _)| *idx);
    let automatic: Vec<(ProviderKind, &'static str, DetectionResult)> = indexed
        .into_iter()
        .map(|(_, k, name, d)| (k, name, d))
        .collect();

    let mut by_hand = Vec::new();
    for template in AgentTemplateCatalog::all() {
        let det = TemplateDetector::detect(template, env);
        if det.is_detected {
            by_hand.push((template.id, template.display_name, det));
        }
    }

    if json_out {
        let auto_json: Vec<Value> = automatic
            .iter()
            .map(|(k, name, d)| {
                json!({
                    "kind": k.raw_value(),
                    "template": Value::Null,
                    "name": name,
                    "detected": d.is_detected,
                    "detection": d.summary,
                })
            })
            .collect();
        let hand_json: Vec<Value> = by_hand
            .iter()
            .map(|(id, name, d)| {
                json!({
                    "kind": Value::Null,
                    "template": id,
                    "name": name,
                    "detected": d.is_detected,
                    "detection": d.summary,
                })
            })
            .collect();
        let root = json!({
            "readAutomatically": auto_json,
            "trackedByHand": hand_json,
        });
        let raw = serde_json::to_string_pretty(&root).unwrap_or_else(|_| "{}".into());
        return SecretRedactor::redact(&(raw + "\n"));
    }

    let auto_blocks: Vec<String> = automatic
        .iter()
        .map(|(k, name, d)| {
            let v = if d.is_detected { "yes" } else { "no" };
            format!("{name} ({})\n  Detected: {v}. {}", k.raw_value(), d.summary)
        })
        .collect();
    let hand_blocks: Vec<String> = by_hand
        .iter()
        .map(|(id, name, d)| {
            let v = if d.is_detected { "yes" } else { "no" };
            format!("{name} ({id})\n  Detected: {v}. {}", d.summary)
        })
        .collect();
    let hand_body = if hand_blocks.is_empty() {
        "No agent tracked by hand was found on this machine.".to_string()
    } else {
        hand_blocks.join("\n\n")
    };
    let text = format!(
        "Read automatically\n\n{}\n\nTracked by hand\n\n{}\n",
        auto_blocks.join("\n\n"),
        hand_body
    );
    SecretRedactor::redact(&text)
}

// MARK: - Tokens

const TOKEN_WINDOWS: &[(&str, &str, i64)] = &[
    ("Last 5 hours", "5h", 5 * 3600),
    ("Last 24 hours", "24h", 24 * 3600),
    ("Last 7 days", "7d", 7 * 24 * 3600),
];

pub fn run_tokens(
    kinds: &[ProviderKind],
    registry: &TokenLogRegistry,
    env: &ProviderEnv,
    json_out: bool,
) -> String {
    const MAX_CALLS: usize = 32;
    let now = env.now();
    let intervals: Vec<(DateTime<Utc>, DateTime<Utc>)> = TOKEN_WINDOWS
        .iter()
        .map(|&(_, _, secs)| (now - Duration::seconds(secs), now))
        .collect();
    let earliest = intervals.iter().map(|(s, _)| *s).min().unwrap_or(now);

    struct Entry {
        kind: ProviderKind,
        name: String,
        status: &'static str,
        log_files: usize,
        calls: usize,
        seconds: f64,
        tallies: Vec<TokenTally>,
    }

    let mut entries = Vec::new();
    for &kind in kinds {
        let desc = ProviderCatalog::descriptor(kind);
        let Some(reader) = registry.reader(kind) else {
            continue;
        };
        let account = AgentAccount::new(desc.display_name, kind);
        let files_count = reader.log_files(&account, &env.home_dir, earliest).len();
        let ledger = TokenLedger::new(InMemoryAppStorage::new(), env.home_dir.clone());
        let start = Instant::now();
        let mut calls = 0usize;
        let mut status = "incomplete";
        let mut tallies = Vec::new();

        while calls < MAX_CALLS {
            calls += 1;
            match ledger.count(&account, reader, &intervals, now) {
                TokenCountResult::Ready(t) => {
                    status = "complete";
                    tallies = t;
                    break;
                }
                TokenCountResult::Unavailable => {
                    status = "noReadableLogs";
                    break;
                }
                TokenCountResult::Backlog => continue,
            }
        }
        entries.push(Entry {
            kind,
            name: desc.display_name.to_string(),
            status,
            log_files: files_count,
            calls,
            seconds: start.elapsed().as_secs_f64(),
            tallies,
        });
    }

    if json_out {
        let items: Vec<Value> = entries
            .iter()
            .map(|e| {
                let ivs: Vec<Value> = if e.status == "complete" {
                    TOKEN_WINDOWS
                        .iter()
                        .zip(e.tallies.iter())
                        .map(|(&(_, jname, _), t)| {
                            json!({
                                "interval": jname,
                                "input": t.input,
                                "output": t.output,
                                "cacheRead": t.cache_read,
                                "cacheWrite": t.cache_write,
                                "total": t.total(),
                            })
                        })
                        .collect()
                } else {
                    vec![]
                };
                json!({
                    "kind": e.kind.raw_value(),
                    "name": e.name,
                    "status": e.status,
                    "logFiles": e.log_files,
                    "calls": e.calls,
                    "seconds": (e.seconds * 100.0).round() / 100.0,
                    "intervals": ivs,
                })
            })
            .collect();
        let raw = serde_json::to_string_pretty(&items).unwrap_or_else(|_| "[]".into());
        return SecretRedactor::redact(&(raw + "\n"));
    }

    let blocks: Vec<String> = entries
        .iter()
        .map(|e| {
            let mut lines = vec![
                format!("{} ({})", e.name, e.kind.raw_value()),
                format!("  Log files considered: {}", e.log_files),
                format!("  Calls: {}, time: {:.2} s", e.calls, e.seconds),
            ];
            match e.status {
                "complete" => {
                    for (&(label, _, _), tally) in TOKEN_WINDOWS.iter().zip(e.tallies.iter()) {
                        lines.push(format!("  {label}"));
                        lines.push(format!(
                            "    Input: {} ({})",
                            tally.input,
                            TokenFormatter::format(tally.input)
                        ));
                        lines.push(format!(
                            "    Output: {} ({})",
                            tally.output,
                            TokenFormatter::format(tally.output)
                        ));
                        lines.push(format!(
                            "    Cache read: {} ({})",
                            tally.cache_read,
                            TokenFormatter::format(tally.cache_read)
                        ));
                        lines.push(format!(
                            "    Cache write: {} ({})",
                            tally.cache_write,
                            TokenFormatter::format(tally.cache_write)
                        ));
                        lines.push(format!(
                            "    Total: {} ({})",
                            tally.total(),
                            TokenFormatter::format(tally.total())
                        ));
                    }
                }
                "noReadableLogs" => lines.push("  No readable log files.".into()),
                _ => lines.push(format!(
                    "  The count did not finish after {MAX_CALLS} calls. No figures are shown."
                )),
            }
            lines.join("\n")
        })
        .collect();
    if blocks.is_empty() {
        String::new()
    } else {
        SecretRedactor::redact(&(blocks.join("\n\n") + "\n"))
    }
}
