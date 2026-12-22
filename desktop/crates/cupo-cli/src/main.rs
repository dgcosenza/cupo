//! `cupo-probe` cross-platform CLI entrypoint.

mod args;
mod hyprland;
mod probe;
mod waybar;

use std::process::ExitCode;

use chrono::Utc;

use cupo_core::ai_rewire::AiRewireBridge;
use cupo_core::catalog::ProviderCatalog;
use cupo_core::demo::DemoEnvironment;
use cupo_core::omarchy::OmarchyTheme;
use cupo_core::redactor::SecretRedactor;
use cupo_core::storage::{AppStorage, FileAppStorage};
use cupo_providers::{LiveProviders, ProviderEnv};

use crate::args::{parse_args, usage_text, Command};
use crate::hyprland::{format_hyprland_report, run_hyprland_check};
use crate::probe::{
    format_probe_json, format_probe_text, run_demo_probe, run_probe, run_scan, run_tokens,
};
use crate::waybar::build_waybar_output;

#[tokio::main]
async fn main() -> ExitCode {
    let raw_args: Vec<String> = std::env::args().skip(1).collect();
    let token_logs = LiveProviders::token_logs();
    let token_kinds = token_logs.kinds();

    match parse_args(&raw_args, &token_kinds) {
        Command::Help => {
            print!("{}", usage_text(&token_kinds));
            ExitCode::SUCCESS
        }
        Command::Invalid(problem) => {
            let msg = SecretRedactor::redact(&format!(
                "cupo-probe: {problem}\n\n{}",
                usage_text(&token_kinds)
            ));
            eprint!("{msg}");
            ExitCode::from(2)
        }
        Command::HyprlandCheck { json } => {
            let report = run_hyprland_check();
            print!("{}", format_hyprland_report(&report, json));
            ExitCode::SUCCESS
        }
        Command::AiRewire(opts) => {
            let Some(bridge) = AiRewireBridge::discover() else {
                if opts.json {
                    println!(
                        "{}",
                        serde_json::json!({
                            "available": false,
                            "status": "Not installed",
                            "sessionCount": 0,
                            "memoryFileCount": 0,
                            "lastRebuiltAt": serde_json::Value::Null
                        })
                    );
                } else {
                    println!("AI-Rewire: Not installed");
                }
                return ExitCode::SUCCESS;
            };
            if opts.run {
                if let Err(err) = bridge.run() {
                    if opts.json {
                        println!(
                            "{}",
                            serde_json::json!({
                                "available": true,
                                "error": err.to_string()
                            })
                        );
                    } else {
                        eprintln!("cupo-probe: {err}");
                    }
                    return ExitCode::from(1);
                }
            }
            let summary = bridge
                .status_json()
                .ok()
                .map(|v| AiRewireBridge::parse_status_json(&v))
                .unwrap_or_default();
            if opts.json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&serde_json::json!({
                        "available": true,
                        "binaryPath": bridge.binary_path().to_string_lossy(),
                        "brainDir": bridge.brain_dir().to_string_lossy(),
                        "sessionCount": summary.session_count,
                        "memoryFileCount": summary.memory_file_count,
                        "lastRebuiltAt": summary.last_rebuilt_at,
                        "status": if opts.run { "Rebuilt" } else { "Ready" }
                    }))
                    .unwrap_or_else(|_| "{}".into())
                );
            } else {
                println!(
                    "AI-Rewire: Ready ({} sessions, {} memory files{})",
                    summary.session_count,
                    summary.memory_file_count,
                    summary
                        .last_rebuilt_at
                        .as_deref()
                        .map(|d| format!(", last run {d}"))
                        .unwrap_or_default()
                );
            }
            ExitCode::SUCCESS
        }
        Command::Waybar(opts) => {
            let now = Utc::now();
            let theme = OmarchyTheme::load_or_fallback();
            let output = if opts.demo {
                let demo = DemoEnvironment::build(now);
                build_waybar_output(
                    &demo.accounts,
                    &demo.snapshots,
                    now,
                    opts.show_used,
                    opts.agent.as_deref(),
                    &theme,
                )
            } else {
                let dir = FileAppStorage::resolve_data_dir(opts.data_dir.as_deref());
                let storage = FileAppStorage::new(dir);
                let accounts = storage.load_accounts().ok().flatten().unwrap_or_default();
                let snapshots = storage.load_snapshots().unwrap_or_default();
                build_waybar_output(
                    &accounts,
                    &snapshots,
                    now,
                    opts.show_used,
                    opts.agent.as_deref(),
                    &theme,
                )
            };
            let line = serde_json::to_string(&output).unwrap_or_else(|_| {
                r#"{"text":"󰚩 --","alt":"offline","tooltip":"Cupo offline","class":"cupo-offline","percentage":0}"#.to_string()
            });
            println!("{line}");
            ExitCode::SUCCESS
        }
        Command::Scan { json } => {
            let env = match ProviderEnv::live() {
                Ok(e) => e,
                Err(e) => {
                    eprintln!("cupo-probe: {}", e.message());
                    return ExitCode::from(1);
                }
            };
            let registry = LiveProviders::registry();
            print!("{}", run_scan(&registry, &env, json).await);
            ExitCode::SUCCESS
        }
        Command::Tokens(opts) => {
            let env = match ProviderEnv::live() {
                Ok(e) => e,
                Err(e) => {
                    eprintln!("cupo-probe: {}", e.message());
                    return ExitCode::from(1);
                }
            };
            let kinds = opts.kinds.unwrap_or_else(|| token_logs.kinds());
            print!("{}", run_tokens(&kinds, &token_logs, &env, opts.json));
            ExitCode::SUCCESS
        }
        Command::Probe(opts) => {
            let now = Utc::now();
            let entries = if opts.demo {
                run_demo_probe(opts.kinds.as_deref(), now)
            } else {
                let env = match ProviderEnv::live() {
                    Ok(e) => e,
                    Err(e) => {
                        eprintln!("cupo-probe: {}", e.message());
                        return ExitCode::from(1);
                    }
                };
                let registry = LiveProviders::registry();
                let kinds = opts.kinds.unwrap_or_else(|| {
                    registry
                        .kinds()
                        .into_iter()
                        .filter(|&k| !ProviderCatalog::descriptor(k).is_manually_tracked)
                        .collect()
                });
                run_probe(&kinds, &registry, &env).await
            };
            let out = if opts.json {
                format_probe_json(&entries, opts.show_account)
            } else {
                format_probe_text(&entries, now, opts.show_account)
            };
            print!("{out}");
            ExitCode::SUCCESS
        }
    }
}
