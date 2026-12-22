//! Cross-platform Open-at-Login management.
//!
//! - Linux: writes or removes `~/.config/autostart/net.fnxlabs.cupo.desktop` (`Exec=cupo --tray`)
//! - Windows: sets or removes `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\Cupo`
//! - macOS: no-op (macOS Swift Cupo manages Login Items via `SMAppService`)
//! - Always disabled in `--demo` mode so preview sessions never mutate user startup entries.

use std::fs;
use std::path::Path;

/// Synchronizes OS startup registration with `enabled` (no-op when `is_demo` is true).
pub fn sync_autostart(enabled: bool, is_demo: bool) -> Result<(), String> {
    if is_demo {
        return Ok(());
    }
    sync_autostart_platform(enabled)
}

#[cfg(target_os = "linux")]
fn sync_autostart_platform(enabled: bool) -> Result<(), String> {
    let dir = linux_autostart_dir()
        .ok_or_else(|| "Could not resolve XDG config directory.".to_string())?;
    sync_linux_desktop_entry(&dir, enabled)
}

#[cfg(target_os = "windows")]
fn sync_autostart_platform(enabled: bool) -> Result<(), String> {
    use winreg::enums::{HKEY_CURRENT_USER, KEY_SET_VALUE};
    use winreg::RegKey;

    let hkcu = RegKey::predef(HKEY_CURRENT_USER);
    let run_key = hkcu
        .open_subkey_with_flags(
            r"Software\Microsoft\Windows\CurrentVersion\Run",
            KEY_SET_VALUE,
        )
        .map_err(|e| format!("Could not open Windows startup registry key: {e}"))?;

    if enabled {
        let exe = std::env::current_exe()
            .map_err(|e| format!("Could not resolve Cupo executable path: {e}"))?;
        let command = format!("\"{}\" --tray", exe.display());
        run_key
            .set_value("Cupo", &command)
            .map_err(|e| format!("Could not register Cupo startup entry: {e}"))?;
    } else {
        match run_key.delete_value("Cupo") {
            Ok(()) => {}
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(e) => return Err(format!("Could not remove Cupo startup entry: {e}")),
        }
    }
    Ok(())
}

#[cfg(not(any(target_os = "linux", target_os = "windows")))]
fn sync_autostart_platform(_enabled: bool) -> Result<(), String> {
    Ok(())
}

#[cfg(target_os = "linux")]
fn linux_autostart_dir() -> Option<std::path::PathBuf> {
    use std::path::PathBuf;
    if let Ok(xdg) = std::env::var("XDG_CONFIG_HOME") {
        let trimmed = xdg.trim();
        if !trimmed.is_empty() {
            return Some(PathBuf::from(trimmed).join("autostart"));
        }
    }
    dirs::config_dir()
        .or_else(|| dirs::home_dir().map(|h| h.join(".config")))
        .map(|base| base.join("autostart"))
}

/// Writes or removes the XDG autostart desktop entry inside `autostart_dir`.
pub fn sync_linux_desktop_entry(autostart_dir: &Path, enabled: bool) -> Result<(), String> {
    let entry_path = autostart_dir.join("net.fnxlabs.cupo.desktop");
    if enabled {
        fs::create_dir_all(autostart_dir)
            .map_err(|e| format!("Could not create autostart directory: {e}"))?;
        let contents = render_linux_autostart_desktop();
        fs::write(&entry_path, contents)
            .map_err(|e| format!("Could not write autostart entry: {e}"))?;
    } else if entry_path.exists() {
        fs::remove_file(&entry_path)
            .map_err(|e| format!("Could not remove autostart entry: {e}"))?;
    }
    Ok(())
}

pub fn render_linux_autostart_desktop() -> String {
    [
        "[Desktop Entry]",
        "Type=Application",
        "Version=1.5",
        "Name=Cupo",
        "Comment=Monitor AI coding agent usage limits and reset windows",
        "Exec=cupo --tray",
        "Icon=net.fnxlabs.cupo",
        "Terminal=false",
        "Categories=Utility;Development;Monitor;",
        "StartupWMClass=net.fnxlabs.cupo",
        "X-GNOME-Autostart-enabled=true",
        "Hidden=false",
        "",
    ]
    .join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[test]
    fn demo_mode_never_modifies_autostart() {
        assert!(sync_autostart(true, true).is_ok());
        assert!(sync_autostart(false, true).is_ok());
    }

    #[test]
    fn linux_desktop_entry_creates_and_removes_cleanly() {
        let tmp = TempDir::new().unwrap();
        let dir = tmp.path().join("autostart");
        let target = dir.join("net.fnxlabs.cupo.desktop");

        sync_linux_desktop_entry(&dir, true).unwrap();
        assert!(target.is_file());
        let body = fs::read_to_string(&target).unwrap();
        assert!(body.contains("Exec=cupo --tray"));
        assert!(body.contains("StartupWMClass=net.fnxlabs.cupo"));

        sync_linux_desktop_entry(&dir, false).unwrap();
        assert!(!target.exists());
    }
}
