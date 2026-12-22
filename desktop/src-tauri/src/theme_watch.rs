//! Live Omarchy theme watcher (`~/.config/omarchy/current/theme/`).
//!
//! Polls theme metadata every few seconds on Linux and emits `cupo://omarchy-theme-changed`
//! to all open windows whenever the active Omarchy theme switches or updates.

use std::fs;
use std::path::Path;
use std::time::UNIX_EPOCH;

use tauri::AppHandle;

/// Computes a lightweight fingerprint of an Omarchy theme directory for change detection.
pub fn theme_dir_fingerprint(dir: &Path) -> Option<String> {
    if !dir.exists() {
        return None;
    }
    let resolved = fs::canonicalize(dir).unwrap_or_else(|_| dir.to_path_buf());
    let mut parts = vec![resolved.to_string_lossy().to_string()];

    if let Some(parent) = dir.parent() {
        if let Ok(name) = fs::read_to_string(parent.join("theme.name")) {
            parts.push(name.trim().to_string());
        }
    }

    for file in [
        "colors.toml",
        "waybar.css",
        "alacritty.toml",
        "hyprland.conf",
    ] {
        if let Ok(meta) = fs::metadata(dir.join(file)) {
            let mtime = meta
                .modified()
                .ok()
                .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_secs())
                .unwrap_or(0);
            parts.push(format!("{file}:{}:{}", meta.len(), mtime));
        }
    }
    Some(parts.join("|"))
}

/// Spawns the live Omarchy theme watcher on Linux (safe no-op on macOS/Windows).
pub fn spawn_omarchy_watcher(app: AppHandle) {
    #[cfg(target_os = "linux")]
    {
        use std::time::Duration;
        use tauri::{Emitter, Manager};

        use cupo_core::omarchy::OmarchyTheme;

        use crate::state::AppEngine;

        tauri::async_runtime::spawn(async move {
            let Some(dir) = OmarchyTheme::default_theme_dir() else {
                return;
            };
            let mut last_fp = theme_dir_fingerprint(&dir);
            let mut interval = tokio::time::interval(Duration::from_secs(3));
            interval.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
            interval.tick().await;

            loop {
                interval.tick().await;
                let fp = theme_dir_fingerprint(&dir);
                if fp == last_fp {
                    continue;
                }
                last_fp = fp;
                if let Some(theme) = OmarchyTheme::load_current() {
                    if let Some(engine) = app.try_state::<AppEngine>() {
                        engine.set_omarchy_theme(Some(theme.clone())).await;
                    }
                    let _ = app.emit("cupo://omarchy-theme-changed", &theme);
                }
            }
        });
    }
    #[cfg(not(target_os = "linux"))]
    {
        let _ = app;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[test]
    fn fingerprint_detects_theme_file_changes() {
        let tmp = TempDir::new().unwrap();
        let dir = tmp.path().join("theme");
        assert!(theme_dir_fingerprint(&dir).is_none());

        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("colors.toml"), "background = \"#1a1b26\"\n").unwrap();
        let fp1 = theme_dir_fingerprint(&dir).unwrap();

        fs::write(
            dir.join("colors.toml"),
            "background = \"#2e3440\"\naccent = \"#88c0d0\"\n",
        )
        .unwrap();
        let fp2 = theme_dir_fingerprint(&dir).unwrap();
        assert_ne!(fp1, fp2);
    }
}
