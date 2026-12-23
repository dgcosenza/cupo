//! Hyprland / Omarchy / CachyOS / FreeBSD Daemonarchy desktop runtime readiness checker (`--hyprland-check`).

use std::fs;
use std::path::PathBuf;

use serde::Serialize;

use cupo_core::ai_rewire::AiRewireBridge;
use cupo_core::omarchy::OmarchyTheme;
use cupo_core::redactor::SecretRedactor;
use cupo_providers::env::{OsProcessRunner, ProcessRunner};

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HyprlandCheckReport {
    pub os: String,
    pub arch: String,
    pub hyprland_active: bool,
    pub hyprland_instance_signature: Option<String>,
    pub wayland_display: Option<String>,
    pub xdg_current_desktop: Option<String>,
    pub xdg_session_type: Option<String>,
    pub gpu_vendors: Vec<String>,
    pub webkit_dmabuf_recommendation: String,
    pub webkit_env_vars: Vec<String>,
    pub dbus_session_bus: bool,
    pub secret_service_tools: Vec<String>,
    pub notification_daemons: Vec<String>,
    pub waybar_installed: bool,
    pub waybar_config_path: Option<String>,
    pub omarchy_theme_detected: bool,
    pub omarchy_theme_name: Option<String>,
    pub ai_rewire_installed: bool,
}

pub fn run_hyprland_check() -> HyprlandCheckReport {
    let env_opt = |k: &str| {
        std::env::var(k)
            .ok()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
    };

    let hyprland_sig = env_opt("HYPRLAND_INSTANCE_SIGNATURE");
    let wayland_display = env_opt("WAYLAND_DISPLAY");
    let desktop = env_opt("XDG_CURRENT_DESKTOP");
    let session_type = env_opt("XDG_SESSION_TYPE");
    let hyprland_active = hyprland_sig.is_some()
        || desktop
            .as_deref()
            .is_some_and(|d| d.to_ascii_lowercase().contains("hyprland"));

    let gpu_vendors = detect_gpu_vendors();
    let has_nvidia = gpu_vendors.iter().any(|v| v == "NVIDIA");
    let (webkit_rec, webkit_env) = if !matches!(std::env::consts::OS, "linux" | "freebsd") {
        (
            format!(
                "Non-Wayland Unix host ({}); WebKitGTK DMA-BUF flags apply on Linux & FreeBSD Wayland/Hyprland.",
                std::env::consts::OS
            ),
            vec![],
        )
    } else if has_nvidia {
        (
            "NVIDIA GPU detected: set WEBKIT_DISABLE_DMABUF_RENDERER=1 to avoid blank/flickering WebKitGTK windows on Hyprland.".to_string(),
            vec!["WEBKIT_DISABLE_DMABUF_RENDERER=1".to_string()],
        )
    } else if !gpu_vendors.is_empty() {
        (
            format!(
                "{} GPU detected: hardware DMA-BUF rendering is supported; fallback to WEBKIT_DISABLE_DMABUF_RENDERER=1 only if artifacts appear.",
                gpu_vendors.join(" + ")
            ),
            vec![],
        )
    } else {
        (
            "No DRM GPU vendor detected; set WEBKIT_DISABLE_DMABUF_RENDERER=1 if running inside a VM or software compositor.".to_string(),
            vec!["WEBKIT_DISABLE_DMABUF_RENDERER=1".to_string()],
        )
    };

    let runner = OsProcessRunner;
    let dbus_session_bus = env_opt("DBUS_SESSION_BUS_ADDRESS").is_some();

    let secret_candidates = [
        "gnome-keyring-daemon",
        "kwalletd6",
        "kwalletd5",
        "keepassxc",
        "secret-tool",
        "oo7-daemon",
    ];
    let secret_service_tools: Vec<String> = secret_candidates
        .iter()
        .filter(|&&cmd| runner.locate(cmd).is_some())
        .map(|&s| s.to_string())
        .collect();

    let notify_candidates = [
        "mako",
        "swaync",
        "dunst",
        "fnott",
        "hyprnotify",
        "notify-send",
    ];
    let notification_daemons: Vec<String> = notify_candidates
        .iter()
        .filter(|&&cmd| runner.locate(cmd).is_some())
        .map(|&s| s.to_string())
        .collect();

    let waybar_installed = runner.locate("waybar").is_some();
    let waybar_config_path = find_waybar_config();

    let omarchy = OmarchyTheme::load_current();
    let omarchy_theme_detected = omarchy.is_some();
    let omarchy_theme_name = omarchy.and_then(|t| t.theme_name);

    let ai_rewire_installed = AiRewireBridge::discover().is_some();

    HyprlandCheckReport {
        os: std::env::consts::OS.to_string(),
        arch: std::env::consts::ARCH.to_string(),
        hyprland_active,
        hyprland_instance_signature: hyprland_sig,
        wayland_display,
        xdg_current_desktop: desktop,
        xdg_session_type: session_type,
        gpu_vendors,
        webkit_dmabuf_recommendation: webkit_rec,
        webkit_env_vars: webkit_env,
        dbus_session_bus,
        secret_service_tools,
        notification_daemons,
        waybar_installed,
        waybar_config_path,
        omarchy_theme_detected,
        omarchy_theme_name,
        ai_rewire_installed,
    }
}

pub fn format_hyprland_report(report: &HyprlandCheckReport, json_out: bool) -> String {
    if json_out {
        let raw = serde_json::to_string_pretty(report).unwrap_or_else(|_| "{}".into());
        return SecretRedactor::redact(&(raw + "\n"));
    }

    let mark = |ok: bool| if ok { "OK" } else { "NO" };
    let lines = vec![
        format!(
            "Cupo Hyprland / Wayland Desktop Readiness ({} / {})",
            report.os, report.arch
        ),
        format!(
            "  [{}] Hyprland active (HYPRLAND_INSTANCE_SIGNATURE={}, XDG_CURRENT_DESKTOP={})",
            mark(report.hyprland_active),
            report
                .hyprland_instance_signature
                .as_deref()
                .unwrap_or("unset"),
            report.xdg_current_desktop.as_deref().unwrap_or("unset")
        ),
        format!(
            "  [{}] Wayland display (WAYLAND_DISPLAY={}, XDG_SESSION_TYPE={})",
            mark(report.wayland_display.is_some()),
            report.wayland_display.as_deref().unwrap_or("unset"),
            report.xdg_session_type.as_deref().unwrap_or("unset")
        ),
        format!(
            "  [INFO] GPU vendors: {}",
            if report.gpu_vendors.is_empty() {
                "none detected".to_string()
            } else {
                report.gpu_vendors.join(", ")
            }
        ),
        format!(
            "  [INFO] WebKitGTK: {}",
            report.webkit_dmabuf_recommendation
        ),
        format!(
            "  [{}] D-Bus Session Bus & Secret Service (tools: {})",
            mark(report.dbus_session_bus && !report.secret_service_tools.is_empty()),
            if report.secret_service_tools.is_empty() {
                "none".to_string()
            } else {
                report.secret_service_tools.join(", ")
            }
        ),
        format!(
            "  [{}] Notification daemon (found: {})",
            mark(!report.notification_daemons.is_empty()),
            if report.notification_daemons.is_empty() {
                "none".to_string()
            } else {
                report.notification_daemons.join(", ")
            }
        ),
        format!(
            "  [{}] Waybar (config: {})",
            mark(report.waybar_installed),
            report.waybar_config_path.as_deref().unwrap_or("not found")
        ),
        format!(
            "  [{}] Omarchy / Daemonarchy theme ({})",
            mark(report.omarchy_theme_detected),
            report
                .omarchy_theme_name
                .as_deref()
                .unwrap_or("not detected")
        ),
        format!("  [{}] ai-rewire CLI", mark(report.ai_rewire_installed)),
    ];
    SecretRedactor::redact(&(lines.join("\n") + "\n"))
}

fn detect_gpu_vendors() -> Vec<String> {
    let mut vendors = Vec::new();
    if let Ok(entries) = fs::read_dir("/sys/class/drm") {
        for entry in entries.flatten() {
            let name = entry.file_name();
            let name_str = name.to_string_lossy();
            if !name_str.starts_with("card") || name_str.contains('-') {
                continue;
            }
            let vendor_path = entry.path().join("device").join("vendor");
            if let Ok(hex) = fs::read_to_string(vendor_path) {
                let label = match hex.trim().to_ascii_lowercase().as_str() {
                    "0x10de" => "NVIDIA",
                    "0x1002" => "AMD",
                    "0x8086" => "Intel",
                    "0x1af4" | "0x1234" => "VirtualGPU",
                    _ => continue,
                };
                if !vendors.iter().any(|v| v == label) {
                    vendors.push(label.to_string());
                }
            }
        }
    } else if std::path::Path::new("/dev/nvidia0").exists() {
        // FreeBSD NVIDIA kernel driver exposes /dev/nvidia0 without Linux sysfs.
        vendors.push("NVIDIA".to_string());
    }
    vendors
}

fn find_waybar_config() -> Option<String> {
    let base = std::env::var("XDG_CONFIG_HOME")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .or_else(|| dirs::home_dir().map(|h| h.join(".config")))?;
    let waybar_dir = base.join("waybar");
    for name in ["config.jsonc", "config.json", "config"] {
        let candidate = waybar_dir.join(name);
        if candidate.is_file() {
            return Some(candidate.to_string_lossy().to_string());
        }
    }
    None
}
