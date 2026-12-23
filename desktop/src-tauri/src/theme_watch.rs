//! Live Omarchy & Daemonarchy theme watcher
//! (`~/.config/daemonarchy/current/theme/` and `~/.config/omarchy/current/theme/`).
//!
//! Polls theme metadata every few seconds on Linux & FreeBSD and emits
//! `cupo://omarchy-theme-changed` to all open windows whenever the active theme switches.

use std::fs;
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

use tauri::AppHandle;

/// Computes a lightweight fingerprint of an Omarchy/Daemonarchy theme directory for change detection.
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

/// Computes a combined fingerprint across all candidate theme directories (Daemonarchy & Omarchy).
pub fn theme_dirs_fingerprint(dirs: &[PathBuf]) -> Option<String> {
    let parts: Vec<String> = dirs
        .iter()
        .filter_map(|d| theme_dir_fingerprint(d))
        .collect();
    if parts.is_empty() {
        None
    } else {
        Some(parts.join("||"))
    }
}

/// Spawns the live Omarchy / Daemonarchy theme watcher on Linux & FreeBSD (safe no-op on macOS/Windows).
pub fn spawn_omarchy_watcher(app: AppHandle) {
    #[cfg(any(target_os = "linux", target_os = "freebsd"))]
    {
        use std::time::Duration;
        use tauri::{Emitter, Manager};

        use cupo_core::omarchy::OmarchyTheme;

        use crate::state::AppEngine;

        tauri::async_runtime::spawn(async move {
            let dirs = OmarchyTheme::candidate_theme_dirs();
            if dirs.is_empty() {
                return;
            }
            let mut last_fp = theme_dirs_fingerprint(&dirs);
            let mut interval = tokio::time::interval(Duration::from_secs(3));
            interval.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
            interval.tick().await;

            loop {
                interval.tick().await;
                let fp = theme_dirs_fingerprint(&dirs);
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
    #[cfg(not(any(target_os = "linux", target_os = "freebsd")))]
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

    #[test]
    fn multi_dir_fingerprint_tracks_daemonarchy_and_omarchy_themes() {
        let tmp = TempDir::new().unwrap();
        let daemonarchy = tmp.path().join("daemonarchy/current/theme");
        let omarchy = tmp.path().join("omarchy/current/theme");
        let dirs = vec![daemonarchy.clone(), omarchy.clone()];
        assert!(theme_dirs_fingerprint(&dirs).is_none());

        fs::create_dir_all(&daemonarchy).unwrap();
        fs::write(
            daemonarchy.join("colors.toml"),
            "background = \"#16161e\"\n",
        )
        .unwrap();
        let fp1 = theme_dirs_fingerprint(&dirs).unwrap();

        fs::write(
            daemonarchy.join("colors.toml"),
            "background = \"#282828\"\naccent = \"#ab2b28\"\n",
        )
        .unwrap();
        let fp2 = theme_dirs_fingerprint(&dirs).unwrap();
        assert_ne!(fp1, fp2);
    }
}
