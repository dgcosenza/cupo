//! Floating 360x540 tray/Waybar popover and main-window focus orchestration.
//!
//! Window title is `"Cupo Popover"` so `desktop/packaging/linux/hyprland/cupo.conf` and
//! `desktop/packaging/freebsd/daemonarchy/hyprland-cupo.conf` match it verbatim
//! (`title:^(Cupo Popover)$`) on Hyprland / Omarchy / CachyOS / FreeBSD Daemonarchy,
//! while positioning cleanly near the tray above the Windows 11 taskbar on Windows.

use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::Serialize;
use tauri::{
    AppHandle, Emitter, Manager, PhysicalPosition, WebviewUrl, WebviewWindow, WebviewWindowBuilder,
    WindowEvent,
};

pub const MAIN_WINDOW_LABEL: &str = "main";
pub const POPOVER_WINDOW_LABEL: &str = "popover";
pub const POPOVER_TITLE: &str = "Cupo Popover";
pub const POPOVER_WIDTH: f64 = 360.0;
pub const POPOVER_HEIGHT: f64 = 540.0;

static LAST_SHOWN_MS: AtomicU64 = AtomicU64::new(0);

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct NavigatePayload {
    account_id: Option<String>,
    open_settings: bool,
}

fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// Returns the existing `"popover"` window or creates it lazily (hidden) with exact styling.
pub fn ensure_popover_window(app: &AppHandle) -> Option<WebviewWindow> {
    if let Some(win) = app.get_webview_window(POPOVER_WINDOW_LABEL) {
        return Some(win);
    }

    let builder = WebviewWindowBuilder::new(
        app,
        POPOVER_WINDOW_LABEL,
        WebviewUrl::App("index.html?view=popover".into()),
    )
    .title(POPOVER_TITLE)
    .inner_size(POPOVER_WIDTH, POPOVER_HEIGHT)
    .resizable(false)
    .decorations(false)
    .always_on_top(true)
    .skip_taskbar(true)
    .visible(false)
    .focused(false);

    let win = builder.build().ok()?;
    let win_handle = win.clone();
    win.on_window_event(move |event| {
        if let WindowEvent::Focused(false) = event {
            // Debounce transient focus transitions right after showing (Wayland / Windows tray clicks).
            let shown_at = LAST_SHOWN_MS.load(Ordering::Relaxed);
            if now_millis().saturating_sub(shown_at) > 250 {
                let _ = win_handle.hide();
            }
        }
    });
    Some(win)
}

/// Positions the popover near `click_pos` (Windows taskbar / macOS menu bar) or top-right below Waybar.
fn position_popover(win: &WebviewWindow, click_pos: Option<(f64, f64)>) {
    let Ok(Some(monitor)) = win.current_monitor().or_else(|_| win.primary_monitor()) else {
        return;
    };
    let scale = monitor.scale_factor();
    let mon_pos = monitor.position();
    let mon_size = monitor.size();

    let pop_w = (POPOVER_WIDTH * scale).round() as i32;
    let pop_h = (POPOVER_HEIGHT * scale).round() as i32;
    let margin = (12.0 * scale).round() as i32;

    let mon_left = mon_pos.x;
    let mon_top = mon_pos.y;
    let mon_right = mon_pos.x + mon_size.width as i32;
    let mon_bottom = mon_pos.y + mon_size.height as i32;

    let (x, y) = if let Some((cx, cy)) = click_pos {
        let cx_i = cx.round() as i32;
        let cy_i = cy.round() as i32;
        let target_x = (cx_i - pop_w / 2).clamp(
            mon_left + margin,
            (mon_right - pop_w - margin).max(mon_left),
        );
        // If clicked in bottom half (e.g. Windows 11 taskbar), place popover above the click.
        let target_y = if cy_i > mon_top + (mon_size.height as i32) / 2 {
            (cy_i - pop_h - margin)
                .clamp(mon_top + margin, (mon_bottom - pop_h - margin).max(mon_top))
        } else {
            (cy_i + margin).clamp(mon_top + margin, (mon_bottom - pop_h - margin).max(mon_top))
        };
        (target_x, target_y)
    } else {
        // Default anchor: top-right below Waybar / menu bar (16px right margin, 48px top offset).
        let top_offset = (48.0 * scale).round() as i32;
        let right_margin = (16.0 * scale).round() as i32;
        let target_x = (mon_right - pop_w - right_margin).max(mon_left + margin);
        let target_y = (mon_top + top_offset).min((mon_bottom - pop_h - margin).max(mon_top));
        (target_x, target_y)
    };

    let _ = win.set_position(PhysicalPosition::new(x, y));
}

/// Shows the floating popover window cleanly.
pub fn show_popover(app: &AppHandle, click_pos: Option<(f64, f64)>) {
    if let Some(win) = ensure_popover_window(app) {
        position_popover(&win, click_pos);
        LAST_SHOWN_MS.store(now_millis(), Ordering::Relaxed);
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
    }
}

/// Hides the floating popover window if present.
pub fn hide_popover(app: &AppHandle) {
    if let Some(win) = app.get_webview_window(POPOVER_WINDOW_LABEL) {
        let _ = win.hide();
    }
}

/// Toggles the floating popover window visibility.
pub fn toggle_popover(app: &AppHandle, click_pos: Option<(f64, f64)>) {
    let Some(win) = ensure_popover_window(app) else {
        return;
    };
    if win.is_visible().unwrap_or(false) {
        let _ = win.hide();
    } else {
        position_popover(&win, click_pos);
        LAST_SHOWN_MS.store(now_millis(), Ordering::Relaxed);
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
    }
}

/// Shows and focuses the main Cupo window, optionally deep-linking to an agent or Settings modal.
pub fn show_main_window(app: &AppHandle, account_id: Option<String>, open_settings: bool) {
    hide_popover(app);
    if let Some(win) = app.get_webview_window(MAIN_WINDOW_LABEL) {
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
        if account_id.is_some() || open_settings {
            let _ = app.emit_to(
                MAIN_WINDOW_LABEL,
                "cupo://navigate",
                NavigatePayload {
                    account_id,
                    open_settings,
                },
            );
        }
    }
}
