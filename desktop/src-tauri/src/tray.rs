//! Dynamic 32x32 RGBA circular ring gauge tray icon and native context menu.

use std::f32::consts::TAU;

use tauri::image::Image;
use tauri::menu::{MenuBuilder, MenuItemBuilder};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Manager};

use cupo_core::presentation::Severity;

use crate::popover;
use crate::state::AppEngine;

pub const TRAY_ID: &str = "cupo-tray";
pub const ICON_SIZE: u32 = 32;

/// Summary computed from current snapshots + settings to drive the tray icon & tooltip.
#[derive(Debug, Clone)]
pub struct TraySummary {
    /// Used fraction in `0.0..=1.0`, or `None` when no enabled agent has a current reading.
    pub used_fraction: Option<f64>,
    pub severity: Option<Severity>,
    pub tooltip: String,
    pub show_remaining: bool,
}

/// Exact severity colors matching macOS Cupo & desktop CSS palette:
/// `#30d158` (normal), `#ffd60a` (elevated), `#ff9f0a` (warning), `#ff453a` (critical/exhausted).
pub fn severity_rgb(severity: Option<Severity>) -> (u8, u8, u8) {
    match severity {
        Some(Severity::Normal) => (0x30, 0xd1, 0x58),
        Some(Severity::Elevated) => (0xff, 0xd6, 0x0a),
        Some(Severity::Warning) => (0xff, 0x9f, 0x0a),
        Some(Severity::Critical | Severity::Exhausted) => (0xff, 0x45, 0x3a),
        None => (0x8e, 0x8e, 0x93),
    }
}

/// Renders a crisp anti-aliased 32x32 RGBA circular ring gauge icon in pure Rust.
///
/// The ring fills clockwise starting from 12 o'clock representing remaining (or used) quota,
/// with exact severity RGB color and a subtle track so it reads crisply on both dark and light panels.
pub fn render_ring_gauge_rgba(
    used_fraction: Option<f64>,
    severity: Option<Severity>,
    show_remaining: bool,
) -> Vec<u8> {
    let size = ICON_SIZE as usize;
    let mut buf = vec![0u8; size * size * 4];

    let center = (ICON_SIZE as f32 - 1.0) * 0.5;
    let outer_r = 14.0_f32;
    let inner_r = 9.0_f32;
    let dot_r = 3.2_f32;

    let (ar, ag, ab) = severity_rgb(severity);
    let exhausted_remaining = show_remaining && matches!(severity, Some(Severity::Exhausted));
    let (tr, tg, tb, ta) = if exhausted_remaining {
        (0xffu8, 0x45u8, 0x3au8, 0xd8u8)
    } else {
        (0x94u8, 0xa3u8, 0xb8u8, 0x64u8)
    };

    let fill_fraction = match used_fraction {
        Some(u) => {
            let clamped = u.clamp(0.0, 1.0);
            if show_remaining {
                (1.0 - clamped) as f32
            } else {
                clamped as f32
            }
        }
        None => 0.0,
    };

    for y in 0..size {
        for x in 0..size {
            let dx = x as f32 - center;
            let dy = y as f32 - center;
            let dist = (dx * dx + dy * dy).sqrt();

            // Smooth anti-aliased ring coverage (1px feather at edges)
            let outer_cov = (outer_r + 0.6 - dist).clamp(0.0, 1.0);
            let inner_cov = (dist - (inner_r - 0.6)).clamp(0.0, 1.0);
            let ring_cov = outer_cov * inner_cov;

            // Subtle inner severity dot for immediate at-a-glance status
            let dot_cov = (dot_r + 0.5 - dist).clamp(0.0, 1.0);

            let idx = (y * size + x) * 4;
            if ring_cov > 0.001 {
                // Angle clockwise from 12 o'clock in [0, 1)
                let mut angle = dx.atan2(-dy);
                if angle < 0.0 {
                    angle += TAU;
                }
                let progress = angle / TAU;

                let is_filled = used_fraction.is_some()
                    && (fill_fraction >= 0.999
                        || (fill_fraction > 0.005 && progress <= fill_fraction));

                if is_filled {
                    let alpha = (ring_cov * 255.0).round().clamp(0.0, 255.0) as u8;
                    buf[idx] = ar;
                    buf[idx + 1] = ag;
                    buf[idx + 2] = ab;
                    buf[idx + 3] = alpha;
                } else {
                    let alpha = (ring_cov * f32::from(ta)).round().clamp(0.0, 255.0) as u8;
                    buf[idx] = tr;
                    buf[idx + 1] = tg;
                    buf[idx + 2] = tb;
                    buf[idx + 3] = alpha;
                }
            } else if dot_cov > 0.001 {
                let alpha = (dot_cov * 235.0).round().clamp(0.0, 255.0) as u8;
                buf[idx] = ar;
                buf[idx + 1] = ag;
                buf[idx + 2] = ab;
                buf[idx + 3] = alpha;
            }
        }
    }

    buf
}

/// Builds the tray icon `Image` from a `TraySummary`.
pub fn build_tray_image(summary: &TraySummary) -> Image<'static> {
    let rgba = render_ring_gauge_rgba(
        summary.used_fraction,
        summary.severity,
        summary.show_remaining,
    );
    Image::new_owned(rgba, ICON_SIZE, ICON_SIZE)
}

/// Updates the existing system tray icon & tooltip to reflect current usage state.
pub fn update_tray(app: &AppHandle, summary: &TraySummary) {
    if let Some(tray) = app.tray_by_id(TRAY_ID) {
        let icon = build_tray_image(summary);
        let _ = tray.set_icon(Some(icon));
        let _ = tray.set_tooltip(Some(&summary.tooltip));
    }
}

/// Creates and attaches the Cupo system tray icon with left-click popover toggle and right-click menu.
pub fn setup_tray(app: &AppHandle, initial: &TraySummary) -> tauri::Result<()> {
    let refresh_item = MenuItemBuilder::with_id("refresh_all", "Refresh All").build(app)?;
    let rewire_item = MenuItemBuilder::with_id("run_ai_rewire", "Run AI-Rewire").build(app)?;
    let open_item = MenuItemBuilder::with_id("open_cupo", "Open Cupo").build(app)?;
    let settings_item = MenuItemBuilder::with_id("open_settings", "Settings…").build(app)?;
    let quit_item = MenuItemBuilder::with_id("quit_cupo", "Quit Cupo").build(app)?;

    let menu = MenuBuilder::new(app)
        .item(&refresh_item)
        .item(&rewire_item)
        .separator()
        .item(&open_item)
        .item(&settings_item)
        .separator()
        .item(&quit_item)
        .build()?;

    let icon = build_tray_image(initial);

    TrayIconBuilder::with_id(TRAY_ID)
        .icon(icon)
        .tooltip(&initial.tooltip)
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| match event.id().as_ref() {
            "refresh_all" => {
                let handle = app.clone();
                tauri::async_runtime::spawn(async move {
                    if let Some(engine) = handle.try_state::<AppEngine>() {
                        let (payload, events) = engine.refresh_all().await;
                        crate::commands::broadcast_state_and_notify(
                            &handle, &engine, &payload, &events,
                        );
                    }
                });
            }
            "run_ai_rewire" => {
                let handle = app.clone();
                tauri::async_runtime::spawn(async move {
                    if let Some(engine) = handle.try_state::<AppEngine>() {
                        use tauri::Emitter;
                        let mut starting = engine.ai_rewire_status().await;
                        if starting.available {
                            starting.running = true;
                            let _ = handle.emit("cupo://ai-rewire-updated", &starting);
                        }
                        if let Ok(dto) = engine.run_ai_rewire().await {
                            let _ = handle.emit("cupo://ai-rewire-updated", &dto);
                        }
                    }
                });
            }
            "open_cupo" => {
                popover::show_main_window(app, None, false);
            }
            "open_settings" => {
                popover::show_main_window(app, None, true);
            }
            "quit_cupo" => {
                if let Some(engine) = app.try_state::<AppEngine>() {
                    engine.mark_quitting();
                }
                app.exit(0);
            }
            _ => {}
        })
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                position,
                ..
            } = event
            {
                popover::toggle_popover(tray.app_handle(), Some((position.x, position.y)));
            }
        })
        .build(app)?;

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_crisp_32x32_rgba_gauge_with_exact_severity_colors() {
        assert_eq!(severity_rgb(Some(Severity::Normal)), (0x30, 0xd1, 0x58));
        assert_eq!(severity_rgb(Some(Severity::Elevated)), (0xff, 0xd6, 0x0a));
        assert_eq!(severity_rgb(Some(Severity::Warning)), (0xff, 0x9f, 0x0a));
        assert_eq!(severity_rgb(Some(Severity::Critical)), (0xff, 0x45, 0x3a));
        assert_eq!(severity_rgb(Some(Severity::Exhausted)), (0xff, 0x45, 0x3a));

        let rgba = render_ring_gauge_rgba(Some(0.42), Some(Severity::Normal), true);
        assert_eq!(rgba.len(), (ICON_SIZE * ICON_SIZE * 4) as usize);

        let green_pixels = rgba
            .as_chunks::<4>().0.iter()
            .filter(|px| px[0] == 0x30 && px[1] == 0xd1 && px[2] == 0x58 && px[3] > 180)
            .count();
        assert!(
            green_pixels > 80,
            "expected painted green arc pixels, found {green_pixels}"
        );

        let offline = render_ring_gauge_rgba(None, None, true);
        assert_eq!(offline.len(), (ICON_SIZE * ICON_SIZE * 4) as usize);
        assert!(offline.as_chunks::<4>().0.iter().any(|px| px[3] > 0));
    }
}
