//! Command-line argument parser for `cupo-probe`.

use std::path::PathBuf;
use std::str::FromStr;

use cupo_core::catalog::ProviderCatalog;
use cupo_core::models::ProviderKind;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProbeOptions {
    pub json: bool,
    pub show_account: bool,
    pub demo: bool,
    pub data_dir: Option<PathBuf>,
    pub kinds: Option<Vec<ProviderKind>>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TokenOptions {
    pub json: bool,
    pub kinds: Option<Vec<ProviderKind>>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WaybarOptions {
    pub demo: bool,
    pub show_used: bool,
    pub agent: Option<String>,
    pub data_dir: Option<PathBuf>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AiRewireCliOptions {
    pub json: bool,
    pub run: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Command {
    Probe(ProbeOptions),
    Tokens(TokenOptions),
    Scan { json: bool },
    Waybar(WaybarOptions),
    HyprlandCheck { json: bool },
    AiRewire(AiRewireCliOptions),
    Help,
    Invalid(String),
}

pub fn parse_args(args: &[String], token_kinds: &[ProviderKind]) -> Command {
    let mut json = false;
    let mut show_account = false;
    let mut demo = false;
    let mut tokens = false;
    let mut scan = false;
    let mut waybar = false;
    let mut show_used = false;
    let mut hyprland_check = false;
    let mut ai_rewire = false;
    let mut ai_rewire_run = false;
    let mut agent: Option<String> = None;
    let mut data_dir: Option<PathBuf> = None;
    let mut kinds: Vec<ProviderKind> = Vec::new();

    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        match arg {
            "-h" | "--help" => return Command::Help,
            "--json" => json = true,
            "--show-account" => show_account = true,
            "--demo" => demo = true,
            "--tokens" => tokens = true,
            "--scan" => scan = true,
            "--waybar" => waybar = true,
            "--show-used" => show_used = true,
            "--hyprland-check" => hyprland_check = true,
            "--ai-rewire" => ai_rewire = true,
            "--run" => ai_rewire_run = true,
            "--agent" => {
                i += 1;
                let Some(val) = args.get(i) else {
                    return Command::Invalid("--agent requires a value.".into());
                };
                agent = Some(val.clone());
            }
            "--data-dir" => {
                i += 1;
                let Some(val) = args.get(i) else {
                    return Command::Invalid("--data-dir requires a path.".into());
                };
                data_dir = Some(PathBuf::from(val));
            }
            other if other.starts_with("--agent=") => {
                let val = &other["--agent=".len()..];
                if val.is_empty() {
                    return Command::Invalid("--agent requires a value.".into());
                }
                agent = Some(val.to_string());
            }
            other if other.starts_with("--data-dir=") => {
                let val = &other["--data-dir=".len()..];
                if val.is_empty() {
                    return Command::Invalid("--data-dir requires a path.".into());
                }
                data_dir = Some(PathBuf::from(val));
            }
            other if other.starts_with('-') => {
                return Command::Invalid(format!("Unknown option \"{other}\"."));
            }
            other => match ProviderKind::from_str(other) {
                Ok(kind) => {
                    if !kinds.contains(&kind) {
                        kinds.push(kind);
                    }
                }
                Err(_) => return Command::Invalid(format!("Unknown provider kind \"{other}\".")),
            },
        }
        i += 1;
    }

    let modes = usize::from(tokens)
        + usize::from(scan)
        + usize::from(waybar)
        + usize::from(hyprland_check)
        + usize::from(ai_rewire);
    if modes > 1 {
        return Command::Invalid(
            "Choose at most one mode among --tokens, --scan, --waybar, --hyprland-check, and --ai-rewire."
                .into(),
        );
    }

    if ai_rewire {
        if !kinds.is_empty() {
            return Command::Invalid("--ai-rewire takes no provider kinds.".into());
        }
        return Command::AiRewire(AiRewireCliOptions {
            json,
            run: ai_rewire_run,
        });
    }

    if ai_rewire_run {
        return Command::Invalid("--run only applies to --ai-rewire.".into());
    }

    if hyprland_check {
        if !kinds.is_empty() {
            return Command::Invalid("--hyprland-check takes no provider kinds.".into());
        }
        return Command::HyprlandCheck { json };
    }

    if waybar {
        if !kinds.is_empty() {
            return Command::Invalid(
                "Use --agent <id> to filter a single agent in --waybar mode.".into(),
            );
        }
        return Command::Waybar(WaybarOptions {
            demo,
            show_used,
            agent,
            data_dir,
        });
    }

    if show_used || agent.is_some() {
        return Command::Invalid("--show-used and --agent only apply to --waybar.".into());
    }

    if scan {
        if show_account {
            return Command::Invalid("--show-account does not apply to --scan.".into());
        }
        if !kinds.is_empty() {
            return Command::Invalid(
                "--scan lists every agent and takes no provider kinds.".into(),
            );
        }
        return Command::Scan { json };
    }

    if tokens {
        if show_account {
            return Command::Invalid("--show-account does not apply to --tokens.".into());
        }
        for k in &kinds {
            if !token_kinds.contains(k) {
                return Command::Invalid(format!(
                    "Cupo reads no token logs for \"{}\".",
                    k.raw_value()
                ));
            }
        }
        return Command::Tokens(TokenOptions {
            json,
            kinds: if kinds.is_empty() { None } else { Some(kinds) },
        });
    }

    Command::Probe(ProbeOptions {
        json,
        show_account,
        demo,
        data_dir,
        kinds: if kinds.is_empty() { None } else { Some(kinds) },
    })
}

pub fn usage_text(token_kinds: &[ProviderKind]) -> String {
    let hand_maintained = ProviderCatalog::all()
        .iter()
        .filter(|d| d.is_manually_tracked)
        .map(|d| d.kind.raw_value())
        .collect::<Vec<_>>()
        .join(", ");
    let tok_list = token_kinds
        .iter()
        .map(|k| k.raw_value())
        .collect::<Vec<_>>()
        .join(", ");
    let all_kinds = ProviderKind::ALL
        .iter()
        .map(|k| k.raw_value())
        .collect::<Vec<_>>()
        .join(", ");

    format!(
        "Usage: cupo-probe [--json] [--show-account] [--demo] [--data-dir <path>] [<provider kind> ...]\n\
         \x20      cupo-probe --tokens [--json] [<provider kind> ...]\n\
         \x20      cupo-probe --scan [--json]\n\
         \x20      cupo-probe --waybar [--demo] [--show-used] [--agent <id>]\n\
         \x20      cupo-probe --hyprland-check [--json]\n\
         \x20      cupo-probe --ai-rewire [--run] [--json]\n\n\
         Checks AI agent quotas on this machine and prints the report.\n\
         With no provider kinds, every provider except hand-maintained ones ({hand_maintained}) is checked.\n\
         With --tokens, counts local session-log tokens for {tok_list} over 5h, 24h, and 7d.\n\
         With --scan, lists auto-read providers and detected hand-tracked templates offline.\n\
         With --waybar, emits Waybar custom-module JSON with Nerd Font glyph and Pango tooltip.\n\
         With --hyprland-check, checks Hyprland/Wayland/GPU/D-Bus/Waybar/Omarchy readiness.\n\n\
         Options:\n\
         \x20 --json             print JSON output\n\
         \x20 --show-account     include provider account label (e.g. email)\n\
         \x20 --demo             use Cupo's deterministic 13-agent demo dataset\n\
         \x20 --data-dir <path>  override Cupo data directory\n\
         \x20 --tokens           count tokens from local session logs\n\
         \x20 --scan             detect installed providers and templates offline\n\
         \x20 --waybar           emit Waybar JSON status block\n\
         \x20 --show-used        show percent used instead of percent left in --waybar\n\
         \x20 --agent <id>       focus one agent (UUID, provider kind, or name) in --waybar\n\
         \x20 --hyprland-check   verify Hyprland / Omarchy / CachyOS desktop readiness\n\
         \x20 --ai-rewire        inspect (or with --run, rebuild) local AI-Rewire shared brain\n\
         \x20 -h, --help         print this help\n\n\
         Provider kinds: {all_kinds}\n"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_all_cli_modes_and_rejects_conflicts() {
        let tok = &[ProviderKind::ClaudeCode, ProviderKind::Codex];
        let to_vec = |s: &[&str]| s.iter().map(|x| (*x).to_string()).collect::<Vec<_>>();

        assert_eq!(
            parse_args(
                &to_vec(&["--demo", "--waybar", "--show-used", "--agent", "codex"]),
                tok
            ),
            Command::Waybar(WaybarOptions {
                demo: true,
                show_used: true,
                agent: Some("codex".into()),
                data_dir: None,
            })
        );
        assert_eq!(
            parse_args(&to_vec(&["--hyprland-check", "--json"]), tok),
            Command::HyprlandCheck { json: true }
        );
        assert_eq!(
            parse_args(&to_vec(&["--ai-rewire", "--run", "--json"]), tok),
            Command::AiRewire(AiRewireCliOptions {
                json: true,
                run: true
            })
        );
        assert_eq!(
            parse_args(&to_vec(&["--scan", "--json"]), tok),
            Command::Scan { json: true }
        );
        assert_eq!(
            parse_args(&to_vec(&["--tokens", "claudeCode"]), tok),
            Command::Tokens(TokenOptions {
                json: false,
                kinds: Some(vec![ProviderKind::ClaudeCode]),
            })
        );
        assert!(matches!(
            parse_args(&to_vec(&["--tokens", "grokBuild"]), tok),
            Command::Invalid(_)
        ));
        assert!(matches!(
            parse_args(&to_vec(&["--scan", "--waybar"]), tok),
            Command::Invalid(_)
        ));
        assert!(matches!(
            parse_args(&to_vec(&["--show-used"]), tok),
            Command::Invalid(_)
        ));
    }
}
